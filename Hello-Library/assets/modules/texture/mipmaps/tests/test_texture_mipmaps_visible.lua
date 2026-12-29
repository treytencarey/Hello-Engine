-- --host (windowed: pictures and render targets come only from a renderer)
-- `texture/mipmaps` with a renderer: a distant floor in pictures with and without the mod, and a
-- screen in the same world. A picture is Bevy's screenshot, which reaches Lua only as the image's
-- debug text, so its bytes are read out of that text.
--
-- The floor is 400 m long, unlit, tiled once a metre with a 64x64 black and white checkerboard of
-- one pixel squares, seen from 1 m up, looking 5 degrees down. The rows measured are 15 to 70 m off,
-- where a pixel covers dozens of squares. The screen is a plate in front of the
-- camera, on the right, showing a render target that a second camera fills with a spinning cube
-- far away.
--
--   V1 the far floor's rows vary less in brightness with the mod than without it, under a quarter
--      (prints both: the spread of their brightness, a single grey with no shimmer being 0;
--      measured about 19 without and 0.3 with)
--   V2 the screen keeps moving while the mod works and after, is never blank, and its target keeps
--      one level
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Assets = require("bevy::asset::Assets")
local Image = require("bevy::image::Image")
local ImageSamplerDescriptor = require("bevy::image::ImageSamplerDescriptor")
local Mesh = require("bevy::mesh::Mesh")
local Cuboid = require("bevy::math::primitives::Cuboid")
local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")
local StandardMaterial = require("bevy::pbr::StandardMaterial")
local Screenshot = require("bevy::render::view::window::screenshot::Screenshot")
local ScreenshotCaptured = require("bevy::render::view::window::screenshot::ScreenshotCaptured")
local On = require("bevy::ecs::prelude::On")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("TextureMipmapsVisibleSuite")
local T = suite.assert_test

local W, H = 1280, 720
local BOTH = "MAIN_WORLD|RENDER_WORLD"
-- The far floor in a picture: rows 15 to 70 m off, in the middle, where the floor fills them (it is
-- 40 m wide, so it narrows towards the horizon), left of the screen.
local FLOOR = { x0 = 420, x1 = 820, y0 = 296, y1 = 340 }
-- The screen in a picture.
local SCREEN = { x0 = 880, x1 = 980, y0 = 240, y1 = 330 }

