-- --host (windowed: `ViewVisibility` comes only from a renderer)
-- What a camera sees of a body, with a window: one camera at 2.3 m looking along -Z.
--
--   AV1 the box `animation` grows keeps a body drawn when only the space over its head is in view, as
--       for hands raised over the head: a copy whose box the test puts back to the loader's is culled
--   AV2 another player's body in front of the camera is posed, its hand at its controller
--   AV3 another player's body behind the camera is not posed: no camera saw it
--   AV4 this client's own body behind the camera is posed all the same
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Net = require("modules/core/net/shared/net.lua")
local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")

local suite = helpers.create_suite("AvatarVisibleSuite")

local IDENTITY = { x = 0, y = 0, z = 0, w = 1 }
local MODEL = { model = "modules/avatar/tests/fixtures/humanoid_mixamo", scene = ".gltf#Scene0", clips = {} }
-- the left controller ahead and to the side, in the body's space
local REACH = { x = 0.35, y = 0.35, z = 0.2 }

local function tracked()
    return {
        h = { p = { x = 0, y = 0.7, z = 0.03 }, r = IDENTITY },
        cl = { p = REACH, r = IDENTITY },
        cr = { p = { x = -0.3, y = 0.6, z = 0.25 }, r = IDENTITY },
        by = 0,
        fl = { 0, 0, 0, 0, 0 },
        fr = { 0, 0, 0, 0, 0 },
        conf = { h = 2, l = 2, r = 2 },
    }
end

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    local own_net = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzavvis" },
        ["core/net/sync"] = false,
    }):id()
    local other = commands:spawn({ ["zz/other_connection"] = {}, ["core/net/sync"] = false }):id()
    commands:spawn({ Camera3d = {}, Camera = { order = 0 }, Transform = { translation = { x = 0, y = 2.3, z = 0 } } })
    for _, b in ipairs({
        { name = "front", z = -6, owner = other },
        { name = "behind", z = 6, owner = other },
        { name = "mine", z = 8, owner = own_net },
    }) do
        commands:spawn({
            ["zz/body"] = { name = b.name },
            ["vr/avatar"] = { hide_head = false },
            avatar = {},
            ["vr/avatar/pose"] = tracked(),
            ["core/net/owner"] = b.owner,
            ["core/net/sync"] = false,
            animation = MODEL,
            Transform = { translation = { x = 0, y = 0.9, z = b.z } },
        })
    end
    -- just below the view, side by side: only the space over their heads is in it
    for _, b in ipairs({ { name = "grown", x = -0.5 }, { name = "loader", x = 0.5 } }) do
        commands:spawn({
            ["zz/box"] = { name = b.name },
            animation = MODEL,
            ["core/net/sync"] = false,
            Transform = { translation = { x = b.x, y = 0.9, z = -1 } },
        })
    end
end)

local function named(world, marker, name)
    for _, e in ipairs(world:query({ with = { marker, "Transform" }, optional = { "avatar/rig" } })) do
        if e:get(marker).name == name then return e end
    end
end

local function meshes(world, e)
    return world:query({ iter_many = world:descendants(e:id()), with = { "SkinnedMesh", "Aabb" },
        optional = { "ViewVisibility", "animation/bounds/rest" } })
end

local function seen(world, e)
    for _, m in ipairs(meshes(world, e)) do
        if m:get("ViewVisibility") then return true end
    end
    return false
end

-- How far the body's left hand is from its controller, in metres.
local function off(world, e)
    for _, n in ipairs(world:query({ iter_many = world:descendants(e:id()), with = { "Name", "GlobalTransform" } })) do
        if n:get("Name").name == "mixamorig:LeftHand" then
            local t = e:get("Transform")
            local want = Vec3.add(t.translation, Quat.mul_vec3(t.rotation, REACH))
            return Vec3.distance(n.GlobalTransform:translation(), want)
        end
    end
    return math.huge
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(function(world)
    for _, name in ipairs({ "front", "behind", "mine" }) do
        local e = named(world, "zz/body", name)
        if not (e and e:get("avatar/rig") and e:get("avatar/rig").ready) then return false end
    end
    for _, name in ipairs({ "grown", "loader" }) do
        local e = named(world, "zz/box", name)
        local list = e and meshes(world, e) or {}
        if #list == 0 then return false end
        for _, m in ipairs(list) do
            if not m:has("animation/bounds/rest") then return false end
        end
    end
    return true
end, function(world, commands)
    for _, m in ipairs(meshes(world, named(world, "zz/box", "loader"))) do
        local rest = m:get("animation/bounds/rest")
        commands:entity(m:id()):insert({ Aabb = { center = rest.center, half_extents = rest.half_extents } })
    end
end)
step(after(1.0), function(world)
    local grown, loader = named(world, "zz/box", "grown"), named(world, "zz/box", "loader")
    suite.assert_test("AV1_the_grown_box_keeps_a_body_drawn_with_only_the_space_over_its_head_in_view",
        seen(world, grown) and not seen(world, loader),
        string.format("grown seen %s, loader's box seen %s", tostring(seen(world, grown)), tostring(seen(world, loader))))
    local front, behind, mine = named(world, "zz/body", "front"), named(world, "zz/body", "behind"), named(world, "zz/body", "mine")
    suite.assert_test("AV2_a_body_in_view_is_posed", seen(world, front) and off(world, front) < 0.05,
        string.format("seen %s, hand %.3f m off", tostring(seen(world, front)), off(world, front)))
    suite.assert_test("AV3_another_player_s_body_out_of_view_is_not_posed", not seen(world, behind) and off(world, behind) > 0.2,
        string.format("seen %s, hand %.3f m off", tostring(seen(world, behind)), off(world, behind)))
    suite.assert_test("AV4_this_client_s_own_body_out_of_view_is_posed", not seen(world, mine) and off(world, mine) < 0.05,
        string.format("seen %s, hand %.3f m off", tostring(seen(world, mine)), off(world, mine)))
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("AvatarVisibleSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("AV0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("AvatarVisibleSuite")
    end
end):in_set("zz/avatar_visible_drive")
