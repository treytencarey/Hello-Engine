-- `vr/avatar`'s solve on both test models, each playing its idle as a production model plays one,
-- read where the bones are after Bevy's propagation.
--
--   AS1 each hand reaches its controller, within 2 cm, on both skeletons
--   AS2 the head turns as the headset turns
--   AS3 this client's own head collapses once tracked; another player's does not
--   AS4 a controller lost lets its arm go back to the clip
--   AS5 seen from a camera, another body farther than its fingers' `within` keeps the clip's fingers,
--       one farther than `detail.body` plays the clip alone; this client's own is posed whole
--   AS6 the elbow folds toward the arm's front, the side it folds to at rest, read from copies
--       nothing tracks
--   AS7 a controller's roll is shared along the forearm (over its twist bones where the rig has them),
--       not all taken at the wrist
--   AS8 the head looks where the headset looks and the hips face where the body faces, though the
--       first tracked frame looked aside, read against untracked copies
--   AS9 the headset asks `avatar` for the hands: `avatar/hands["vr/avatar"]` at priority 10, each
--       controller's place and its curls
--   AS10 a game's request at priority 0 never moves a tracked hand
--   AS11 `vr/avatar` taken off hands the right hand over to the game's request, and the left arm to the clip
-- A body of this client's own, standing on its floor 0.9 m below its origin (each ankle 0.08 above it):
--   AL1 the feet stay put while the head sways within `step_distance`, and the hips follow it
--   AL2 the head carried past it steps one foot, then the other, each within `step_time`, to under the hips
--   AL3 the body turned past `step_angle` steps, the feet turning with it
--   AL4 a lowered head bends the knees forward, the feet on the floor, the thigh rolled by the rig's
--       knee fold so the knee folds toward its front, read from a copy nothing tracks (this clip
--       never rolls a thigh, so this guards the fold the rig found, not the roll itself)
--   AL5 a head above standing leaves the hips at their standing height and the feet on the floor
--   AL6 walking hands the legs to the clip; standing again plants them
--   AC2 a calibration grows the body about its floor: the feet stay on it, the hips stand at their grown
--       height, and another player's copy grows the same; `vr/avatar` taken off puts the model back
--       to its own size
--   AL7 a head lowered past `crouch_at` of standing plays the crouch (its own `animation/action`) on a
--       model with a `crouch` clip, holds it until 0.05 above the line, and stands again; a model
--       with none gets no action
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("AvatarSolveSuite")

local IDENTITY = { x = 0, y = 0, z = 0, w = 1 }
-- in the body's space, the model 0.9 m down (`animation`'s offset), its shoulders at 0.53 m and its
-- head at 0.69, facing +Z with its left at +X; a headset looks down its own -Z, so a head looking
-- the model's way is turned half round
local LEFT = { x = 0.35, y = 0.35, z = 0.2 }
local RIGHT = { x = -0.3, y = 0.6, z = 0.25 }

local AHEAD_LOOK = Quat.from_rotation_y(math.pi)
-- AS10's game asks for the right hand here, held as for a handshake
local GAME = { x = -0.25, y = 0.25, z = 0.2 }
local SHAKE = Quat.from_rotation_x(-math.pi / 2)
local function pose(left_conf)
    return {
        h = { p = { x = 0, y = 0.7, z = 0.03 }, r = AHEAD_LOOK },
        cl = { p = LEFT, r = IDENTITY },
        cr = { p = RIGHT, r = IDENTITY },
        by = math.pi,
        fl = { 0, 0, 0, 0, 0 },
        fr = { 0.5, 1, 0.5, 0.5, 0.5 },
        conf = { h = 2, l = left_conf, r = 2 },
    }
end

local function model(style)
    return {
        model = "modules/avatar/tests/fixtures/humanoid_" .. style,
        scene = ".gltf#Scene0",
        clips = { idle = ".gltf#Animation0" },
    }
