-- --host
-- `texture/mipmaps` on a client, headless, in a large world made in Lua: what each frame of its own
-- costs while it works, read from the engine's diagnostic rows of its systems
-- (`lua/texture/mipmaps/watch`, `lua/texture/mipmaps/work`), which time each run whole, its
-- parameters too. On a map of about a thousand objects the mod was slow in every frame, as each
-- texture's pick and each write looked over every mesh, its transform and its material again; this
-- suite fails on that. (`lod/auto`'s large suite runs both mods together.)
--
-- Fixture, made in Lua at the start: 960 boxes, each with a transform, bounds and a mesh of its
-- own, over 180 materials of 120 textures of 64 to 1024 pixels.
--
--   M12 every texture gets its levels, and no frame of the mod's own is long: its systems under
--       33 ms in every frame, and under 8 ms a frame on average while it works (prints both)
--   M13 its done line counts every texture, none it can't use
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

local suite = helpers.create_suite("TextureMipmapsLargeSuite")
local T = suite.assert_test

local BOTH = "MAIN_WORLD|RENDER_WORLD"
local LONG_MS = 33
local ROWS = { "lua/texture/mipmaps/watch", "lua/texture/mipmaps/work" }

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzmiplarge" },
        ["core/net/sync"] = false,
    })
end)

local BOUNDS = { center = { x = 0, y = 0, z = 0 }, half_extents = { x = 0.5, y = 0.5, z = 0.5 } }
local textures = {}
local function build(commands, meshes, images, materials)
    for i = 1, 120 do
        local size = ({ 64, 128, 256, 512, 1024 })[i % 5 + 1]
        local px = string.char(i % 256, (i * 7) % 256, (i * 13) % 256, 255)
        textures[i] = images:add(Image.new({ width = size, height = size }, "2d", string.rep(px, size * size), "rgba8unorm-srgb", BOTH))
    end
    local mats = {}
    for i = 1, 180 do mats[i] = materials:add({ base_color_texture = textures[(i - 1) % #textures + 1] }) end
    for i = 0, 959 do
        commands:spawn({
            Mesh3d = meshes:add(Cuboid.new(1 + (i % 7) * 0.1, 1, 1)),
            ["MeshMaterial3d<StandardMaterial>"] = mats[i % #mats + 1],
            Transform = { translation = { x = (i % 40) * 3, y = 0, z = (i // 40) * 3 }, scale = { x = 1 + i % 5, y = 1, z = 1 } },
            Aabb = BOUNDS,
            Visibility = "Inherited",
            ["core/net/sync"] = false,
        })
    end
end

local function textures_with_levels(images)
    local n = 0
    for _, h in ipairs(textures) do
        local image = images:get(h)
        if image and image.texture_descriptor.mip_level_count > 1 then n = n + 1 end
    end
    return n
end

local phase, clock, finished = "start", 0, false
local frames, sum, longest = 0, 0, 0
app:add_systems(Update, {
    World, Commands,
    Res[DiagnosticsStore],
    ResMut[Assets[Mesh]],
    ResMut[Assets[Image]],
    ResMut[Assets[StandardMaterial]],
    Option[Res["texture/mipmaps/work"]],
}, function(world, commands, store, meshes, images, materials, work)
    if finished then return end
    clock = clock + (world:delta_time() or 0)
    if phase == "start" and clock > 0.5 then
        commands:spawn({ ["texture/mipmaps"] = {}, ["core/net/sync"] = false })
        build(commands, meshes, images, materials)
        phase, clock = "work", 0
    elseif phase == "work" then
        -- The rows of the frame before, as they are written at the end of each frame.
        local ms = 0
        for _, name in ipairs(ROWS) do
            local row = store:get(name)
            local value = row and row:value()
            if type(value) == "number" then ms = ms + value end
        end
        frames, sum, longest = frames + 1, sum + ms, math.max(longest, ms)
        local w = work and work:get()
        local idle = w ~= nil and w.job == nil and not w.dirty and w.repaint == nil and not w.rescan and (w.visit == nil or #w.visit == 0)
        local done = clock > 1 and idle and textures_with_levels(images) == #textures
        if done or clock > 120 then
            local mean = sum / math.max(1, frames)
            print(("[texture/mipmaps large] %d frames, longest frame of its own %.1f ms, mean %.2f ms, %.1f s"):format(frames, longest, mean, clock))
            T("M12_every_texture_gets_its_levels", done, ("%d of %d textures"):format(textures_with_levels(images), #textures))
            T("M12_no_frame_of_its_own_is_long", longest < LONG_MS and mean < 8,
                ("longest %.1f ms (under %d), mean %.2f ms (under 8)"):format(longest, LONG_MS, mean))
            local f = w and w.finished
            T("M13_done_line_counts_every_texture", f ~= nil and f.written == #textures and f.unusable == 0,
                f and ("written %d of %d, unusable %d"):format(f.written, #textures, f.unusable) or "no done line")
            finished = true
            suite.finish("TextureMipmapsLargeSuite")
        end
    end
end):in_set("zz/texture_mipmaps_large")
