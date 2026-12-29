-- Mip levels and anisotropic filtering for every texture of the standard materials in the world.
--
-- texture/mipmaps = {
--     anisotropy = <samples along a slanted surface, 1 to 16>,
-- }
--
-- Lua resource texture/mipmaps/work: job, the texture in hand ({ handle, s = the filter's state,
-- width, height }); dirty, a look over the world is due; bad, the images it can't use, by asset id;
-- repaint, the texture written last run, whose materials are marked changed this run.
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

-- An image's name for the work, from its asset id: a handle's text differs with where it came from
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

app:add_systems(First, {
    Query[{ added = { "texture/mipmaps" } }],
    Commands,
}, function(added, commands)
    for _ in ipairs(added:iter()) do
        commands:init_resource("texture/mipmaps/work", { dirty = true, bad = {} })
    end
end):in_set("texture/mipmaps/start")

-- Edges: a mesh's bounds arriving (Bevy computes them once its mesh has loaded), a mesh given
-- another material, the carrier changed, a material given a texture the mod could work on, and an
-- image landing or changing that it could work on. An image changed while in hand is taken again.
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
    local touched = not (landed:is_empty() and repainted:is_empty() and changed:is_empty())
    -- The mod's own marks fall out here: their textures have levels by then.
    for _, event in ipairs(painted:read()) do
        local handle = event.Modified and materials:get_strong_handle(event.Modified.id)
        local material = handle and materials:get(handle)
        if material ~= nil then
            for _, field in ipairs({ "base_color_texture", "emissive_texture", "metallic_roughness_texture",
                "normal_map_texture", "occlusion_texture" }) do
                if material[field] ~= nil and eligible(images:get(material[field])) then touched = true end
            end
        end
    end
    for _, event in ipairs(events:read()) do
        if event.Removed then w.bad[key_of(event.Removed.id)] = nil end
        local id = event.LoadedWithDependencies or event.Added or event.Modified
        local handle = id and images:get_strong_handle(id.id)
        if handle ~= nil then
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

-- The work in hand, until the system's slice of the frame is spent: the materials of the texture
-- written last run are marked; a look over the world picks the texture on the largest surface; its
-- levels are made a few rows at a time, then written with its sampler in one go. Reading a texture's
-- pixels and writing its levels each copy the whole image between Lua and the engine (16 MB and 22
-- MB for a 2048 texture), so each has a run to itself.
app:add_systems(Update, {
    Res[LuaFrameBudget],
    Query[{ with = { "texture/mipmaps" } }],
    Query[{
        with = { "MeshMaterial3d<StandardMaterial>", "Aabb" },
        optional = { "GlobalTransform" },
    }],
    ResMut[Assets[Image]],
    ResMut[Assets[StandardMaterial]],
    ResMut["texture/mipmaps/work"],
}, function(budget, carriers, meshes, images, materials, work)
    local w = work:get()
    -- Bevy draws a material with the texture it was prepared with until the material changes, so
    -- each one using the texture is marked changed (`get_mut` marks it). A frame after the write, as
    -- rendering runs a frame behind: marked in its frame, a material was at times prepared again
    -- with the old texture.
    if w.repaint ~= nil then
        local seen = {}
        for _, m in ipairs(meshes:iter()) do
            local handle = m:get("MeshMaterial3d<StandardMaterial>")
            local key = key_of(handle:id())
            if not seen[key] then
                seen[key] = true
                local material = materials:get(handle)
                for _, field in ipairs({ "base_color_texture", "emissive_texture", "metallic_roughness_texture",
                    "normal_map_texture", "occlusion_texture" }) do
                    if material ~= nil and material[field] == w.repaint then
                        local _ = materials:get_mut(handle)
                        break
                    end
                end
            end
        end
        w.repaint = nil
    end

    local worked = false
    repeat
        if w.job ~= nil and not w.job.s.done then
            -- About 4,000 output pixels, in whole rows: 2 to 3 ms of work.
            Filter.step(w.job.s, math.max(1, 4096 // w.job.s.nw))
        elseif worked then
            break
        elseif w.job ~= nil then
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
            end
            w.job, w.dirty = nil, true
            break
        elseif w.dirty then
            w.dirty = false
            -- The texture on the largest surface with one level: the area of the box round the
            -- largest mesh using it, at its world scale; on one surface colour first, as it
            -- shimmers the most.
            local best, best_surface, best_field
            local seen = {}
            for _, m in ipairs(meshes:iter()) do
                local size = Vec3.mul(m:get("Aabb").half_extents, Vec3.splat(2))
                if m:has("GlobalTransform") then
                    size = Vec3.mul(size, Vec3.abs(m.GlobalTransform:compute_transform().scale))
                end
                local surface = 2 * (size.x * size.y + size.y * size.z + size.z * size.x)
                local material = materials:get(m:get("MeshMaterial3d<StandardMaterial>"))
                if material ~= nil then
                    for f, field in ipairs({ "base_color_texture", "emissive_texture", "metallic_roughness_texture",
                        "normal_map_texture", "occlusion_texture" }) do
                        local handle = material[field]
                        if handle ~= nil then
                            local key = key_of(handle:id())
                            if seen[key] == nil then
                                seen[key] = not w.bad[key] and eligible(images:get(handle)) ~= nil
                            end
                            if seen[key] and (best == nil or surface > best_surface
                                or (surface == best_surface and f < best_field)) then
                                best, best_surface, best_field = handle, surface, f
                            end
                        end
                    end
                end
            end
            if best == nil then break end
            -- Its pixels, read once; one it can't use is passed over from now on, and the next is
            -- looked for.
            local image = images:get(best)
            local width, height, srgb = eligible(image)
            local data = image.data
            if data == nil or #data ~= width * height * 4 then
                w.bad[key_of(best:id())], w.dirty = true, true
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
    return w ~= nil and not carriers:is_empty() and (w.job ~= nil or w.dirty or w.repaint ~= nil)
end)

return {
    defaults = {
        ["texture/mipmaps"] = {
            anisotropy = 8,
        },
    },
}