end

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    local world_net = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzavs" },
        ["core/net/sync"] = false,
    }):id()
    local other = commands:spawn({ ["zz/other_connection"] = {}, ["core/net/sync"] = false }):id()
    for k, style in ipairs({ "mixamo", "ue" }) do
        local first = pose(2)
        if style == "mixamo" then
            first.h.r, first.by = Quat.from_rotation_y(math.pi + 0.6), math.pi + 0.3
        end
        commands:spawn({
            ["zz/body"] = { name = style },
            ["vr/avatar"] = {},
            avatar = {},
            ["vr/avatar/pose"] = first,
            animation = model(style),
            ["core/net/owner"] = other,
            ["core/net/sync"] = false,
            Transform = { translation = { x = 3 * k, y = 0, z = 0 }, rotation = Quat.from_rotation_y(0.4 * k) },
        })
    end
    for k, style in ipairs({ "mixamo", "ue" }) do
        -- the same model untracked, unturned and still: its bones stay at rest
        commands:spawn({
            ["zz/rest"] = { name = style },
            animation = { model = "modules/avatar/tests/fixtures/humanoid_" .. style, scene = ".gltf#Scene0", clips = {} },
            ["core/net/sync"] = false,
            Transform = { translation = { x = 3 * k, y = 0, z = 20 } },
        })
    end
    commands:spawn({
        ["zz/body"] = { name = "legs" },
        ["vr/avatar"] = {},
        avatar = {},
        ["vr/avatar/pose/live"] = pose(2),
        animation = model("mixamo"),
        ["core/net/owner"] = world_net,
        ["core/net/sync"] = false,
        Transform = { translation = { x = -8, y = 0, z = 0 } },
    })
    commands:spawn({
        ["zz/body"] = { name = "crouch" },
        ["vr/avatar"] = {},
        avatar = {},
        ["vr/avatar/pose/live"] = pose(2),
        animation = {
            model = "modules/avatar/tests/fixtures/humanoid_mixamo",
            scene = ".gltf#Scene0",
            clips = { idle = ".gltf#Animation0", crouch = ".gltf#Animation0" },
        },
        ["core/net/owner"] = world_net,
        ["core/net/sync"] = false,
        Transform = { translation = { x = -12, y = 0, z = 0 } },
    })
    commands:spawn({
        ["zz/body"] = { name = "mine" },
        ["vr/avatar"] = {},
        avatar = {},
        ["vr/avatar/pose/live"] = pose(2),
        animation = model("ue"),
        ["core/net/owner"] = world_net,
        ["core/net/sync"] = false,
        Transform = { translation = { x = -3, y = 0, z = 0 } },
    })
    commands:spawn({
        ["zz/body"] = { name = "game" },
        ["vr/avatar"] = {},
        avatar = {},
        ["avatar/hands"] = { game = { priority = 0, right = { p = GAME, r = SHAKE } } },
        ["vr/avatar/pose/live"] = pose(2),
        animation = model("mixamo"),
        ["core/net/owner"] = world_net,
        ["core/net/sync"] = false,
        Transform = { translation = { x = -16, y = 0, z = 0 } },
    })
end)

-- A body's rig handle for `role`: its link to the bone (`avatar/rig/bone`).
local function link_of(world, body, role)
    for _, h in ipairs(world:query({ iter_many = body:get("avatar/rig/bones") or {}, with = { "avatar/rig/bone" } })) do
        if h:get("avatar/rig/bone").role == role then return h:get("avatar/rig/bone") end
    end
end

local function bodies(world)
    local out = {}
    for _, e in ipairs(world:query({ with = { "zz/body" }, optional = { "vr/avatar", "avatar", "avatar/solver", "avatar/rig", "avatar/rig/bones", "vr/avatar/solver", "vr/avatar/legs/feet", "vr/avatar/pose", "avatar/fingers", "avatar/hands", "Transform", "Children",
        "animation/action", "animation/playing" } })) do
        out[e:get("zz/body").name] = e
    end
    return out
end

local function bone(world, body, names)
    for _, id in ipairs(world:descendants(body:id())) do
        local ent = world:get_entity(id)
        if ent:has("Name") and names[ent:get("Name").name] then
            return ent.GlobalTransform:compute_transform()
        end
    end
end

local LEFT_HAND = { ["mixamorig:LeftHand"] = true, hand_l = true }
local RIGHT_HAND = { ["mixamorig:RightHand"] = true, hand_r = true }
local HEAD = { ["mixamorig:Head"] = true, head = true }

local function local_rotation(world, body, name)
    for _, id in ipairs(world:descendants(body:id())) do
        local ent = world:get_entity(id)
        if ent:has("Name") and ent:get("Name").name == name then
            return ent:get("Transform").rotation
        end
    end
end

local function with_detail(commands, body, detail)
    local avatar = {}
    for k, v in pairs(body:get("avatar")) do avatar[k] = v end
    avatar.detail = { body = detail.body }
    local fingers = {}
    for k, v in pairs(body:get("avatar/fingers")) do fingers[k] = v end
    fingers.within = detail.fingers
    commands:entity(body:id()):insert({ avatar = avatar, ["avatar/fingers"] = fingers })
end

local function in_world(body, p)
    local t = body:get("Transform")
    return Vec3.add(t.translation, Quat.mul_vec3(t.rotation, p))
end
local function v3(v) return v and string.format("%.3f %.3f %.3f", v.x, v.y, v.z) or "none" end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

