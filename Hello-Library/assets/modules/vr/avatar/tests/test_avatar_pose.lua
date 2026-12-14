-- --host
-- `vr/avatar`'s pose on a client: this client's own player, fed the messages the engine's VR plugin
-- writes, one of each a frame as a headset does, through `vr/input`; and another client's copy.
--
--   AP1 the pose is in the body's own space: the head and hands held still while the body turns
--       and moves with its rig leave every number of the pose as it was
--   AP2 a hand's place undoes the body's scale
--   AP3 nothing crosses before the server declares the pose's sync
--   AP4 a still player sends once, then nothing
--   AP5 a moving player sends at most `send_rate` a second
--   AP6 the trigger curls the index finger and the grip the last three, past the deadzone
--   AP7 another client's pose eases toward what arrives, not jumping to it
--   AP8 the body's yaw holds through a glance, so the head turns on the neck; a turn past the neck's
--       reach drags the body round, the head staying at that reach
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local bevy = require("bevy::prelude")
local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")
local VrInputRaw = require("hello::vr_messages::VrInputRaw")
local VrPoseInput = require("hello::vr_messages::VrPoseInput")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("AvatarPoseSuite")

local IDENTITY = { x = 0, y = 0, z = 0, w = 1 }

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    local world_net = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzavp" },
        ["core/net/sync"] = false,
    }):id()
    commands:spawn({
        ["zz/player"] = {},
        ["vr/input"] = {},
        ["vr/avatar"] = {},
        avatar = {},
        ["core/net/owner"] = world_net,
        ["core/net/sync"] = { Transform = { authority = "client" } },
        Transform = { translation = { x = 5, y = 0, z = 0 }, rotation = Quat.from_rotation_y(0.3) },
        VmXrRig = { translation = { x = 5, y = 0, z = 0 }, yaw = 0.3 },
    })
    local other = commands:spawn({ ["zz/other_connection"] = {}, ["core/net/sync"] = false }):id()
    commands:spawn({
        ["zz/copy"] = {},
        ["vr/avatar"] = {},
        avatar = {},
        ["vr/avatar/pose"] = {
            h = { p = { x = 0, y = 1.6, z = 0 }, r = IDENTITY },
            cl = { p = { x = -0.2, y = 1, z = -0.3 }, r = IDENTITY },
            cr = { p = { x = 0.2, y = 1, z = -0.3 }, r = IDENTITY },
            by = 0,
            fl = { 0, 0, 0, 0, 0 },
            fr = { 0, 0, 0, 0, 0 },
            conf = { h = 2, l = 2, r = 2 },
        },
        ["core/net/owner"] = other,
        ["core/net/sync"] = false,
        Transform = {},
    })
end)

local function me(world)
    return world:query({
        with = { "zz/player" },
        optional = { "vr/avatar", "vr/avatar/pose", "vr/avatar/pose/live", "core/net/sync" },
    })[1]
end

local function copy(world)
    return world:query({
        with = { "zz/copy" },
        optional = { "vr/avatar/pose", "core/net/sync/vr/avatar/pose" },
    })[1]
end

local sends = 0
app:add_systems(Update, {
    Query[{
        changed = { "vr/avatar/pose" },
        with = { "zz/player" },
    }],
}, function(changed)
    sends = sends + #changed:iter()
end):in_set("zz/avatar_pose_edges")

local function close(a, b) return math.abs(a - b) < 0.002 end
local function same(a, b)
    return close(a.x, b.x) and close(a.y, b.y) and close(a.z, b.z) and (a.w == nil or close(a.w, b.w))
end
local function v3(v) return v and string.format("%.3f %.3f %.3f", v.x, v.y, v.z) or "none" end

