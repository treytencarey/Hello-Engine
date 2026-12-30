-- Mip levels and anisotropic filtering for every texture of the standard materials in the world.
--
-- texture/mipmaps = {
--     anisotropy = <samples along a slanted surface, 1 to 16>,
-- }
--
-- Lua resource texture/mipmaps/work: job, the texture in hand ({ handle, s = the filter's state,
-- width, height }); dirty, a pick of the next texture is due; bad, the images it can't use, by
-- asset id; repaint, the texture written last run, whose materials are marked changed this run;
-- mats, by material asset id, what the mod knows of each material on a mesh with bounds: its id,
-- the largest surface it covers and its textures ({ id, key } by field); visit, the mesh entities
-- whose surface and material are still to be read (one queued twice is read twice, to the same
-- end); rescan, every mesh in the world is to be visited; pass, the textures a pick passes over (levels already, or a kind
-- it leaves alone) until an event about the image; written and unusable, the textures given levels and
-- those it found it can't use since it started; finished, the counts the last done line printed
-- ({ written, unusable }), nil before the first.
--
-- Done line: whenever nothing is left to pick and it has written or refused a texture since the last
-- line, one "[texture/mipmaps] done: <n> textures given levels, <m> it can't use" in the log, the
-- counts since it started, so a run shows that it worked.
local Assets = require("bevy::asset::Assets")
local AssetEvent = require("bevy::asset::AssetEvent")
local Image = require("bevy::image::Image")
local ImageSamplerDescriptor = require("bevy::image::ImageSamplerDescriptor")
local StandardMaterial = require("bevy::pbr::StandardMaterial")
local Vec3 = require("bevy::math::Vec3")
local LuaFrameBudget = require("bevy_lua_ecs::lua_frame_budget::LuaFrameBudget")
local MessageReader = require("bevy::prelude").MessageReader
local Option = require("std::option::Option")
local Filter = require("modules/texture/mipmaps/client/filter.lua")

-- An asset's name for the work, from its asset id: a handle's text differs with where it came from
-- (a path from a material, an index from an asset event).
local function key_of(id)
    local index = id.Index
    if index ~= nil then return index.index.index .. ":" .. index.index.generation end
    return tostring(id.Uuid.uuid or id.Uuid)
end

-- Its size and whether it is colour, when the mod may give it levels; nil when it leaves it alone.
-- Reads the descriptor only, not the pixels.
local function eligible(image)
    if image == nil then return nil end
    local d = image.texture_descriptor
    if d.mip_level_count ~= 1 or tostring(d.dimension) ~= "2d" or d.size.depth_or_array_layers ~= 1 then return nil end
    local format = tostring(d.format)
    if format ~= "rgba8unorm" and format ~= "rgba8unorm-srgb" then return nil end
    local usage = tostring(d.usage)
    if usage:find("RENDER_ATTACHMENT", 1, true) or usage:find("STORAGE_BINDING", 1, true) then return nil end
    local w, h = d.size.width, d.size.height
    if Filter.count(w, h) < 2 then return nil end
    return w, h, format == "rgba8unorm-srgb"
end

-- A material's textures, by field: each image's id (not its handle, so the mod keeps no image
-- alive) and its key. Empty while the material has not loaded.
local function textures_of(material)
    local tex = {}
    if material == nil then return tex end
    for f, field in ipairs({ "base_color_texture", "emissive_texture", "metallic_roughness_texture",
        "normal_map_texture", "occlusion_texture" }) do
        local handle = material[field]
        if handle ~= nil then
            local id = handle:id()
            tex[f] = { id = id, key = key_of(id) }
        end
    end
    return tex
end

-- The state a resource made before `mats` came in lacks: it is filled in, and every mesh visited.
local function fill(w)
    if w.mats == nil then
        w.mats, w.visit, w.pass, w.rescan = {}, {}, {}, true
    end
    w.written, w.unusable = w.written or 0, w.unusable or 0
end

app:add_systems(First, {
    Query[{ added = { "texture/mipmaps" } }],
    Commands,
}, function(added, commands)
    for _ in ipairs(added:iter()) do
        commands:init_resource("texture/mipmaps/work", { dirty = true, bad = {}, mats = {}, visit = {}, pass = {}, rescan = true, written = 0, unusable = 0 })
    end
end):in_set("texture/mipmaps/start")