local head_before
step(function(world)
    local b = bodies(world)
    for _, name in ipairs({ "mixamo", "ue", "mine", "legs", "crouch", "game" }) do
        local rig = b[name] and b[name]:get("avatar/rig")
        if not (rig and rig.ready) then return false end
    end
    return true
end, function() end)
-- the fade in is a quarter second
step(after(1), function(world, commands)
    local b = bodies(world)
    for _, name in ipairs({ "mixamo", "ue" }) do
        local left = bone(world, b[name], LEFT_HAND)
        local right = bone(world, b[name], RIGHT_HAND)
        local want_l, want_r = in_world(b[name], LEFT), in_world(b[name], RIGHT)
        suite.assert_test("AS1_" .. name .. "_hands_reach_their_controllers",
            left and right and Vec3.distance(left.translation, want_l) < 0.02 and Vec3.distance(right.translation, want_r) < 0.02,
            "left " .. v3(left and left.translation) .. " want " .. v3(want_l) .. ", right " .. v3(right and right.translation) .. " want " .. v3(want_r))
    end
    local entry = (b.mine:get("avatar/hands") or {})["vr/avatar"]
    suite.assert_test("AS9_the_headset_asks_avatar_for_the_hands",
        entry ~= nil and entry.priority == 10 and entry.left ~= nil and entry.right ~= nil
            and Vec3.distance(entry.left.p, LEFT) < 1e-4 and Vec3.distance(entry.right.p, RIGHT) < 1e-4
            and entry.right.curl[2] == 1,
        entry and string.format("priority %s", tostring(entry.priority)) or "no entry")
    local held = bone(world, b.game, RIGHT_HAND)
    suite.assert_test("AS10_a_game_s_priority_0_request_never_moves_a_tracked_hand",
        Vec3.distance(held.translation, in_world(b.game, RIGHT)) < 0.02,
        "right " .. v3(held.translation) .. " want " .. v3(in_world(b.game, RIGHT)))
    commands:entity(b.game:id()):remove("vr/avatar")
    for _, name in ipairs({ "mixamo", "ue" }) do
        local rest = world:query({ with = { "zz/rest" } })
        for _, c in ipairs(rest) do
            if c:get("zz/rest").name == name then rest = c break end
        end
        local root = b[name]:get("Transform").rotation
        local p = b[name]:get("vr/avatar/pose")
        local function front(role)
            -- the model's front, +Z at rest, carried by the bone as it stands now
            local bone_name = link_of(world, b[name], role).name
            local at_rest = nil
            for _, id in ipairs(world:descendants(rest:id())) do
                local ent = world:get_entity(id)
                if ent:has("Name") and ent:get("Name").name == bone_name then
                    at_rest = ent.GlobalTransform:compute_transform().rotation
                end
            end
            local now = nil
            for _, id in ipairs(world:descendants(b[name]:id())) do
                local ent = world:get_entity(id)
                if ent:has("Name") and ent:get("Name").name == bone_name then
                    now = ent.GlobalTransform:compute_transform().rotation
                end
            end
            return Quat.mul_vec3(now, Quat.mul_vec3(Quat.inverse(at_rest), { x = 0, y = 0, z = 1 }))
        end
        local look = Quat.mul_vec3(Quat.mul_quat(root, p.h.r), { x = 0, y = 0, z = -1 })
        local facing = Quat.mul_vec3(Quat.mul_quat(root, Quat.from_rotation_y(p.by)), { x = 0, y = 0, z = -1 })
        local head, hips = front("Head"), Vec3.normalize(Vec3.with_y(front("Hips"), 0))
        suite.assert_test("AS8_" .. name .. "_the_head_looks_where_the_headset_looks", Vec3.dot(head, look) > 0.99,
            string.format("%.3f along the headset's look", Vec3.dot(head, look)))
        suite.assert_test("AS8_" .. name .. "_the_hips_face_where_the_body_faces", Vec3.dot(hips, facing) > 0.99,
            string.format("%.3f along the body's facing", Vec3.dot(hips, facing)))
    end
    head_before = bone(world, b.ue, HEAD).rotation
    local turned = pose(2)
    turned.h.r = Quat.mul_quat(Quat.from_rotation_y(0.5), AHEAD_LOOK)
    commands:entity(b.ue:id()):insert({ ["core/net/sync/vr/avatar/pose"] = turned })

    local own = bone(world, b.mine, HEAD)
    local other = bone(world, b.ue, HEAD)
    suite.assert_test("AS3_this_client_s_own_head_collapses", own.scale.y < other.scale.y * 0.001,
        string.format("own %.6f, another's %.6f", own.scale.y, other.scale.y))
end)
step(after(1), function(world, commands)
    local b = bodies(world)
    local now = bone(world, b.ue, HEAD).rotation
    local turn = Quat.mul_quat(now, Quat.inverse(head_before))
    suite.assert_test("AS2_the_head_turns_as_the_headset_turns", Quat.abs_diff_eq(turn, Quat.from_rotation_y(0.5), 0.01)
        or Quat.abs_diff_eq(Quat.mul_quat(turn, { x = 0, y = 0, z = 0, w = -1 }), Quat.from_rotation_y(0.5), 0.01),
        string.format("turned %.3f %.3f %.3f %.3f", turn.x, turn.y, turn.z, turn.w))
    commands:entity(b.mixamo:id()):insert({ ["core/net/sync/vr/avatar/pose"] = pose(0) })
end)
step(after(1), function(world)
    local b = bodies(world)
    local left = bone(world, b.mixamo, LEFT_HAND)
    local right = bone(world, b.mixamo, RIGHT_HAND)
    suite.assert_test("AS4_a_lost_controller_lets_its_arm_go",
        Vec3.distance(left.translation, in_world(b.mixamo, LEFT)) > 0.1
            and Vec3.distance(right.translation, in_world(b.mixamo, RIGHT)) < 0.02,
        "left " .. v3(left.translation) .. " from " .. v3(in_world(b.mixamo, LEFT)))
    local game_left, game_right = bone(world, b.game, LEFT_HAND), bone(world, b.game, RIGHT_HAND)
    local entries = b.game:get("avatar/hands") or {}
    suite.assert_test("AS11_leaving_vr_hands_the_right_hand_to_the_game_s_request",
        entries["vr/avatar"] == nil and Vec3.distance(game_right.translation, in_world(b.game, GAME)) < 0.02
            and Vec3.distance(game_left.translation, in_world(b.game, LEFT)) > 0.1,
        "right " .. v3(game_right.translation) .. " want " .. v3(in_world(b.game, GAME))
            .. ", left " .. v3(game_left.translation) .. " from " .. v3(in_world(b.game, LEFT)))
end)
-- The right hand ahead of the chest, below the shoulder, held as for a handshake (the controller's
-- fingers ahead, its +X, the back of a right hand, to the body's right), so the elbow bends; the elbow's pole is kept from following the wrist's roll, so rolling the
-- controller moves no elbow and every bone's turn about the forearm is the roll's alone.
local ARM = {
    mixamo = { upper = "mixamorig:RightArm", lower = "mixamorig:RightForeArm", hand = "mixamorig:RightHand", twists = {} },
    ue = { upper = "upperarm_r", lower = "lowerarm_r", hand = "hand_r", twists = { "lowerarm_twist_01_r", "lowerarm_twist_02_r" } },
}
local AHEAD = Quat.from_rotation_x(-math.pi / 2)
local function reaching(roll)
    local p = pose(2)
    p.cr = { p = { x = -0.15, y = 0.4, z = 0.3 }, r = Quat.mul_quat(AHEAD, Quat.from_rotation_y(math.pi + roll)) }
    return p
end
local function named(world, root, name)
    for _, id in ipairs(world:descendants(root:id())) do
        local ent = world:get_entity(id)
        if ent:has("Name") and ent:get("Name").name == name then
            return ent.GlobalTransform:compute_transform()
        end
    end
end
local function rest_copy(world, style)
    for _, e in ipairs(world:query({ with = { "zz/rest" } })) do
        if e:get("zz/rest").name == style then return e end
    end
end
-- how far `q` turns about the unit `axis`
local function twist(q, axis)
    local a = 2 * math.atan(Vec3.dot({ x = q.x, y = q.y, z = q.z }, axis), q.w)
    return (a + math.pi) % (2 * math.pi) - math.pi
end
local before = {}
step(function() return true end, function(world, commands)
    local b = bodies(world)
    for _, style in ipairs({ "mixamo", "ue" }) do
        local avatar = {}
        for k, v in pairs(b[style]:get("avatar")) do avatar[k] = v end
        avatar.elbow = { out = avatar.elbow.out, back = avatar.elbow.back, down = avatar.elbow.down, roll = 0, stabilize = avatar.elbow.stabilize }
        commands:entity(b[style]:id()):insert({ avatar = avatar, ["core/net/sync/vr/avatar/pose"] = reaching(0) })
    end
end)
step(after(1.5), function(world, commands)
    local b = bodies(world)
    for _, style in ipairs({ "mixamo", "ue" }) do
        local arm, rest = ARM[style], rest_copy(world, style)
        local ru, rl = named(world, rest, arm.upper), named(world, rest, arm.lower)
        local rest_dir = Vec3.normalize(Vec3.sub(rl.translation, ru.translation))
        -- the arm's front at rest, the way the body faces, in the upper arm's own space
        local front = Quat.mul_vec3(Quat.inverse(ru.rotation), Vec3.reject_from_normalized({ x = 0, y = 0, z = 1 }, rest_dir))
        local u, l, h = named(world, b[style], arm.upper), named(world, b[style], arm.lower), named(world, b[style], arm.hand)
        local dir = Vec3.normalize(Vec3.sub(l.translation, u.translation))
        local folds = Vec3.normalize(Vec3.reject_from_normalized(Vec3.sub(h.translation, l.translation), dir))
        local facing = Vec3.normalize(Vec3.reject_from_normalized(Quat.mul_vec3(u.rotation, front), dir))
        suite.assert_test("AS6_" .. style .. "_the_elbow_folds_toward_the_arm_s_front", Vec3.dot(facing, folds) > 0.98,
            string.format("the front %.2f along the fold", Vec3.dot(facing, folds)))
        before[style] = {}
        for _, name in ipairs({ arm.upper, arm.lower, arm.twists[1] or arm.lower, arm.twists[2] or arm.lower, arm.hand }) do
            before[style][#before[style] + 1] = named(world, b[style], name).rotation
        end
        commands:entity(b[style]:id()):insert({ ["core/net/sync/vr/avatar/pose"] = reaching(1.2) })
    end
end)
step(after(1.5), function(world, commands)
    local b = bodies(world)
    for _, style in ipairs({ "mixamo", "ue" }) do
        local arm = ARM[style]
        local l, h = named(world, b[style], arm.lower), named(world, b[style], arm.hand)
        local axis = Vec3.normalize(Vec3.sub(h.translation, l.translation))
        local turned, widest = {}, 0
        for k, name in ipairs({ arm.upper, arm.lower, arm.twists[1] or arm.lower, arm.twists[2] or arm.lower, arm.hand }) do
            turned[k] = twist(Quat.mul_quat(named(world, b[style], name).rotation, Quat.inverse(before[style][k])), axis)
            if k > 1 then widest = math.max(widest, math.abs(turned[k] - turned[k - 1])) end
        end
        -- The solve shares the roll it reads against the hand's rest under the forearm; read here as
        -- the hand's own turn, a bent wrist makes the two differ (a twist does not add under a
        -- swing), so half shared reads up to about 0.6. All at one joint reads 1.
        local total = math.abs(turned[#turned])
        suite.assert_test("AS7_" .. style .. "_the_roll_is_shared_along_the_forearm", total > 0.8 and widest <= 0.65 * total,
            string.format("upper %.2f, forearm %.2f, %.2f, %.2f, hand %.2f", turned[1], turned[2], turned[3], turned[4], turned[5]))
    end
    commands:entity(b.mixamo:id()):insert({ ["core/net/sync/vr/avatar/pose"] = pose(0) })
    commands:entity(b.ue:id()):insert({ ["core/net/sync/vr/avatar/pose"] = pose(2) })
end)
-- a camera beside the Unreal body, 1.6 m from it, 3.4 m from the Mixamo one and 9 m from this client's
step(function() return true end, function(world, commands)
    local b = bodies(world)
    commands:spawn({ Camera3d = {}, Camera = { is_active = true }, Transform = { translation = { x = 6, y = 1.6, z = 0 } } })
    with_detail(commands, b.mixamo, { fingers = 2, body = 100 })
    with_detail(commands, b.ue, { fingers = 1, body = 1 })
    with_detail(commands, b.mine, { fingers = 1, body = 1 })
end)
step(after(1), function(world)
    local b = bodies(world)
    local seg = link_of(world, b.mixamo, "RightIndex1")
    local now = local_rotation(world, b.mixamo, seg.name)
    local right = bone(world, b.mixamo, RIGHT_HAND)
    suite.assert_test("AS5_fingers_beyond_their_detail_keep_the_clip",
        now and Quat.angle_between(now, seg.rest) < 0.05 and Vec3.distance(right.translation, in_world(b.mixamo, RIGHT)) < 0.02,
        string.format("index turned %.3f from rest, hand %.3f from its controller", now and Quat.angle_between(now, seg.rest) or -1,
            Vec3.distance(right.translation, in_world(b.mixamo, RIGHT))))
    local far = bone(world, b.ue, RIGHT_HAND)
    suite.assert_test("AS5_a_body_beyond_its_detail_plays_the_clip", Vec3.distance(far.translation, in_world(b.ue, RIGHT)) > 0.1,
        "hand " .. v3(far.translation) .. " controller " .. v3(in_world(b.ue, RIGHT)))
    local own = bone(world, b.mine, HEAD)
    local hand = bone(world, b.mine, RIGHT_HAND)
    suite.assert_test("AS5_this_client_s_own_body_is_posed_whole",
        own.scale.y < 0.001 and Vec3.distance(hand.translation, in_world(b.mine, RIGHT)) < 0.02,
        string.format("head %.6f, hand %.3f from its controller", own.scale.y, Vec3.distance(hand.translation, in_world(b.mine, RIGHT))))
end)

-- The legs body: its head at `x` across and `y` up in its own space, turned `turn` from ahead,
-- its controllers lost so the arms keep out of it.
local function standing(x, y, turn)
    local p = pose(0)
    p.h = { p = { x = x, y = y, z = 0.03 }, r = Quat.from_rotation_y(math.pi + turn) }
    p.by = math.pi + turn
    p.conf = { h = 2, l = 0, r = 0 }
    return p
end
local LEGS_ROOT = { x = -8, y = 0, z = 0 }
local FLOOR = -0.9
local ANKLE = FLOOR + 0.08
local FEET = { l = { ["mixamorig:LeftFoot"] = true }, r = { ["mixamorig:RightFoot"] = true } }
local function feet(world, body)
    return bone(world, body, FEET.l), bone(world, body, FEET.r)
end
local function flat_distance(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2) end
-- every frame while set: how many feet step at once, and how long each step took
local watch
local function watching(world)
    if not watch then return end
    local planted = bodies(world).legs:get("vr/avatar/legs/feet") or {}
    local busy = 0
    for _, key in ipairs({ "left", "right" }) do
        local f = planted[key]
        if f and f.step then
            busy = busy + 1
            if not watch.started[key] then watch.started[key] = t; watch.steps = watch.steps + 1 end
        elseif watch.started[key] then
            watch.longest = math.max(watch.longest, t - watch.started[key])
            watch.started[key] = nil
        end
    end
    watch.most = math.max(watch.most, busy)
end
local planted
step(function() return true end, function(world, commands)
    local b = bodies(world)
    commands:entity(b.legs:id()):insert({ ["vr/avatar/pose/live"] = standing(0, 0.7, 0) })
end)
step(after(1), function(world, commands)
    local l, r = feet(world, bodies(world).legs)
    planted = { l = l.translation, r = r.translation }
    commands:entity(bodies(world).legs:id()):insert({ ["vr/avatar/pose/live"] = standing(0.15, 0.7, 0) })
end)
step(after(1), function(world, commands)
    local b = bodies(world)
    local l, r = feet(world, b.legs)
    local hips = bone(world, b.legs, { ["mixamorig:Hips"] = true }).translation
    suite.assert_test("AL1_the_feet_stay_put_while_the_head_sways",
        Vec3.distance(l.translation, planted.l) < 0.01 and Vec3.distance(r.translation, planted.r) < 0.01
            and math.abs(l.translation.y - ANKLE) < 0.01 and hips.x - LEGS_ROOT.x > 0.1,
        "left " .. v3(l.translation) .. " was " .. v3(planted.l) .. ", right " .. v3(r.translation) .. " was " .. v3(planted.r)
            .. ", hips " .. v3(hips))
    watch = { started = {}, steps = 0, most = 0, longest = 0 }
    commands:entity(b.legs:id()):insert({ ["vr/avatar/pose/live"] = standing(0.5, 0.7, 0) })
end)
step(after(1.5), function(world, commands)
    local b = bodies(world)
    local l, r = feet(world, b.legs)
    -- under the head (0.03 ahead), as each ankle stands under the hips (0.01 behind)
    local home_l = { x = LEGS_ROOT.x + 0.5 + 0.095, z = 0.02 }
    local home_r = { x = LEGS_ROOT.x + 0.5 - 0.095, z = 0.02 }
    suite.assert_test("AL2_carried_past_step_distance_the_feet_step_one_at_a_time_to_under_the_hips",
        watch.steps >= 2 and watch.most == 1 and watch.longest <= 0.2 + 0.1
            and flat_distance(l.translation, home_l) < 0.03 and flat_distance(r.translation, home_r) < 0.03
            and math.abs(l.translation.y - ANKLE) < 0.01 and math.abs(r.translation.y - ANKLE) < 0.01,
        string.format("%d steps, at most %d at once, longest %.2f s; left %s, right %s", watch.steps, watch.most,
            watch.longest, v3(l.translation), v3(r.translation)))
    watch = nil
    commands:entity(b.legs:id()):insert({ ["vr/avatar/pose/live"] = standing(0.5, 0.7, 1.0) })
end)
step(after(1.5), function(world, commands)
    local b = bodies(world)
    local rest = rest_copy(world, "mixamo")
    local now = bone(world, b.legs, FEET.l).rotation
    local was = bone(world, rest, FEET.l).rotation
    local turn = twist(Quat.mul_quat(now, Quat.inverse(was)), { x = 0, y = 1, z = 0 })
    local planted = b.legs:get("vr/avatar/legs/feet")
    suite.assert_test("AL3_turned_past_step_angle_the_feet_step_and_turn",
        math.abs(turn - 1.0) < 0.05 and math.abs(planted.left.yaw - 1.0) < 0.01 and math.abs(planted.right.yaw - 1.0) < 0.01,
        string.format("left foot turned %.3f, yaws %.3f %.3f", turn, planted.left.yaw, planted.right.yaw))
    commands:entity(b.legs:id()):insert({ ["vr/avatar/pose/live"] = standing(0.5, 0.4, 0) })
end)
step(after(1.5), function(world, commands)
    local b = bodies(world)
    local l, r = feet(world, b.legs)
    local hip = bone(world, b.legs, { ["mixamorig:LeftUpLeg"] = true }).translation
    local knee = bone(world, b.legs, { ["mixamorig:LeftLeg"] = true }).translation
    local hips = bone(world, b.legs, { ["mixamorig:Hips"] = true }).translation
    local ahead = knee.z - (hip.z + l.translation.z) / 2
    suite.assert_test("AL4_a_lowered_head_bends_the_knees_forward_the_feet_on_the_floor",
        math.abs(l.translation.y - ANKLE) < 0.01 and math.abs(r.translation.y - ANKLE) < 0.01 and ahead > 0.05 and hips.y < -0.1,
        string.format("ankles %.3f %.3f, knee %.3f ahead, hips %s", l.translation.y, r.translation.y, ahead, v3(hips)))
    -- the thigh's front at rest, in its own space, carried by the thigh as it stands now: the shin
    -- swings back from it
    local rest = rest_copy(world, "mixamo")
    local ru, rl = named(world, rest, "mixamorig:LeftUpLeg"), named(world, rest, "mixamorig:LeftLeg")
    local rest_dir = Vec3.normalize(Vec3.sub(rl.translation, ru.translation))
    local front = Quat.mul_vec3(Quat.inverse(ru.rotation), Vec3.reject_from_normalized({ x = 0, y = 0, z = 1 }, rest_dir))
    local u = named(world, b.legs, "mixamorig:LeftUpLeg")
    local dir = Vec3.normalize(Vec3.sub(knee, u.translation))
    local folds = Vec3.normalize(Vec3.reject_from_normalized(Vec3.sub(l.translation, knee), dir))
    local facing = Vec3.normalize(Vec3.reject_from_normalized(Quat.mul_vec3(u.rotation, front), dir))
    suite.assert_test("AL4_the_knee_folds_toward_the_thigh_s_front", Vec3.dot(facing, folds) < -0.98,
        string.format("the front %.2f along the shin's swing", Vec3.dot(facing, folds)))
    commands:entity(b.legs:id()):insert({ ["vr/avatar/pose/live"] = standing(0.5, 1.0, 0) })
end)
step(after(1), function(world, commands)
    local b = bodies(world)
    local l, r = feet(world, b.legs)
    local hips = bone(world, b.legs, { ["mixamorig:Hips"] = true }).translation
    suite.assert_test("AL5_a_head_above_standing_leaves_the_hips_standing_and_the_feet_down",
        math.abs(hips.y - (FLOOR + 1.0)) < 0.01 and math.abs(l.translation.y - ANKLE) < 0.01 and math.abs(r.translation.y - ANKLE) < 0.01,
        string.format("hips %.3f, ankles %.3f %.3f", hips.y, l.translation.y, r.translation.y))
    commands:entity(b.legs:id()):insert({ ["animation/action"] = { state = "walk", speed = 1 } })
end)
step(after(1), function(world, commands)
    local b = bodies(world)
    local solver = b.legs:get("vr/avatar/solver")
    local planted = b.legs:get("vr/avatar/legs/feet") or {}
    suite.assert_test("AL6_walking_hands_the_legs_to_the_clip", solver.w_legs < 0.01 and planted.left == nil and planted.right == nil,
        string.format("w_legs %.3f, feet %s %s", solver.w_legs, tostring(planted.left), tostring(planted.right)))
    commands:entity(b.legs:id()):remove("animation/action")
end)
step(after(1), function(world)
    local b = bodies(world)
    local solver = b.legs:get("vr/avatar/solver")
    local l, r = feet(world, b.legs)
    suite.assert_test("AL6_standing_again_plants_them",
        solver.w_legs > 0.99 and (b.legs:get("vr/avatar/legs/feet") or {}).left ~= nil and math.abs(l.translation.y - ANKLE) < 0.01 and math.abs(r.translation.y - ANKLE) < 0.01,
        string.format("w_legs %.3f, ankles %.3f %.3f", solver.w_legs, l.translation.y, r.translation.y))
end)
local HIPS = { ["mixamorig:Hips"] = true }
-- how much bigger the body's hips are than the untracked copy's
local function grown(world, body)
    return bone(world, body, HIPS).scale.y / bone(world, rest_copy(world, "mixamo"), HIPS).scale.y
end
step(function() return true end, function(world, commands)
    local b = bodies(world)
    commands:entity(b.legs:id()):insert({ ["vr/avatar/calibration"] = { height = 1.9, scale = 1.2 },
        ["vr/avatar/pose/live"] = standing(0.5, 0.68 * 1.2 + 0.9 * 0.2, 0) })
    commands:entity(b.mixamo:id()):insert({ ["vr/avatar/calibration"] = { height = 1.9, scale = 1.2 } })
end)
step(after(1), function(world, commands)
    local b = bodies(world)
    local l, r = feet(world, b.legs)
    local hips = bone(world, b.legs, HIPS).translation
    suite.assert_test("AC2_a_calibration_grows_the_body_about_its_floor",
        math.abs(grown(world, b.legs) - 1.2) < 1e-3 and math.abs(l.translation.y - (FLOOR + 0.08 * 1.2)) < 0.01
            and math.abs(r.translation.y - (FLOOR + 0.08 * 1.2)) < 0.01 and math.abs(hips.y - (FLOOR + 1.0 * 1.2)) < 0.015,
        string.format("grown %.3f, ankles %.3f %.3f, hips %.3f", grown(world, b.legs), l.translation.y, r.translation.y, hips.y))
    suite.assert_test("AC2_another_player_s_copy_grows_the_same", math.abs(grown(world, b.mixamo) - 1.2) < 1e-3,
        string.format("grown %.3f", grown(world, b.mixamo)))
    commands:entity(b.legs:id()):remove("vr/avatar")
end)
step(after(0.5), function(world)
    suite.assert_test("AC2_vr_avatar_taken_off_puts_the_model_back_to_its_size", math.abs(grown(world, bodies(world).legs) - 1) < 1e-3,
        string.format("grown %.3f", grown(world, bodies(world).legs)))
end)
-- the head where the hips would hang at `share` of their standing height (1 m above the floor)
local function hips_at(world, share)
    return standing(0, FLOOR + share + bodies(world).crouch:get("avatar/rig").measure.spine_len, 0)
end
local function playing_of(body)
    local a, p = body:get("animation/action"), body:get("animation/playing")
    return string.format("action %s, playing %s", a and a.state or "none", p and p.state or "none")
end
step(function() return true end, function(world, commands)
    local b = bodies(world)
    commands:entity(b.crouch:id()):insert({ ["vr/avatar/pose/live"] = hips_at(world, 0.57) })
    commands:entity(b.mine:id()):insert({ ["vr/avatar/pose/live"] = hips_at(world, 0.57) })
end)
step(after(0.8), function(world, commands)
    local b = bodies(world)
    local a, p = b.crouch:get("animation/action"), b.crouch:get("animation/playing")
    -- this crouch clip is the idle, so the clip's hips stand at their full height
    local hips = bone(world, b.crouch, HIPS).translation
    suite.assert_test("AL7_a_head_past_crouch_at_plays_the_crouch_which_holds_the_legs_and_hips",
        a ~= nil and a.state == "crouch" and p ~= nil and p.state == "crouch" and b.crouch:get("vr/avatar/solver").w_legs < 0.01
            and hips.y > FLOOR + 0.95,
        playing_of(b.crouch) .. string.format(", w_legs %.3f, hips %.3f", b.crouch:get("vr/avatar/solver").w_legs, hips.y))
    suite.assert_test("AL7_a_model_with_no_crouch_clip_gets_no_action", not b.mine:has("animation/action"), playing_of(b.mine))
    commands:entity(b.crouch:id()):insert({ ["vr/avatar/pose/live"] = hips_at(world, 0.72) })
end)
step(after(0.5), function(world, commands)
    local b = bodies(world)
    local a = b.crouch:get("animation/action")
    suite.assert_test("AL7_it_holds_until_past_the_line", a ~= nil and a.state == "crouch", playing_of(b.crouch))
    commands:entity(b.crouch:id()):insert({ ["vr/avatar/pose/live"] = hips_at(world, 1) })
end)
step(after(0.5), function(world)
    local b = bodies(world)
    local p = b.crouch:get("animation/playing")
    suite.assert_test("AL7_standing_again_ends_it", not b.crouch:has("animation/action") and p ~= nil and p.state == "idle",
        playing_of(b.crouch))
end)

local done = false
app:add_systems(Update, { World, Commands, Query[{ with = { "GlobalTransform" } }] }, function(world, commands, globals)
    t = t + world:delta_time()
    if done then
        return
    end
    watching(world)
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("AvatarSolveSuite")
    elseif s.ready(world) then
        s.act(world, commands, globals)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("AS0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("AvatarSolveSuite")
    end
end):in_set("zz/avatar_solve_drive")
