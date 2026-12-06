-- `vr/avatar`'s server half on its own: the pose's sync, and the poses it passes on.
--
--   AS1 an added `vr/avatar` declares the pose's sync and the calibration's with client authority
--   AS2 a pose of numbers within reach stays
--   AS3 a pose with a point farther than `max_reach` from the body goes
--   AS4 a pose with a NaN goes, in a rotation, where no reach applies
--   AS6 a calibration within a person's range stays; a height or scale out of it goes
--   AS5 `vr/avatar` taken off a player that stays takes the sync off
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")

local suite = helpers.create_suite("AvatarServerSuite")

local IDENTITY = { x = 0, y = 0, z = 0, w = 1 }

app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({
        ["core/world/net"] = { mode = "server" },
        ["core/net/sync"] = false,
    })
    commands:spawn({
        ["zz/player"] = {},
        ["vr/avatar"] = {},
        ["core/net/sync"] = { Transform = { authority = "server" } },
        Transform = {},
    })
end)

local function me(world)
    return world:query({
        with = { "zz/player" },
        optional = { "vr/avatar", "vr/avatar/pose", "vr/avatar/calibration", "core/net/sync" },
    })[1]
end

local function pose(hand_x, hand_turn)
    return {
        h = { p = { x = 0, y = 1.6, z = 0 }, r = IDENTITY },
        cl = { p = { x = -0.2, y = 1, z = -0.3 }, r = IDENTITY },
        cr = { p = { x = hand_x, y = 1, z = -0.3 }, r = hand_turn or IDENTITY },
        by = 0,
        fl = { 0, 0, 0, 0, 0 },
        fr = { 0, 0, 0, 0, 0 },
        conf = { h = 2, l = 2, r = 2 },
    }
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(function(world) return me(world) ~= nil and me(world):get("vr/avatar").max_reach ~= nil end, function() end)
step(after(0.2), function(world, commands)
    local entry = me(world):get("core/net/sync")["vr/avatar/pose"]
    suite.assert_test("AS1_the_pose_syncs_from_its_owner", entry ~= nil and entry.authority == "client",
        entry and tostring(entry.authority) or "no entry")
    local c = me(world):get("core/net/sync")["vr/avatar/calibration"]
    suite.assert_test("AS1_the_calibration_syncs_from_its_owner", c ~= nil and c.authority == "client",
        c and tostring(c.authority) or "no entry")
    commands:entity(me(world):id()):insert({ ["vr/avatar/pose"] = pose(0.2) })
end)
step(after(0.2), function(world, commands)
    suite.assert_test("AS2_a_pose_within_reach_stays", me(world):has("vr/avatar/pose"), "")
    commands:entity(me(world):id()):insert({ ["vr/avatar/pose"] = pose(50) })
end)
step(after(0.2), function(world, commands)
    suite.assert_test("AS3_a_point_out_of_reach_goes", not me(world):has("vr/avatar/pose"), "")
    commands:entity(me(world):id()):insert({ ["vr/avatar/pose"] = pose(0.2, { x = 0 / 0, y = 0, z = 0, w = 1 }) })
end)
step(after(0.2), function(world, commands)
    suite.assert_test("AS4_a_nan_goes", not me(world):has("vr/avatar/pose"), "")
    commands:entity(me(world):id()):insert({ ["vr/avatar/calibration"] = { height = 1.72, scale = 1.02 } })
end)
step(after(0.2), function(world, commands)
    suite.assert_test("AS6_a_calibration_in_range_stays", me(world):has("vr/avatar/calibration"), "")
    commands:entity(me(world):id()):insert({ ["vr/avatar/calibration"] = { height = 1.72, scale = 3 } })
end)
step(after(0.2), function(world, commands)
    suite.assert_test("AS6_a_scale_out_of_range_goes", not me(world):has("vr/avatar/calibration"), "")
    commands:entity(me(world):id()):insert({ ["vr/avatar/calibration"] = { height = 0 / 0, scale = 1 } })
end)
step(after(0.2), function(world, commands)
    suite.assert_test("AS6_a_nan_height_goes", not me(world):has("vr/avatar/calibration"), "")
    commands:entity(me(world):id()):remove("vr/avatar")
end)
step(after(0.3), function(world)
    local e = me(world)
    suite.assert_test("AS5_taking_vr_avatar_off_takes_its_sync_off",
        e ~= nil and e:get("core/net/sync")["vr/avatar/pose"] == nil and e:get("core/net/sync")["vr/avatar/calibration"] == nil
            and e:get("core/net/sync").Transform ~= nil, "")
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then
        return
    end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("AvatarServerSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 15 then
        suite.assert_test("AS0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("AvatarServerSuite")
    end
end):in_set("zz/avatar_server_drive")
