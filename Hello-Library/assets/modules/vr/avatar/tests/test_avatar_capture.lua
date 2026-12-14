-- --host
-- This client's own body posed from the pose taken the same frame: its player fed the messages the
-- engine's VR plugin writes, through `vr/input`, with the left controller jumping 15 cm every frame.
--
--   CP1 every frame, the left hand is at the controller the pose holds that frame, not the frame
--       before's: the pose is taken before the solve and its parts
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local bevy = require("bevy::prelude")
local Net = require("modules/core/net/shared/net.lua")
local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")
local VrInputRaw = require("hello::vr_messages::VrInputRaw")
local VrPoseInput = require("hello::vr_messages::VrPoseInput")

local suite = helpers.create_suite("AvatarCaptureSuite")

local IDENTITY = { x = 0, y = 0, z = 0, w = 1 }
local MODEL = { model = "modules/avatar/tests/fixtures/humanoid_mixamo", scene = ".gltf#Scene0", clips = {} }
-- the body at x = 5, as its rig; the model hangs 0.9 m below, facing +Z, so a headset looking the
-- model's way is turned half round, and the left hand reaches to +X
local AT = { x = 5, y = 0, z = 0 }

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    local own_net = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzavc" },
        ["core/net/sync"] = false,
    }):id()
    commands:spawn({
        ["zz/player"] = {},
        ["vr/input"] = {},
        ["vr/avatar"] = { hide_head = false },
        avatar = {},
        animation = MODEL,
        ["core/net/owner"] = own_net,
        ["core/net/sync"] = { Transform = { authority = "client" } },
        Transform = { translation = AT },
        VmXrRig = { translation = AT, yaw = 0 },
    })
end)

local function me(world)
    return world:query({
        with = { "zz/player", "Transform" },
        optional = { "avatar/rig", "avatar/solver", "vr/avatar/pose/live" },
    })[1]
end

local function left_hand(world, e)
    for _, n in ipairs(world:query({ iter_many = world:descendants(e:id()), with = { "Name", "GlobalTransform" } })) do
        if n:get("Name").name == "mixamorig:LeftHand" then
            return n.GlobalTransform:translation()
        end
    end
end

local frame = 0
local pose = {
    hmd_position = { x = 0, y = 0.7, z = 0.03 },
    hmd_rotation = Quat.from_rotation_y(math.pi),
    hmd_forward = { x = 0, y = 0, z = 1 },
    left_position = { x = 0.35, y = 0.35, z = 0.2 },
    left_rotation = IDENTITY,
    left_forward = { x = 0, y = 0, z = -1 },
    right_position = { x = -0.3, y = 0.6, z = 0.25 },
    right_rotation = IDENTITY,
    right_forward = { x = 0, y = 0, z = -1 },
}
local raw = {}

local t, measuring, frames, worst, done = 0, false, 0, 0, false
app:add_systems(Update, {
    World,
    bevy.MessageWriter[VrInputRaw],
    bevy.MessageWriter[VrPoseInput],
}, function(world, write_raw, write_pose)
    t = t + world:delta_time()
    frame = frame + 1
    pose.left_position = { x = 0.35, y = 0.35, z = frame % 2 == 0 and 0.2 or 0.35 }
    write_raw:write(raw)
    write_pose:write(pose)
end):in_set("zz/avatar_capture_drive")

-- After propagation: where the hand ended this frame against the controller the pose holds now.
app:add_systems(Last, { World }, function(world)
    if done then return end
    local e = me(world)
    local rig, memo, live = e and e:get("avatar/rig"), e and e:get("avatar/solver"), e and e:get("vr/avatar/pose/live")
    if not measuring then
        if rig and rig.ready and memo and memo.w_hand_l and memo.w_hand_l > 0.999 and live and t > 3 then
            measuring = true
        elseif t > 20 then
            suite.assert_test("CP0_the_body_was_never_posed", false, "")
            done = true
            suite.finish("AvatarCaptureSuite")
        end
        return
    end
    local hand = left_hand(world, e)
    local root = e:get("Transform")
    local want = Vec3.add(root.translation, Quat.mul_vec3(root.rotation, Vec3.mul(root.scale, live.cl.p)))
    worst = math.max(worst, hand and Vec3.distance(hand, want) or math.huge)
    frames = frames + 1
    if frames == 60 then
        suite.assert_test("CP1_the_hand_is_at_this_frame_s_controller", worst < 0.02,
            string.format("worst %.3f m off over %d frames", worst, frames))
        done = true
        suite.finish("AvatarCaptureSuite")
    end
end)
