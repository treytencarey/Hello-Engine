-- --host
-- `facing/look` on a client, headless. The walk's velocity is written as `movement/walk` leaves it,
-- so only facing turns anything here. The body's front is +Z; a camera's yaw y looks where a body
-- turned y + pi faces. The bodies are given `facing/look = {}`, so its defaults apply.
--
--   L1 standing, a look 30 degrees off (inside the 55 degree threshold) leaves the body still
--   L2 standing, a look 90 degrees off turns the body to face it, at `standing_turn_rate`
--   L3 moving, the body faces the look, however little it is off (strafing), at `turn_rate`
--   L4 another client's character is not turned here, nor given a target
--   L5 a hot reload of the client half while it stands, the look 20 degrees off: still after it, at
--      the standing rate; a look 90 degrees off after it turns the body
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Quat = require("bevy::math::Quat")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("FacingLookSuite")
local CLIENT = "modules/facing/look/client/init.lua"
local T = suite.assert_test

local own_net

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    own_net = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzfacinglook" },
        ["core/net/sync"] = false,
    }):id()
end)

local function named(world, name)
    for _, e in ipairs(world:query({ with = { "zz/facing" }, optional = { "facing", "Transform" } })) do
        if e:get("zz/facing").name == name then return e end
    end
end

--- Where the body's front points, as a yaw (radians, 0 along +Z).
local function heading(e)
    local f = Quat.mul_vec3(e:get("Transform").rotation, { x = 0, y = 0, z = 1 })
    return math.atan2(f.x, f.z)
end

local function near(a, b) return math.abs((a - b + math.pi) % (2 * math.pi) - math.pi) < 0.03 end

--- The camera yaw that looks `deg` degrees off a body facing +Z.
local function look(deg) return math.rad(deg) + math.pi end

local phase, clock = "spawn", 0
local reloaded
local done = false

app:add_systems(Update, { World, Commands }, function(world, commands)
    clock = clock + (world:delta_time() or 0)
    if done then return end
    local function step(next_phase) phase, clock = next_phase, 0 end
    local me, other = named(world, "me"), named(world, "other")

    if phase == "spawn" and clock > 0.2 then
        for _, name in ipairs({ "me", "other" }) do
            commands:spawn({
                ["zz/facing"] = { name = name },
                ["facing/look"] = {},
                ["core/net/owner"] = name == "me" and own_net or nil,
                Velocity3d = { linvel = { x = 0, y = 0, z = 0 }, angvel = { x = 0, y = 0, z = 0 } },
                Transform = {},
                camera = { yaw = look(30) },
                ["core/net/sync"] = false,
            })
        end
        step("glance")

    elseif phase == "glance" and me and me:has("facing") and clock > 0.5 then
        T("L1_standing_a_look_30_degrees_off_leaves_the_body_still", near(heading(me), 0),
            "heading " .. tostring(math.deg(heading(me))))
        for _, e in ipairs({ me, other }) do
            commands:entity(e:id()):entry("camera"):and_modify(function(c) c.yaw = look(90) end)
        end
        step("turn")

    elseif phase == "turn" and clock > 0.5 then
        T("L2_standing_a_look_90_degrees_off_turns_the_body_to_face_it_at_the_standing_rate",
            near(heading(me), math.rad(90)) and me:get("facing").turn_rate == 4,
            "heading " .. tostring(math.deg(heading(me))) .. ", rate " .. tostring(me:get("facing").turn_rate))
        for _, e in ipairs({ me, other }) do
            commands:entity(e:id()):entry("camera"):and_modify(function(c) c.yaw = look(110) end)
            commands:entity(e:id()):insert({
                Velocity3d = { linvel = { x = 1, y = 0, z = 0 }, angvel = { x = 0, y = 0, z = 0 } },
            })
        end
        step("moving")

    elseif phase == "moving" and clock > 0.5 then
        T("L3_moving_the_body_faces_the_look_though_only_20_degrees_off_at_the_moving_rate",
            near(heading(me), math.rad(110)) and me:get("facing").turn_rate == 10,
            "heading " .. tostring(math.deg(heading(me))) .. ", rate " .. tostring(me:get("facing").turn_rate))
        T("L4_another_clients_character_is_not_turned_here_nor_given_a_target",
            near(heading(other), 0) and other:has("facing") and other:get("facing").target == nil,
            "heading " .. tostring(math.deg(heading(other))) .. ", target " .. tostring(other:has("facing") and other:get("facing").target))
        commands:entity(me:id()):entry("camera"):and_modify(function(c) c.yaw = look(130) end)
        commands:entity(me:id()):insert({
            Velocity3d = { linvel = { x = 0, y = 0, z = 0 }, angvel = { x = 0, y = 0, z = 0 } },
        })
        write_file_bytes("assets/" .. CLIENT, read_file_bytes("assets/" .. CLIENT))
        step("reload")

    elseif phase == "reload" and clock > 1.5 then
        reloaded = { heading = heading(me), rate = me:get("facing").turn_rate }
        commands:entity(me:id()):entry("camera"):and_modify(function(c) c.yaw = look(200) end)
        step("after")

    elseif phase == "after" and clock > 0.6 then
        T("L5_after_a_hot_reload_standing_it_holds_within_the_threshold_and_turns_past_it",
            near(reloaded.heading, math.rad(110)) and reloaded.rate == 4 and near(heading(me), math.rad(200)),
            string.format("after the reload %.1f at %s, then %.1f", math.deg(reloaded.heading), tostring(reloaded.rate),
                math.deg(heading(me))))
        done = true
        suite.finish("FacingLookSuite")
    end

    if not done and clock > 10 then
        T("L0_reached_" .. phase, false, "")
        done = true
        suite.finish("FacingLookSuite")
    end
end):in_set("zz/facing_look_drive")