local floor_image, target, cube
app:add_systems(Startup, { World, Commands, ResMut[Assets[Mesh]], ResMut[Assets[StandardMaterial]], ResMut[Assets[Image]] },
function(world, commands, meshes, materials, images)
    Net.declare_ownership(world, commands)
    commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzmipmapsvis" },
        ["core/net/sync"] = false,
    })

    -- The checkerboard, repeating, as a glTF's sampler would have it.
    local rows = {}
    for y = 0, 63 do
        local row = {}
        for x = 0, 63 do row[#row + 1] = (x + y) % 2 == 0 and "\0\0\0\255" or "\255\255\255\255" end
        rows[#rows + 1] = table.concat(row)
    end
    floor_image = images:add(Image.new({ width = 64, height = 64 }, "2d", table.concat(rows), "rgba8unorm-srgb", BOTH))
    local sampler = ImageSamplerDescriptor.linear()
    sampler.address_mode_u, sampler.address_mode_v = "Repeat", "Repeat"
    images:get_mut(floor_image).sampler = { Descriptor = sampler }

    -- The floor, 40 m wide and 400 m long, its texture once a metre.
    local floor = Mesh.new("TriangleList", BOTH)
    floor:insert_attribute(Mesh.ATTRIBUTE_POSITION, { Float32x3 = { { -20, 0, 0 }, { 20, 0, 0 }, { 20, 0, -400 }, { -20, 0, -400 } } })
    floor:insert_attribute(Mesh.ATTRIBUTE_NORMAL, { Float32x3 = { { 0, 1, 0 }, { 0, 1, 0 }, { 0, 1, 0 }, { 0, 1, 0 } } })
    floor:insert_attribute(Mesh.ATTRIBUTE_UV_0, { Float32x2 = { { 0, 0 }, { 40, 0 }, { 40, 400 }, { 0, 400 } } })
    floor:insert_indices({ U32 = { 0, 1, 2, 0, 2, 3 } })
    commands:spawn({
        Mesh3d = meshes:add(floor),
        ["MeshMaterial3d<StandardMaterial>"] = materials:add({ base_color_texture = floor_image, unlit = true }),
        Transform = {},
        ["core/net/sync"] = false,
    })

    -- The camera, 1 m up, 5 degrees down.
    commands:spawn({ Camera3d = {}, Camera = { order = 0 },
        Transform = { translation = { x = 0, y = 1, z = 0 }, rotation = Quat.from_rotation_x(-5 * math.pi / 180) },
        ["core/net/sync"] = false })

    -- The screen: a second camera far away films a spinning cube into a render target.
    target = images:add(Image.new_target_texture(256, 256, "rgba8unorm-srgb"))
    cube = commands:spawn({
        Mesh3d = meshes:add(Cuboid.new(1, 1, 1)),
        ["MeshMaterial3d<StandardMaterial>"] = materials:add({ base_color = { r = 0.9, g = 0.2, b = 0.1, a = 1 }, unlit = true }),
        Transform = { translation = { x = 5000, y = 0, z = 0 } },
        ["core/net/sync"] = false,
    }):id()
    commands:spawn({ Camera3d = {}, Camera = { order = -1, target = { Image = target } },
        Transform = { translation = { x = 5000, y = 0, z = 3 } }, ["core/net/sync"] = false })
    commands:spawn({
        Mesh3d = meshes:add(Cuboid.new(0.6, 0.6, 0.01)),
        ["MeshMaterial3d<StandardMaterial>"] = materials:add({ base_color_texture = target, unlit = true }),
        Transform = { translation = { x = 1, y = 1, z = -3 } },
        ["core/net/sync"] = false,
    })
end)

-- The cube turns about a slanted axis and slides across, 1 m a second, back to the left every 1.6 m,
-- so what the screen shows is never the same at two moments a few frames apart.
local spin = 0
app:add_systems(Update, { World, Query[{ with = { Mut["Transform"] } }] }, function(world, transforms)
    if cube == nil then return end
    spin = spin + (world:delta_time() or 0) * 2
    for _, e in ipairs(transforms:iter_many_mut({ cube })) do
        local tr = e:get_mut("Transform")
        tr.rotation = Quat.from_axis_angle(Vec3.normalize(Vec3.new(1, 1, 1)), spin)
        tr.translation = { x = 5000 - 0.8 + (spin / 2) % 1.6, y = 0, z = 0 }
    end
end):in_set("zz/texture_mipmaps_spin")

-- The latest screenshot's bytes, as the text Bevy's debug print gives.
local shot, shots = nil, 0
app:add_observer(On[ScreenshotCaptured], {}, function(event)
    shot, shots = event.image, shots + 1
end)

-- A picture's pixels as brightness, 0 to 255, row by row from the top: the mean of its channels.
local function brightness(text)
    local from = text:find("data: Some%(%[")
    local to = text:find("%]%)", from)
    local out, n = {}, 0
    local it = text:sub(from + 12, to - 1):gmatch("%d+")
    for i = 0, W * H - 1 do
        local r, g, b = tonumber(it()), tonumber(it()), tonumber(it())
        it()
        out[i] = (r + g + b) / 3
    end
    return out
end

-- The mean and the spread (standard deviation) of a region's brightness.
local function spread(pixels, r)
    local sum, sq, n = 0, 0, 0
    for y = r.y0, r.y1 do
        for x = r.x0, r.x1 do
            local v = pixels[y * W + x]
            sum, sq, n = sum + v, sq + v * v, n + 1
        end
    end
    local mean = sum / n
    return mean, math.sqrt(math.max(0, sq / n - mean * mean))
end

-- The mean difference between two pictures over a region.
local function moved(a, b, r)
    local sum, n = 0, 0
    for y = r.y0, r.y1 do
        for x = r.x0, r.x1 do
            sum, n = sum + math.abs(a[y * W + x] - b[y * W + x]), n + 1
        end
    end
    return sum / n
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end
local function capture(commands)
    shot = nil
    commands:spawn({ Screenshot = Screenshot.primary_window(), ["core/net/sync"] = false })
end
local function levels(images, h) return images:get(h).texture_descriptor.mip_level_count end

local pictures = {}
step(after(1.5), function(world, commands) capture(commands) end)
step(function() return shot ~= nil end, function(world, commands, images)
    pictures.without = brightness(tostring(shot))
    commands:spawn({ ["texture/mipmaps"] = {}, ["core/net/sync"] = false })
    capture(commands)
end)
-- A picture while the mod has just begun, then two once the floor's levels are on the GPU.
step(function() return shot ~= nil end, function(world, commands, images)
    pictures.starting = brightness(tostring(shot))
end)
step(function(world, commands, images) return levels(images, floor_image) > 1 end, function() end)
step(after(0.5), function(world, commands) capture(commands) end)
step(function() return shot ~= nil end, function(world, commands)
    pictures.with = brightness(tostring(shot))
end)
step(after(0.3), function(world, commands) capture(commands) end)
step(function() return shot ~= nil end, function(world, commands, images)
    pictures.later = brightness(tostring(shot))
    local mean0, without = spread(pictures.without, FLOOR)
    local mean1, with = spread(pictures.with, FLOOR)
    print(string.format("[texture/mipmaps] far floor: brightness %.0f spread %.1f without the mod, %.0f spread %.1f with it",
        mean0, without, mean1, with))
    T("V1_the_far_floor_varies_less_with_the_mod", with < 0.25 * without and without > 10,
        string.format("spread %.1f with, %.1f without", with, without))

    local lit, said = true, {}
    for _, name in ipairs({ "without", "starting", "with", "later" }) do
        local mean = spread(pictures[name], SCREEN)
        lit = lit and mean > 20
        said[#said + 1] = string.format("%s %.0f", name, mean)
    end
    local a, b = moved(pictures.without, pictures.starting, SCREEN), moved(pictures.with, pictures.later, SCREEN)
    T("V2_a_screen_keeps_moving_and_its_target_keeps_one_level",
        lit and a > 2 and b > 2 and levels(images, target) == 1,
        string.format("brightness %s; moved %.1f then %.1f; target %d levels", table.concat(said, ", "), a, b, levels(images, target)))
end)

local done = false
app:add_systems(Update, { World, Commands, ResMut[Assets[Image]] }, function(world, commands, images)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("TextureMipmapsVisibleSuite")
    elseif s.ready(world, commands, images) then
        s.act(world, commands, images)
        at, mark = at + 1, t
    elseif t - mark > 40 then
        T("step_" .. at .. "_timed_out", false, "")
        done = true
        suite.finish("TextureMipmapsVisibleSuite")
    end
end)
