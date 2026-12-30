-- --host
-- `lod/auto` on a client, headless, in a large world made in Lua: what each frame of its own costs
-- while it works, read from the engine's diagnostic rows of its systems (`lua/lod/auto/watch`,
-- `lua/lod/auto/work`), which time each run whole, its parameters too. A map of about a thousand
-- objects made `lod/auto` and `texture/mipmaps` slow in every frame, as each looked over every mesh,
-- and each mesh's transform, again and again; this suite fails on that.
--
-- Fixture, made in Lua at the start, each object with a transform and bounds: 840 light meshes of
-- their own (boxes, 12 triangles), 120 copies of 12 heavy meshes of their own (bumpy balls of 1,900
-- to 5,500 triangles, with normals and texture coordinates), 180 materials over 120 textures of 64
-- to 512 pixels. A second batch of 12 heavy meshes lands as `texture/mipmaps` is turned on.
--
--   A17 every heavy copy gets levels, and no frame of the mod's own is long: its systems under
--       33 ms in every frame, and under 8 ms a frame on average while it works (prints both)
--   A18 the same with `texture/mipmaps` at work beside it, a new batch of heavy meshes landing with
--       it: both mods' systems together under 33 ms in every frame and 12 ms a frame on average,
--       every texture given levels and every new copy levels (prints both)
--   A19 each mod's done line counted what it did: lod/auto's 12 meshes after A17, 24 after A18,
--       none left without levels; texture/mipmaps' every texture
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Assets = require("bevy::asset::Assets")
local Mesh = require("bevy::mesh::Mesh")
local Image = require("bevy::image::Image")
local StandardMaterial = require("bevy::pbr::StandardMaterial")
local Cuboid = require("bevy::math::primitives::Cuboid")
local DiagnosticsStore = require("bevy::diagnostic::DiagnosticsStore")
local Option = require("std::option::Option")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("LodAutoLargeSuite")
local T = suite.assert_test

local BOTH = "MAIN_WORLD|RENDER_WORLD"
local LONG_MS = 33
local ROWS = {
    lod = { "lua/lod/auto/watch", "lua/lod/auto/work" },
    mip = { "lua/texture/mipmaps/watch", "lua/texture/mipmaps/work" },
}

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzlodlarge" },
        ["core/net/sync"] = false,
    })
end)