-- Edges: a mesh's bounds arriving (Bevy computes them once its mesh has loaded) or a mesh given
-- another material, each queued to be visited; the carrier changed; a material the mod knows
-- loaded or changed, read again; and an image landing or changing that it could work on. An image
-- changed while in hand is taken again.
app:add_systems(Update, {
    Query[{
        added = { "Aabb" },
        with = { "MeshMaterial3d<StandardMaterial>" },
    }],
    Query[{
        changed = { "MeshMaterial3d<StandardMaterial>" },
        with = { "Aabb" },
    }],
    Query[{ changed = { "texture/mipmaps" } }],
    MessageReader[AssetEvent[Image]],
    MessageReader[AssetEvent[StandardMaterial]],
    ResMut[Assets[Image]],
    ResMut[Assets[StandardMaterial]],
    ResMut["texture/mipmaps/work"],
}, function(landed, repainted, changed, events, painted, images, materials, work)
    local w = work:get()
    fill(w)
    local touched = not changed:is_empty()
    for _, query in ipairs({ landed, repainted }) do
        for _, m in ipairs(query:iter()) do
            w.visit[#w.visit + 1] = m:id()
            touched = true
        end
    end
    -- A known material read again. The mod's own marks fall out here: their textures are passed
    -- over by then.
    for _, event in ipairs(painted:read()) do
        local id = event.LoadedWithDependencies or event.Added or event.Modified
        local mat = id and w.mats[key_of(id.id)]
        if mat ~= nil then
            local handle = materials:get_strong_handle(id.id)
            mat.tex = textures_of(handle and materials:get(handle))
            for _, t in pairs(mat.tex) do
                if not w.pass[t.key] then touched = true end
            end
        end
    end
    for _, event in ipairs(events:read()) do
        if event.Removed then
            local key = key_of(event.Removed.id)
            w.bad[key], w.pass[key] = nil, nil
        end
        local id = event.LoadedWithDependencies or event.Added or event.Modified
        local handle = id and images:get_strong_handle(id.id)
        if handle ~= nil then
            w.pass[key_of(id.id)] = nil
            if event.Modified then
                w.bad[key_of(id.id)] = nil
                if w.job ~= nil and w.job.handle == handle then w.job = nil end
            end
            if eligible(images:get(handle)) then touched = true end
        end
    end
    if touched then
        w.dirty = true
        work:set_changed()
    end
end):in_set("texture/mipmaps/watch"):run_if({ Option[Res["texture/mipmaps/work"]] }, function(work)
    return work ~= nil
end)

-- The texture to do next: the one on the largest surface, the area of the box round the largest
-- mesh using it at its world scale, with one level; on one surface colour first, as it shimmers
-- the most. Read from what visits learned, so no mesh is read. A texture found to have levels, or
-- of a kind left alone, is passed over until an event about it.
local function pick(w, images)
    local by_key, list = {}, {}
    for _, mat in pairs(w.mats) do
        for f, t in pairs(mat.tex) do
            if not w.pass[t.key] and not w.bad[t.key] then
                local c = by_key[t.key]
                if c == nil then
                    c = { id = t.id, key = t.key, surface = mat.surface, f = f }
                    by_key[t.key] = c
                    list[#list + 1] = c
                elseif mat.surface > c.surface or (mat.surface == c.surface and f < c.f) then
                    c.surface, c.f = mat.surface, f
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.surface ~= b.surface then return a.surface > b.surface end
        if a.f ~= b.f then return a.f < b.f end
        return a.key < b.key
    end)
    for _, c in ipairs(list) do
        local handle = images:get_strong_handle(c.id)
        local image = handle and images:get(handle)
        -- An image not loaded yet is left for the event its landing makes.
        if image ~= nil then
            if eligible(image) then return handle end
            w.pass[c.key] = true
        end
    end
end

-- The work in hand, until the system's slice of the frame is spent: the materials of the texture
-- written last run are marked; meshes landed are visited, a few at a time; a pick of the texture
-- on the largest surface; its levels made a few rows at a time, joined, then written with its
-- sampler in one go. Reading a texture's pixels, joining its levels and writing them each copy the
-- whole image (16 MB, 22 MB and 22 MB for a 2048 texture), so each has a run to itself.
app:add_systems(Update, {
    Res[LuaFrameBudget],
    Query[{ with = { "texture/mipmaps" } }],
    Query[{ with = { "MeshMaterial3d<StandardMaterial>", "Aabb" } }],
    Query[{
        with = { "MeshMaterial3d<StandardMaterial>", "Aabb" },
        optional = { "GlobalTransform" },
    }],
    ResMut[Assets[Image]],
    ResMut[Assets[StandardMaterial]],
    ResMut["texture/mipmaps/work"],
}, function(budget, carriers, all, placed, images, materials, work)
    local w = work:get()
    fill(w)
    -- The first poll of a run answers false whatever the time: spent here, so a frame whose budget
    -- is gone gets one unit of this work, not two.
    local _ = budget:over_budget()
    local worked = false
    repeat
        if w.repaint ~= nil then
            -- Bevy draws a material with the texture it was prepared with until the material
            -- changes, so each one using the texture is marked changed (`get_mut` marks it). A
            -- frame after the write, as rendering runs a frame behind: marked in its frame, a
            -- material was at times prepared again with the old texture.
            local key = key_of(w.repaint:id())
            for _, mat in pairs(w.mats) do
                for _, t in pairs(mat.tex) do
                    if t.key == key then
                        local handle = materials:get_strong_handle(mat.id)
                        if handle ~= nil then local _ = materials:get_mut(handle) end
                        break
                    end
                end
            end
            w.repaint = nil
        elseif w.job ~= nil and w.job.s.joining then
            if worked then break end
            Filter.step(w.job.s, 0)
            break
        elseif w.job ~= nil and not w.job.s.done then
            -- About 4,000 output pixels, in whole rows: 2 to 3 ms of work.
            Filter.step(w.job.s, math.max(1, 4096 // w.job.s.nw))
        elseif w.job ~= nil then
            if worked then break end
            -- Pixels, level count and sampler in one write, so the image changes once: linear
            -- between levels, the carrier's anisotropy, and the texture's own address modes where it
            -- has a sampler of its own (a glTF's repeat).
            local job = w.job
            local image = images:get(job.handle)
            local width, height = eligible(image)
            if width == job.width and height == job.height then
                local sampler = ImageSamplerDescriptor.linear()
                local own = image.sampler.Descriptor
                if own ~= nil then
                    sampler.address_mode_u = own.address_mode_u
                    sampler.address_mode_v = own.address_mode_v
                    sampler.address_mode_w = own.address_mode_w
                end
                local cfg = carriers:iter()[1]:get("texture/mipmaps")
                sampler.anisotropy_clamp = math.max(1, math.min(16, math.floor(cfg.anisotropy)))
                local target = images:get_mut(job.handle)
                target.data = job.s.data
                target.texture_descriptor.mip_level_count = job.s.levels
                target.sampler = { Descriptor = sampler }
                w.repaint = job.handle
                w.pass[key_of(job.handle:id())] = true
                w.written = w.written + 1
            end
            w.job, w.dirty = nil, true
            break
        elseif w.rescan then
            w.rescan = false
            for _, m in ipairs(all:iter()) do w.visit[#w.visit + 1] = m:id() end
        elseif #w.visit > 0 then
            -- The surface each covers: the area of its box at its world scale, kept as the largest
            -- of its material's.
            local batch = {}
            -- 64 a unit: each is one `GlobalTransform` read, the costly part of a query.
            for _ = 1, math.min(64, #w.visit) do batch[#batch + 1] = table.remove(w.visit) end
            for _, m in ipairs(placed:iter_many(batch)) do
                local size = Vec3.mul(m:get("Aabb").half_extents, Vec3.splat(2))
                if m:has("GlobalTransform") then
                    size = Vec3.mul(size, Vec3.abs(m.GlobalTransform:compute_transform().scale))
                end
                local surface = 2 * (size.x * size.y + size.y * size.z + size.z * size.x)
                local handle = m:get("MeshMaterial3d<StandardMaterial>")
                local id = handle:id()
                local key = key_of(id)
                local mat = w.mats[key]
                if mat == nil then
                    mat = { id = id, surface = surface, tex = textures_of(materials:get(handle)) }
                    w.mats[key] = mat
                elseif surface > mat.surface then
                    mat.surface = surface
                end
            end
            w.dirty = true
        elseif w.dirty then
            -- The pick and the copy of its pixels: a run to themselves.
            if worked then break end
            w.dirty = false
            local best = pick(w, images)
            if best == nil then
                -- Nothing left: the done line, once for each change since the last.
                local last = w.finished
                if w.written + w.unusable > (last and last.written + last.unusable or 0) then
                    print(("[texture/mipmaps] done: %d textures given levels, %d it can't use"):format(w.written, w.unusable))
                    w.finished = { written = w.written, unusable = w.unusable }
                end
                break
            end
            -- Its pixels, read once; one it can't use is passed over from now on, and the next is
            -- looked for.
            local image = images:get(best)
            local width, height, srgb = eligible(image)
            local data = image.data
            if data == nil or #data ~= width * height * 4 then
                w.bad[key_of(best:id())], w.dirty = true, true
                w.unusable = w.unusable + 1
            else
                w.job = { handle = best, s = Filter.new(data, width, height, srgb), width = width, height = height }
            end
            break
        else
            break
        end
        worked = true
    until budget:over_budget()
    work:set_changed()
end):in_set("texture/mipmaps/work"):after("texture/mipmaps/watch"):run_if({
    Query[{ with = { "texture/mipmaps" } }],
    Option[Res["texture/mipmaps/work"]],
}, function(carriers, work)
    local w = work and work:get()
    return w ~= nil and not carriers:is_empty()
        and (w.job ~= nil or w.dirty or w.repaint ~= nil or w.rescan or (w.visit ~= nil and #w.visit > 0) or w.mats == nil)
end)

return {
    defaults = {
        ["texture/mipmaps"] = {
            anisotropy = 8,
        },
    },
}