-- What the headset says this frame, in tracking space.
local raw = {}
local pose = {
    hmd_position = { x = 0.1, y = 1.6, z = 0.05 },
    hmd_rotation = Quat.from_rotation_y(0.4),
    hmd_forward = { x = 0, y = 0, z = -1 },
    left_position = { x = -0.3, y = 1.1, z = -0.4 },
    left_rotation = Quat.from_rotation_x(0.5),
    left_forward = { x = 0, y = 0, z = -1 },
    right_position = { x = 0.25, y = 1.2, z = -0.35 },
    right_rotation = IDENTITY,
    right_forward = { x = 0, y = 0, z = -1 },
}
local wobble = false
local first

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(function(world) return me(world) ~= nil and me(world):has("vr/avatar/pose/live") end, function(world)
    first = me(world):get("vr/avatar/pose/live")
    suite.assert_test("AP3_nothing_crosses_before_the_sync", not me(world):has("vr/avatar/pose"), "")
end)
-- The body turns 0.8 to the left and walks 3 m; its rig goes with it, as `camera/vr` keeps it.
step(after(0.2), function(world, commands)
    commands:entity(me(world):id()):insert({
        Transform = { translation = { x = 5, y = 0, z = 3 }, rotation = Quat.from_rotation_y(1.1) },
        VmXrRig = { translation = { x = 5, y = 0, z = 3 }, yaw = 1.1 },
    })
end)
step(after(0.3), function(world, commands)
    local live = me(world):get("vr/avatar/pose/live")
    local ok = true
    for _, key in ipairs({ "h", "cl", "cr" }) do
        ok = ok and same(live[key].p, first[key].p) and same(live[key].r, first[key].r)
    end
    suite.assert_test("AP1_turning_and_walking_leave_the_pose_still", ok and close(live.by, first.by),
        "head " .. v3(first.h.p) .. " then " .. v3(live.h.p))
    -- the left hand, in tracking space, turned by the rig's 1.1 and put back by the body's 1.1
    suite.assert_test("AP1_a_hand_is_where_the_headset_says_about_the_body", same(live.cl.p, pose.left_position),
        v3(live.cl.p))
    commands:entity(me(world):id()):insert({
        Transform = { translation = { x = 5, y = 0, z = 3 }, rotation = Quat.from_rotation_y(1.1), scale = { x = 0.5, y = 0.5, z = 0.5 } },
    })
end)
step(after(0.3), function(world, commands)
    local live = me(world):get("vr/avatar/pose/live")
    suite.assert_test("AP2_the_body_s_scale_is_undone", same(live.cl.p, Vec3.mul(pose.left_position, { x = 2, y = 2, z = 2 })),
        v3(live.cl.p))
    commands:entity(me(world):id()):insert({
        Transform = { translation = { x = 5, y = 0, z = 3 }, rotation = Quat.from_rotation_y(1.1) },
        ["core/net/sync"] = { Transform = { authority = "client" }, ["vr/avatar/pose"] = { authority = "client" } },
    })
    sends = 0
end)
step(after(1), function(world)
    suite.assert_test("AP4_a_still_player_sends_once", sends == 1 and me(world):has("vr/avatar/pose"),
        tostring(sends) .. " sends")
    sends = 0
    wobble = true
end)
step(after(1), function(world)
    local rate = me(world):get("vr/avatar").send_rate
    -- a frame either side of the second
    suite.assert_test("AP5_a_moving_player_sends_at_most_send_rate", sends >= rate / 2 and sends <= rate + 1,
        tostring(sends) .. " sends in a second")
    wobble = false
    raw = { right_trigger = 1, right_grip = 0.53, left_trigger = 0, left_grip = 0.06 }
end)
step(after(0.3), function(world, commands)
    local live = me(world):get("vr/avatar/pose/live")
    local fr, fl = live.fr, live.fl
    suite.assert_test("AP6_the_trigger_curls_the_index_and_the_grip_the_rest",
        close(fr[2], 1) and close(fr[3], 0.5) and close(fr[5], 0.5) and close(fr[1], 0.75) and close(fl[3], 0),
        string.format("right %.2f %.2f %.2f %.2f %.2f, left grip %.2f", fr[1], fr[2], fr[3], fr[4], fr[5], fl[3]))
    local c = copy(world)
    suite.assert_test("AP7_another_client_s_copy_has_its_shadow", c:has("core/net/sync/vr/avatar/pose"), "")
    local want = c:get("core/net/sync/vr/avatar/pose")
    want.h = { p = { x = 1, y = 1.6, z = 0 }, r = IDENTITY }
    commands:entity(c:id()):insert({ ["core/net/sync/vr/avatar/pose"] = want })
end)
local partway
step(function(world) return copy(world):get("vr/avatar/pose").h.p.x > 0.01 end, function(world)
    partway = copy(world):get("vr/avatar/pose").h.p.x
end)
step(after(1), function(world)
    local x = copy(world):get("vr/avatar/pose").h.p.x
    suite.assert_test("AP7_it_eases_toward_what_arrives", partway < 0.6 and close(x, 1),
        string.format("first %.3f, after a second %.3f", partway, x))
end)
local function head_yaw(live) return Quat.to_euler(live.h.r, "YXZ")[1] end
local function wrap(a) return (a + math.pi) % (2 * math.pi) - math.pi end
local NECK = math.rad(55) -- the profile's `neck_yaw`
local body_before
step(after(0.1), function(world)
    body_before = me(world):get("vr/avatar/pose/live").by
    pose.hmd_rotation = Quat.from_rotation_y(0.4 + 0.5)
end)
step(after(0.3), function(world)
    local live = me(world):get("vr/avatar/pose/live")
    suite.assert_test("AP8_a_glance_turns_the_head_not_the_body",
        math.abs(wrap(live.by - body_before)) < 0.01 and math.abs(wrap(head_yaw(live) - live.by) - 0.5) < 0.01,
        string.format("body %.3f then %.3f, head %.3f", body_before, live.by, head_yaw(live)))
    pose.hmd_rotation = Quat.from_rotation_y(0.4 + 1.8)
end)
step(after(0.3), function(world)
    local live = me(world):get("vr/avatar/pose/live")
    local gap = wrap(head_yaw(live) - live.by)
    suite.assert_test("AP8_a_turn_past_the_neck_s_reach_drags_the_body", math.abs(gap - NECK) < 0.01,
        string.format("head %.3f past the body, the neck reaching %.3f", gap, NECK))
    pose.hmd_rotation = Quat.from_rotation_y(0.4)
end)

local done = false
app:add_systems(Update, {
    World,
    Commands,
    bevy.MessageWriter[VrInputRaw],
    bevy.MessageWriter[VrPoseInput],
}, function(world, commands, write_raw, write_pose)
    t = t + world:delta_time()
    write_raw:write(raw)
    if wobble then
        pose.right_position = { x = 0.25 + 0.1 * math.sin(t * 7), y = 1.2, z = -0.35 }
    else
        pose.right_position = { x = 0.25, y = 1.2, z = -0.35 }
    end
    write_pose:write(pose)
    if done then
        return
    end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("AvatarPoseSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 15 then
        suite.assert_test("AP0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("AvatarPoseSuite")
    end
end):in_set("zz/avatar_pose_drive")