-- A bumpy ball with normals and texture coordinates, its shape varied by `seed`.
local function ball(meshes, rings, segments, seed)
    local pos, nor, uv, idx = {}, {}, {}, {}
    for r = 0, rings do
        local th = math.pi * r / rings
        for s = 0, segments - 1 do
            local ph = 2 * math.pi * s / segments
            local rad = 1 + 0.05 * math.sin((5 + seed) * th) * math.cos((3 + seed % 4) * ph)
            local x, y, z = math.sin(th) * math.cos(ph), math.cos(th), math.sin(th) * math.sin(ph)
            pos[#pos + 1] = { x * rad, y * rad, z * rad }
            nor[#nor + 1] = { x, y, z }
            uv[#uv + 1] = { s / segments, r / rings }
        end
    end
    for r = 0, rings - 1 do
        for s = 0, segments - 1 do
            local a, b = r * segments + s, r * segments + (s + 1) % segments
            local c, d = a + segments, b + segments
            if r > 0 then idx[#idx + 1], idx[#idx + 2], idx[#idx + 3] = a, b, c end
            if r < rings - 1 then idx[#idx + 1], idx[#idx + 2], idx[#idx + 3] = b, d, c end
        end
    end
    local mesh = Mesh.new("TriangleList", BOTH)
    mesh:insert_attribute(Mesh.ATTRIBUTE_POSITION, { Float32x3 = pos })
    mesh:insert_attribute(Mesh.ATTRIBUTE_NORMAL, { Float32x3 = nor })
    mesh:insert_attribute(Mesh.ATTRIBUTE_UV_0, { Float32x2 = uv })
    mesh:insert_indices({ U32 = idx })
    return meshes:add(mesh)
end

local BOUNDS = { center = { x = 0, y = 0, z = 0 }, half_extents = { x = 1, y = 1, z = 1 } }
local function place(commands, mesh, material, i, tag)
    return commands:spawn({
        Mesh3d = mesh,
        ["MeshMaterial3d<StandardMaterial>"] = material,
        Transform = { translation = { x = (i % 40) * 3, y = 0, z = (i // 40) * 3 } },
        Aabb = BOUNDS,
        Visibility = "Inherited",
        [tag] = {},
        ["core/net/sync"] = false,
    }):id()
end

-- The heavy meshes of one batch, three copies each.
local function heavy_batch(commands, meshes, materials, first_seed, tag)
    for k = 0, 11 do
        local mesh = ball(meshes, 30 + k * 2, 32 + k * 2, first_seed + k)
        for c = 0, 2 do place(commands, mesh, materials[(k * 3 + c) % #materials + 1], 900 + k * 3 + c, tag) end
    end
end

-- The world, but the second batch: textures, materials, the light meshes and the first heavy batch.
local textures, mats = {}, {}
local function build(commands, meshes, images, materials)
    for i = 1, 120 do
        local size = ({ 64, 128, 256, 512 })[i % 4 + 1]
        local px = string.char(i % 256, (i * 7) % 256, (i * 13) % 256, 255)
        textures[i] = images:add(Image.new({ width = size, height = size }, "2d", string.rep(px, size * size), "rgba8unorm-srgb", BOTH))
    end
    for i = 1, 180 do
        mats[i] = materials:add({ base_color_texture = textures[(i - 1) % #textures + 1] })
    end
    for i = 0, 839 do
        place(commands, meshes:add(Cuboid.new(1 + (i % 7) * 0.1, 1, 1)), mats[i % #mats + 1], i, "zz/lod_large_light")
    end
    heavy_batch(commands, meshes, mats, 1, "zz/lod_large_heavy")
end

-- The rows of a mod's systems this frame, summed, from the frame before (rows are written at the
-- end of each frame).
local function row_ms(store, names)
    local sum = 0
    for _, name in ipairs(names) do
        local row = store:get(name)
        local value = row and row:value()
        if type(value) == "number" then sum = sum + value end
    end
    return sum
end

local stats
local function begin_stats() stats = { frames = 0, sum = 0, longest = 0 } end
local function sample(store, groups)
    if stats == nil then return end
    local ms = 0
    for _, g in ipairs(groups) do ms = ms + row_ms(store, ROWS[g]) end
    stats.frames, stats.sum, stats.longest = stats.frames + 1, stats.sum + ms, math.max(stats.longest, ms)
end

local function finished_of(work)
    local w = work and work:get()
    return w and w.finished
end
local function lod_idle(work)
    local w = work and work:get()
    return w ~= nil and w.job == nil and w.look == nil and not w.dirty
end
local function mip_idle(work)
    local w = work and work:get()
    return w ~= nil and w.job == nil and not w.dirty and w.repaint == nil and (w.visit == nil or #w.visit == 0) and not w.rescan
end
local function heavy_with_levels(world, tag)
    local n = 0
    for _, e in ipairs(world:query({ with = { tag }, optional = { "Children" } })) do
        if #world:query({ with = { "lod/auto/level" }, iter_many = e:get("Children") or {} }) > 0 then n = n + 1 end
    end
    return n
end
local function textures_with_levels(images)
    local n = 0
    for _, h in ipairs(textures) do
        local image = images:get(h)
        if image and image.texture_descriptor.mip_level_count > 1 then n = n + 1 end
    end
    return n
end

local phase, clock, groups = "start", 0, {}
local finished = false
app:add_systems(Update, {
    World, Commands,
    Res[DiagnosticsStore],
    ResMut[Assets[Mesh]],
    ResMut[Assets[Image]],
    ResMut[Assets[StandardMaterial]],
    Option[Res["lod/auto/work"]],
    Option[Res["texture/mipmaps/work"]],
}, function(world, commands, store, meshes, images, materials, lod, mip)
    if finished then return end
    clock = clock + (world:delta_time() or 0)
    sample(store, groups)
    local function finish()
        finished = true
        suite.finish("LodAutoLargeSuite")
    end
    if phase == "start" and clock > 0.5 then
        commands:spawn({ ["lod/auto"] = {}, ["core/net/sync"] = false })
        build(commands, meshes, images, materials)
        begin_stats()
        groups = { "lod" }
        phase, clock = "lod", 0
    elseif phase == "lod" then
        local done = clock > 1 and lod_idle(lod) and heavy_with_levels(world, "zz/lod_large_heavy") == 36
        if done or clock > 120 then
            local mean = stats.sum / math.max(1, stats.frames)
            print(("[lod/auto large] alone: %d frames, longest frame of its own %.1f ms, mean %.2f ms, %.1f s"):format(
                stats.frames, stats.longest, mean, clock))
            T("A17_every_heavy_copy_gets_levels", done, ("%d of 36 copies with levels"):format(heavy_with_levels(world, "zz/lod_large_heavy")))
            T("A17_no_frame_of_its_own_is_long", stats.longest < LONG_MS and mean < 8,
                ("longest %.1f ms (under %d), mean %.2f ms (under 8)"):format(stats.longest, LONG_MS, mean))
            local f = finished_of(lod)
            T("A19_lod_done_line_counts_the_12_meshes", f ~= nil and f.made == 12 and f.none == 0,
                f and ("made %d, none %d"):format(f.made, f.none) or "no done line")
            commands:spawn({ ["texture/mipmaps"] = {}, ["core/net/sync"] = false })
            heavy_batch(commands, meshes, mats, 40, "zz/lod_large_second")
            begin_stats()
            groups = { "lod", "mip" }
            phase, clock = "both", 0
        end
    elseif phase == "both" then
        local done = clock > 1 and lod_idle(lod) and mip_idle(mip)
            and heavy_with_levels(world, "zz/lod_large_second") == 36 and textures_with_levels(images) == #textures
        if done or clock > 180 then
            local mean = stats.sum / math.max(1, stats.frames)
            print(("[lod/auto large] with texture/mipmaps: %d frames, longest frame of their own %.1f ms, mean %.2f ms, %.1f s"):format(
                stats.frames, stats.longest, mean, clock))
            T("A18_every_texture_and_new_copy_gets_levels", done, ("%d of %d textures, %d of 36 copies"):format(
                textures_with_levels(images), #textures, heavy_with_levels(world, "zz/lod_large_second")))
            T("A18_with_texture_mipmaps_no_frame_of_their_own_is_long", stats.longest < LONG_MS and mean < 12,
                ("longest %.1f ms (under %d), mean %.2f ms (under 12)"):format(stats.longest, LONG_MS, mean))
            local f, m = finished_of(lod), finished_of(mip)
            T("A19_lod_done_line_counts_both_batches", f ~= nil and f.made == 24 and f.none == 0,
                f and ("made %d, none %d"):format(f.made, f.none) or "no done line")
            T("A19_mipmaps_done_line_counts_every_texture", m ~= nil and m.written == #textures,
                m and ("written %d of %d, unusable %d"):format(m.written, #textures, m.unusable) or "no done line")
            finish()
        end
    end
end):in_set("zz/lod_auto_large")
