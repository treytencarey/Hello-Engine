-- --host (windowed: which meshes a camera draws, `ViewVisibility`, comes only from a renderer)
-- `lod/range` with two cameras: Bevy tests a range per camera, so one prop shows a different level
-- to each. `ViewVisibility` is true when any camera drew the mesh, so each camera is also tried alone.
--
-- Fixture: zz_lod_range.gltf. zz_prop, at the origin, holds zz_prop_high { far = 6 } and zz_prop_low
-- { near = 6, far = 40 }, each a triangle facing +Z. The cameras look along -Z at it, from 2 m and
-- from 30 m.
--
--   V1 with both cameras on, both levels are drawn in the same frame
--   V2 the near camera alone draws the high level only
--   V3 the far camera alone draws the low level only
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local AssetServer = require("bevy::asset::AssetServer")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("LodRangeVisibleSuite")
local T = suite.assert_test

local root, near_cam, far_cam
app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzlodrangevis" },
        ["core/net/sync"] = false,
    })
    near_cam = commands:spawn({ Camera3d = {}, Camera = { order = 0, is_active = true },
        Transform = { translation = { x = 0.3, y = 0.3, z = 2 } } }):id()
    far_cam = commands:spawn({ Camera3d = {}, Camera = { order = 1, is_active = true },
        Transform = { translation = { x = 0.3, y = 0.3, z = 30 } } }):id()
end)

local function node(world, name)
    for _, e in ipairs(world:query({ iter_many = world:descendants(root), with = { "Name" } })) do
        if e:get("Name").name == name then return e end
    end
end

-- Whether a camera drew the node's mesh last frame; nil before it has one.
local function drawn(world, name)
    local n = node(world, name)
    local c = n and world:query({ iter_many = { n:id() }, with = { "Children" } })[1]
    local m = c and world:query({ iter_many = c:get("Children"), with = { "Mesh3d", "VisibilityRange" }, optional = { "ViewVisibility" } })[1]
    if m == nil then return nil end
    return m:get("ViewVisibility") == true
end

local function said(world)
    return string.format("high %s, low %s", tostring(drawn(world, "zz_prop_high")), tostring(drawn(world, "zz_prop_low")))
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end
-- Once `check` holds, or 5 s on, so a case that never gets there fails by its own name.
local function once(check) return function(world) return check(world) or t - mark > 5 end end

step(after(0.5), function(world, commands, assets)
    root = commands:spawn({
        SceneRoot = assets:load("modules/lod/range/tests/fixtures/zz_lod_range.gltf#Scene0"),
        ["gltf/mod_registry"] = {},
        Transform = {},
        ["core/net/sync"] = false,
    }):id()
end)
step(function(world) return drawn(world, "zz_prop_high") ~= nil and drawn(world, "zz_prop_low") ~= nil end, function() end)
step(once(function(world) return drawn(world, "zz_prop_high") and drawn(world, "zz_prop_low") end), function(world, commands)
    T("V1_both_levels_drawn_in_the_same_frame", drawn(world, "zz_prop_high") and drawn(world, "zz_prop_low"), said(world))
    commands:entity(far_cam):insert({ Camera = { order = 1, is_active = false } })
end)
step(once(function(world) return drawn(world, "zz_prop_high") and not drawn(world, "zz_prop_low") end), function(world, commands)
    T("V2_the_near_camera_draws_the_high_level_only", drawn(world, "zz_prop_high") and not drawn(world, "zz_prop_low"), said(world))
    commands:entity(near_cam):insert({ Camera = { order = 0, is_active = false } })
    commands:entity(far_cam):insert({ Camera = { order = 1, is_active = true } })
end)
step(once(function(world) return drawn(world, "zz_prop_low") and not drawn(world, "zz_prop_high") end), function(world)
    T("V3_the_far_camera_draws_the_low_level_only", drawn(world, "zz_prop_low") and not drawn(world, "zz_prop_high"), said(world))
end)

local done = false
app:add_systems(Update, { World, Commands, Res[AssetServer] }, function(world, commands, assets)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("LodRangeVisibleSuite")
    elseif s.ready(world) then
        s.act(world, commands, assets)
        at, mark = at + 1, t
    elseif t - mark > 30 then
        T("step_" .. at .. "_timed_out", false, said(world))
        done = true
        suite.finish("LodRangeVisibleSuite")
    end
end)
