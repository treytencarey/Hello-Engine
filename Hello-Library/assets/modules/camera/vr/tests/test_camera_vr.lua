-- --host
-- `camera/vr` on this client's own player, with `vr/input` feeding it the messages the engine's VR
-- plugin writes, one of each a frame. What a headset shows is not here: the engine places the eyes
-- from the rig this writes.
--
--   CV1 the rig follows the player, at `height`
--   CV2 the right stick turns the rig, by strength, and right is negative yaw
--   CV3 `camera.yaw` is where the head looks, and the rig's turn counts
--   CV4 with `movement_direction = "body"`, the stick's turn only
--   CV5 one mirror, a child, at the headset's world pose, marked as the player's `camera/lens`
--   CV6 another player's copy gets no rig, mirror or binding
--   CV7 a reload keeps one mirror, the binding and the turn so far, and it still follows
--   CV8 leaving this client stops the mirror and takes the rig; coming back restores both
--   CV9 its removal takes the rig, the mirror and the binding
--   CV10 removed together with `input`, its cleanup brings no binding back
--   CV11 put back with the mod loading again, no old removal is taken for a new one: the rig, the
--        binding and a mirror that is on
--   CV12 a player handed a look (a crossing's `camera.yaw`) starts its rig from it, less the head's
--        own turn: it faces where it was handed, with the head where it is
--   CV13 ...and with `movement_direction = "body"`, the rig starts at the yaw as handed
--   CV14 `camera/vr/lift` raises the rig by its `y`, and its removal lowers it again
--   CV15 the headset's eyes (`VmXrEyeCamera`, spawned here as the engine does) are marked as the
--        player's lenses, listed in its `camera/lenses` beside the window's camera, and take the
--        world's `camera/look`; despawned and
--        spawned anew, they are marked again; `camera/vr` removed, no eye carries `camera/lens`.
--        It needs an engine that reflects `VmXrEyeCamera`: with an older one the spawn fails.
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local bevy = require("bevy::prelude")
local Quat = require("bevy::math::Quat")
local VrInputRaw = require("hello::vr_messages::VrInputRaw")
local VrPoseInput = require("hello::vr_messages::VrPoseInput")

local suite = helpers.create_suite("CameraVrSuite")

-- This client's world net, unconnected: what it owns here is in its `core/net/owns`.
local world_net

app:add_systems(Startup, { Commands }, function(commands)
    world_net = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzcvr" },
        ["core/net/sync"] = false,
    }):id()
end)

-- The carriers come once the net client has declared ownership: an owner stored before that is
-- linked when it is declared, with no edge of its own for the camera to see.
local spawned = false
app:add_systems(Update, { Query[{ with = { "LuaRelationship" } }], Commands }, function(declared, commands)
    if spawned then return end
    local ready = false
    for _, d in ipairs(declared:iter()) do ready = ready or d:get("LuaRelationship").source == "core/net/owner" end
    if not ready then return end
    spawned = true
    commands:spawn({
        ["zz/carrier"] = { name = "me" },
        ["camera/vr"] = {},
        ["vr/input"] = {},
        input = {},
        ["input/mode"] = { mode = "input/game" },
        ["core/net/owner"] = world_net,
        ["core/net/sync"] = false,
        Transform = { translation = { x = 4, y = 1, z = 2 } },
    })
    commands:spawn({
        ["zz/carrier"] = { name = "copy" },
        -- Another client's, as its replica names that client's connection.
        ["core/net/owner"] = commands:spawn({ ["zz/other_connection"] = {}, ["core/net/sync"] = false }):id(),
        ["camera/vr"] = {},
        input = {},
        ["core/net/sync"] = false,
        Transform = { translation = { x = 40, y = 1, z = 2 } },
    })
    commands:spawn({
        ["zz/carrier"] = { name = "together" },
        ["camera/vr"] = {},
        input = {},
        ["core/net/owner"] = world_net,
        ["core/net/sync"] = false,
        Transform = { translation = { x = 80, y = 1, z = 2 } },
    })
end)

local function carrier(world, name)
    for _, e in ipairs(world:query({
        with = { "zz/carrier" },
        optional = { "camera", "camera/vr", "VmXrRig", "input/game", "Children", "core/net/owner", "Transform" },
    })) do
        if e:get("zz/carrier").name == name then
            return e
        end
    end
end

local function mirrors_of(world, e)
    return world:query({
        iter_many = world:descendants(e:id()),
        with = { "camera/vr/mirror", "Camera" },
    })
end

local function close(a, b) return math.abs(a - b) < 0.01 end

local head = { x = 1, y = 1.5, z = -1 }
-- A headset sends a pose every frame: a level head looking along -Z in tracking space.
local raw, pose = {}, { hmd_position = head, hmd_rotation = { x = 0, y = 0, z = 0, w = 1 }, hmd_forward = { x = 0, y = 0, z = -1 } }
local yaw_before = 0

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(function(world)
    local me = carrier(world, "me")
    return me ~= nil and me:has("VmXrRig") and me:has("input/game") and #mirrors_of(world, me) == 1
end, function(world)
    local rig = carrier(world, "me"):get("VmXrRig")
    suite.assert_test("CV1_the_rig_is_at_the_player_at_height", close(rig.translation.x, 4) and close(rig.translation.y, 0.1) and close(rig.translation.z, 2),
        string.format("%.3f %.3f %.3f", rig.translation.x, rig.translation.y, rig.translation.z))
    raw = { right_stick_x = 1 }
end)
step(after(0.5), function(world)
    local rig = carrier(world, "me"):get("VmXrRig")
    -- 2 rad/s at full stick; the first frames wait for the action.
    suite.assert_test("CV2_full_stick_right_turns_at_turn_speed_negative", rig.yaw < -0.5 and rig.yaw > -1.2, tostring(rig.yaw))
    raw = {}
end)
step(after(0.3), function(world)
    yaw_before = carrier(world, "me"):get("VmXrRig").yaw
    raw = { right_stick_x = 0.575 }
end)
step(after(0.5), function(world)
    -- Half strength past the deadzone turns about half as fast as full.
    local turned = yaw_before - carrier(world, "me"):get("VmXrRig").yaw
    suite.assert_test("CV2_half_stick_turns_slower", turned > 0.2 and turned < 0.6, tostring(turned))
    raw = {}
end)
step(after(0.2), function(world, commands)
    -- The real rig's turn is the world's only turn from here on: a level head, looking along -Z in
    -- tracking space, then turned a quarter by the head.
    yaw_before = carrier(world, "me"):get("VmXrRig").yaw
    pose = {
        hmd_position = head,
        hmd_rotation = Quat.from_rotation_y(math.pi / 2),
        hmd_forward = { x = -1, y = 0, z = 0 },
    }
end)
step(after(0.3), function(world, commands)
    local cam = carrier(world, "me"):get("camera")
    suite.assert_test("CV3_yaw_is_where_the_head_looks", close(cam.yaw, yaw_before + math.pi / 2),
        string.format("%.3f against %.3f", cam.yaw, yaw_before + math.pi / 2))
    commands:entity(carrier(world, "me"):id()):patch({ ["camera/vr"] = { movement_direction = "body" } })
end)
step(after(0.3), function(world, commands)
    local me = carrier(world, "me")
    suite.assert_test("CV4_body_is_the_sticks_turn_only", close(me:get("camera").yaw, me:get("VmXrRig").yaw), tostring(me:get("camera").yaw))
    commands:entity(me:id()):patch({ ["camera/vr"] = { movement_direction = "head" } })
end)
step(after(0.3), function(world)
    local me = carrier(world, "me")
    local mirrors = mirrors_of(world, me)
    suite.assert_test("CV5_one_mirror_a_child_of_the_player", #mirrors == 1, tostring(#mirrors))
    local lens = world:get_entity(mirrors[1]:id()):get("camera/lens")
    suite.assert_test("CV5_it_is_marked_as_the_players_lens", lens ~= nil and lens.entity == me:id(),
        "lens=" .. tostring(lens and lens.entity))
    local rig = me:get("VmXrRig")
    local expect = Quat.mul_vec3(Quat.from_rotation_y(rig.yaw), head)
    local global = world:get_entity(mirrors[1]:id()).GlobalTransform:compute_transform()
    suite.assert_test("CV5_it_stands_at_the_headsets_world_pose",
        close(global.translation.x, rig.translation.x + expect.x)
        and close(global.translation.y, rig.translation.y + expect.y)
        and close(global.translation.z, rig.translation.z + expect.z),
        string.format("%.3f %.3f %.3f", global.translation.x, global.translation.y, global.translation.z))
    local turned = Quat.mul_vec3(global.rotation, { x = 0, y = 0, z = -1 })
    local look = Quat.mul_vec3(Quat.from_rotation_y(rig.yaw + math.pi / 2), { x = 0, y = 0, z = -1 })
    suite.assert_test("CV5_and_looks_where_it_looks", close(turned.x, look.x) and close(turned.z, look.z),
        string.format("%.3f %.3f", turned.x, turned.z))
    local copy = carrier(world, "copy")
    suite.assert_test("CV6_a_copy_gets_no_rig_mirror_or_binding",
        not copy:has("VmXrRig") and #mirrors_of(world, copy) == 0 and not copy:has("input/game"), "")
    yaw_before = rig.yaw
    write_file_bytes("assets/modules/camera/vr/client/init.lua", read_file_bytes("assets/modules/camera/vr/client/init.lua"))
end)
step(after(1.0), function(world, commands)
    local me = carrier(world, "me")
    suite.assert_test("CV7_after_a_reload_one_mirror", #mirrors_of(world, me) == 1, tostring(#mirrors_of(world, me)))
    suite.assert_test("CV7_the_turn_so_far_stays", close(me:get("VmXrRig").yaw, yaw_before), tostring(me:get("VmXrRig").yaw))
    suite.assert_test("CV7_the_binding_stays", (me:get("input/game") or {}).camera_vr ~= nil, "")
    commands:entity(me:id()):patch({ Transform = { translation = { x = 7, y = 1, z = 2 } } })
end)
step(after(0.3), function(world, commands)
    local me = carrier(world, "me")
    suite.assert_test("CV7_and_it_still_follows", close(me:get("VmXrRig").translation.x, 7), tostring(me:get("VmXrRig").translation.x))
    commands:entity(me:id()):remove("core/net/owner")
end)
step(after(0.3), function(world, commands)
    local me = carrier(world, "me")
    suite.assert_test("CV8_a_player_gone_elsewhere_has_no_rig", not me:has("VmXrRig"), "")
    suite.assert_test("CV8_and_its_mirror_stops", mirrors_of(world, me)[1]:get("Camera").is_active == false, "")
    commands:entity(me:id()):insert({ ["core/net/owner"] = world_net })
end)
step(after(0.3), function(world, commands)
    local me = carrier(world, "me")
    suite.assert_test("CV8_coming_back_restores_the_rig", me:has("VmXrRig"), "")
    local mirrors = mirrors_of(world, me)
    suite.assert_test("CV8_and_the_same_mirror", #mirrors == 1 and mirrors[1]:get("Camera").is_active == true, tostring(#mirrors))
    commands:entity(me:id()):remove("camera/vr")
    local together = carrier(world, "together")
    commands:entity(together:id()):remove("camera/vr", "input", "input/game")
    commands:entity(carrier(world, "copy"):id()):remove("camera/vr")
end)
step(after(0.5), function(world, commands)
    local me = carrier(world, "me")
    suite.assert_test("CV9_its_removal_takes_the_rig", not me:has("VmXrRig"), "")
    suite.assert_test("CV9_the_mirror", #world:query({ with = { "camera/vr/mirror" } }) == 0, "")
    suite.assert_test("CV9_and_the_binding", (me:get("input/game") or {}).camera_vr == nil, "")
    suite.assert_test("CV10_removed_with_input_no_binding_comes_back", not carrier(world, "together"):has("input/game"), "")
    commands:entity(me:id()):patch({ ["camera/vr"] = {} })
end)
step(after(1.0), function(world, commands)
    local me = carrier(world, "me")
    suite.assert_test("CV11_the_rig_is_back", me:has("VmXrRig"), "")
    suite.assert_test("CV11_the_binding_too", (me:get("input/game") or {}).camera_vr ~= nil, "")
    local mirrors = mirrors_of(world, me)
    suite.assert_test("CV11_and_one_mirror_that_is_on", #mirrors == 1 and mirrors[1]:get("Camera").is_active == true, tostring(#mirrors))
    -- The head is still turned a quarter in tracking space.
    for _, handed in ipairs({ { "handed_head", "head", 1.2 }, { "handed_body", "body", 0.7 } }) do
        commands:spawn({
            ["zz/carrier"] = { name = handed[1] },
            ["camera/vr"] = { movement_direction = handed[2] },
            camera = { yaw = handed[3] },
            ["vr/input"] = {},
            input = {},
            ["core/net/owner"] = world_net,
            ["core/net/sync"] = false,
            Transform = { translation = { x = 120, y = 1, z = 2 } },
        })
    end
end)
step(after(0.5), function(world)
    local h, b = carrier(world, "handed_head"), carrier(world, "handed_body")
    local hr, br = h and h:get("VmXrRig"), b and b:get("VmXrRig")
    suite.assert_test("CV12_a_handed_look_starts_the_rig_less_the_head_s_turn", hr ~= nil
        and close(hr.yaw, 1.2 - math.pi / 2) and close(h:get("camera").yaw, 1.2),
        hr and string.format("rig %.3f, camera %.3f", hr.yaw, h:get("camera").yaw) or "no rig")
    suite.assert_test("CV13_body_starts_the_rig_at_the_handed_yaw", br ~= nil and close(br.yaw, 0.7),
        br and string.format("rig %.3f", br.yaw) or "no rig")
end)
step(function() return true end, function(world, commands)
    commands:entity(carrier(world, "me"):id()):insert({ ["camera/vr/lift"] = { y = 0.4 } })
end)
step(after(0.3), function(world, commands)
    local me = carrier(world, "me")
    local y = me:get("VmXrRig").translation.y
    suite.assert_test("CV14_a_lift_raises_the_rig", close(y, 0.5), string.format("%.3f", y))
    commands:entity(me:id()):remove("camera/vr/lift")
end)
step(after(0.3), function(world, commands)
    local y = carrier(world, "me"):get("VmXrRig").translation.y
    suite.assert_test("CV14_and_its_removal_lowers_it", close(y, 0.1), string.format("%.3f", y))
    -- "me" is this client's only player in VR from here on, as a client has one.
    for _, name in ipairs({ "handed_head", "handed_body" }) do
        commands:entity(carrier(world, name):id()):remove("camera/vr")
    end
end)

-- The engine's eye cameras, as `vm_vr_stereo` spawns them: roots, not the player's children.
local function spawn_eyes(commands)
    for eye = 0, 1 do
        commands:spawn({
            Camera3d = {},
            Camera = { order = -10 - eye, is_active = false },
            Transform = {},
            VmXrEyeCamera = { eye = eye },
            ["core/net/sync"] = false,
        })
    end
end

local function eyes_of(world)
    return world:query({ with = { "VmXrEyeCamera" }, optional = { "camera/lens" } })
end

local function eyes_marked_for(world, id)
    local n = 0
    for _, eye in ipairs(eyes_of(world)) do
        local lens = eye:get("camera/lens")
        if lens ~= nil and lens.entity == id then n = n + 1 end
    end
    return n
end

step(after(0.3), function(world, commands)
    commands:spawn({ ["camera/look"] = { tonemapping = "Reinhard" }, ["core/net/sync"] = false })
    spawn_eyes(commands)
end)
local function eyes_looked(world)
    local n = 0
    for _, eye in ipairs(eyes_of(world)) do
        if world:get_entity(eye:id()):get("Tonemapping") == "Reinhard" then n = n + 1 end
    end
    return n
end

-- The look is written in `PostUpdate`, a frame part after the eyes are marked.
step(function(world)
    return eyes_marked_for(world, carrier(world, "me"):id()) == 2 and (eyes_looked(world) == 2 or t - mark > 3)
end, function(world, commands)
    local me = carrier(world, "me")
    local listed = world:get_entity(me:id()):get("camera/lenses") or {}
    local eyes, mirror = 0, false
    local mirror_id = mirrors_of(world, me)[1]:id()
    for _, lens in ipairs(listed) do
        local e = world:get_entity(lens)
        if e ~= nil and e:has("VmXrEyeCamera") then eyes = eyes + 1 end
        mirror = mirror or lens == mirror_id
    end
    suite.assert_test("CV15_both_eyes_are_the_players_lenses_beside_the_window", eyes == 2 and mirror and #listed == 3,
        string.format("eyes=%d mirror=%s listed=%d", eyes, tostring(mirror), #listed))
    suite.assert_test("CV15_and_both_take_the_worlds_look", eyes_looked(world) == 2, tostring(eyes_looked(world)))
    for _, eye in ipairs(eyes_of(world)) do
        commands:entity(eye:id()):despawn()
    end
end)
step(function(world) return #eyes_of(world) == 0 end, function(world, commands)
    spawn_eyes(commands)
end)
step(function(world) return eyes_marked_for(world, carrier(world, "me"):id()) == 2 end, function(world, commands)
    suite.assert_test("CV15_eyes_spawned_anew_are_marked_again", #eyes_of(world) == 2, tostring(#eyes_of(world)))
    commands:entity(carrier(world, "me"):id()):remove("camera/vr")
end)
step(after(0.5), function(world)
    local marked = 0
    for _, eye in ipairs(eyes_of(world)) do
        if eye:has("camera/lens") then marked = marked + 1 end
    end
    suite.assert_test("CV15_leaving_vr_unmarks_every_eye", #eyes_of(world) == 2 and marked == 0,
        string.format("eyes=%d marked=%d", #eyes_of(world), marked))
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
    if pose ~= nil then
        write_pose:write(pose)
    end
    if done then
        return
    end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("CameraVrSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 15 then
        suite.assert_test("CV0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("CameraVrSuite")
    end
end):in_set("zz/camera_vr_drive")
