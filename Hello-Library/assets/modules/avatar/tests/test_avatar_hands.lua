-- --host
-- `avatar`'s hands, asked for through `avatar/hands`, with no headset: each body is this client's
-- own, on a test model playing its idle, read where the bones are after Bevy's propagation and
-- against a copy that asks for nothing. The model stands 0.9 m below the body's origin, facing +Z
-- with its left at +X, its shoulders 0.53 m up.
--
--   AH1 a desktop body's right hand is at its request's point, within 2 cm, on both skeletons, and
--       its left arm plays the clip
--   AH2 both hands placed 0.4 m apart ahead of the chest, each with an elbow pointing out: each hand at
--       its point, within 2 cm, and each elbow farther from the midline than its hand
--   AH3 the request removed, the hand fades back to the clip over the fade-out time
--   AH4 curls turn each finger segment by its share of its curl angle from its rest
--   AH5 a hand pose (a posed model of the same skeleton) sets the thumb's segments to its rotations,
--       within 1°, over a request's curls
--   AH6 the highest priority wins a hand's place, a separate higher one its fingers, and a tie goes to
--       the asker's name in order
--   AH7 a body with `avatar` and no request has no rig
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local json = require("modules/core/dkjson.lua")
local Net = require("modules/core/net/shared/net.lua")
local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")

local suite = helpers.create_suite("AvatarHandsSuite")

local FIXTURES = "modules/avatar/tests/fixtures/"
-- a handshake: the fingers forward (+Z), the palm toward the midline (`avatar/arms.grip_axes`)
local SHAKE = Quat.from_rotation_x(-math.pi / 2)
local RIGHT = { x = -0.2, y = 0.35, z = 0.3 }
local BOX_LEFT, BOX_RIGHT = { x = 0.2, y = 0.3, z = 0.35 }, { x = -0.2, y = 0.3, z = 0.35 }
local CAN = { 0.5, 0.75, 0.8, 0.8, 0.8 }
local GRIP = { 0.6, 0.85, 0.9, 0.9, 0.9 }
local ORDER = { thumb = 1, index = 2, middle = 3, ring = 4, pinky = 5 }

-- AH5's pose: the Mixamo model with each segment of its right thumb turned across the palm
local POSE = FIXTURES .. "zz_pose_mixamo.gltf"
local POSED = {}
do
    local doc = json.decode(read_file_bytes("assets/" .. FIXTURES .. "humanoid_mixamo.gltf"))
    for _, node in ipairs(doc.nodes) do
        local k = node.name and node.name:match("^mixamorig:RightHandThumb([123])$")
        if k then
            local r = node.rotation or { 0, 0, 0, 1 }
            local turned = Quat.normalize(Quat.mul_quat({ x = r[1], y = r[2], z = r[3], w = r[4] },
                Quat.from_rotation_z(0.6 + 0.2 * tonumber(k))))
            node.rotation = { turned.x, turned.y, turned.z, turned.w }
            POSED[node.name] = turned
        end
    end
    write_file_bytes("assets/" .. POSE, json.encode(doc))
end

local function model(style)
    return { model = FIXTURES .. "humanoid_" .. style, scene = ".gltf#Scene0", clips = { idle = ".gltf#Animation0" } }
end

local function hand(p, extra)
    local out = { p = p, r = SHAKE }
    for k, v in pairs(extra or {}) do out[k] = v end
    return out
end

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    local own = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzavh" },
        ["core/net/sync"] = false,
    }):id()
    local bodies = {
        { name = "mixamo", style = "mixamo", hands = { item = { priority = 0, right = hand(RIGHT) } } },
        { name = "ue", style = "ue", hands = { item = { priority = 0, right = hand(RIGHT) } } },
        { name = "box", style = "mixamo", hands = { box = {
            left = hand(BOX_LEFT, { elbow = { x = 1, y = 0, z = 0 } }),
            right = hand(BOX_RIGHT, { elbow = { x = -1, y = 0, z = 0 } }),
        } } },
        { name = "curls", style = "mixamo", hands = { can = { right = { curl = CAN } } } },
        { name = "pose", style = "mixamo", hands = { grip = { right = { curl = CAN, pose = POSE } } } },
        { name = "ranks", style = "mixamo", hands = {
            zb = { left = hand({ x = 0.3, y = 0.3, z = 0.2 }) },
            za = { left = hand({ x = 0.2, y = 0.45, z = 0.3 }) },
            hi = { priority = 5, right = hand(RIGHT, { curl = CAN }) },
            lo = { right = hand({ x = -0.3, y = 0.2, z = 0.1 }) },
            grip = { priority = 20, right = { curl = GRIP } },
        } },
        { name = "bare", style = "mixamo" },
        { name = "clip_mixamo", style = "mixamo" },
        { name = "clip_ue", style = "ue" },
    }
    for k, b in ipairs(bodies) do
        commands:spawn({
            ["zz/body"] = { name = b.name },
            avatar = {},
            ["avatar/hands"] = b.hands,
            animation = model(b.style),
            ["core/net/owner"] = own,
            ["core/net/sync"] = false,
            Transform = { translation = { x = 3 * k, y = 0, z = 0 } },
        })
    end
end)

local function body(world, name)
    for _, e in ipairs(world:query({ with = { "zz/body" }, optional = { "avatar/rig", "avatar/rig/bones", "avatar/solver",
        "avatar/fingers", "Transform" } })) do
        if e:get("zz/body").name == name then return e end
    end
end

-- A bone's world transform and its local one, found by the rig role's handle.
local function bone(world, e, role)
    for _, h in ipairs(world:query({ iter_many = e:get("avatar/rig/bones") or {}, with = { "avatar/rig/bone" } })) do
        local link = h:get("avatar/rig/bone")
        if link.role == role then
            local node = world:get_entity(link.entity)
            return node.GlobalTransform:compute_transform(), node:get("Transform"), link
        end
    end
end

-- A point in a body's own space, in the world, and back.
local function in_world(e, p)
    local t = e:get("Transform")
    return Vec3.add(t.translation, Quat.mul_vec3(t.rotation, p))
end
local function in_body(e, p)
    local t = e:get("Transform")
    return Quat.mul_vec3(Quat.inverse(t.rotation), Vec3.sub(p, t.translation))
end

-- A bone found by name under a body, which needs no rig: for the copies that ask for nothing.
local function named(world, e, name)
    for _, id in ipairs(world:descendants(e:id())) do
        local ent = world:get_entity(id)
        if ent:has("Name") and ent:get("Name").name == name then
            return ent.GlobalTransform:compute_transform()
        end
    end
end

-- Where a body's bone is in its own space, against where the clip has it on a copy asking for nothing.
local function off_clip(world, e, copy, role)
    local _, _, link = bone(world, e, role)
    local here = in_body(e, bone(world, e, role).translation)
    local there = in_body(copy, named(world, copy, link.name).translation)
    return Vec3.distance(here, there)
end

-- The largest angle, over a hand's finger segments, between the bone and its rest turned by `curls`.
local function curl_off(world, e, side, curls)
    local angles = e:get("avatar/fingers").curl_angles
    local worst, count = 0, 0
    for _, h in ipairs(world:query({ iter_many = e:get("avatar/rig/bones"), with = { "avatar/rig/bone", "avatar/rig/finger" } })) do
        local link, seg = h:get("avatar/rig/bone"), h:get("avatar/rig/finger")
        if seg.side == side then
            local each = angles[seg.finger]
            local want = Quat.mul_quat(link.rest, Quat.from_axis_angle(seg.curl_axis, each[math.min(seg.segment, #each)] * curls[ORDER[seg.finger]]))
            worst = math.max(worst, Quat.angle_between(world:get_entity(link.entity):get("Transform").rotation, want))
            count = count + 1
        end
    end
    return worst, count
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(function(world)
    for _, name in ipairs({ "mixamo", "ue", "box", "curls", "pose", "ranks" }) do
        local e = body(world, name)
        local rig = e and e:get("avatar/rig")
        if not (rig and rig.ready and e:get("avatar/rig/bones")) then return false end
    end
    return true
end, function() end)
-- the hands fade in over a quarter second; a pose loads once
step(after(1.5), function(world, commands)
    for _, style in ipairs({ "mixamo", "ue" }) do
        local e, copy = body(world, style), body(world, "clip_" .. style)
        local right = Vec3.distance(bone(world, e, "RightHand").translation, in_world(e, RIGHT))
        local left = off_clip(world, e, copy, "LeftHand")
        suite.assert_test("AH1_" .. style .. "_the_right_hand_is_at_its_point_and_the_left_plays_the_clip",
            right < 0.02 and left < 0.01, string.format("right %.4f from its point, left %.4f from the clip's", right, left))
    end

    local box = body(world, "box")
    local wrong = {}
    for _, side in ipairs({ "Left", "Right" }) do
        local want = side == "Left" and BOX_LEFT or BOX_RIGHT
        local h = in_body(box, bone(world, box, side .. "Hand").translation)
        local elbow = in_body(box, bone(world, box, side .. "LowerArm").translation)
        local miss = Vec3.distance(h, want)
        if miss >= 0.02 then wrong[#wrong + 1] = string.format("%s hand %.4f off", side, miss) end
        if math.abs(elbow.x) <= math.abs(h.x) then
            wrong[#wrong + 1] = string.format("%s elbow at %.3f, hand at %.3f", side, elbow.x, h.x)
        end
    end
    suite.assert_test("AH2_both_hands_at_their_points_with_the_elbows_out", #wrong == 0, table.concat(wrong, "; "))

    local curls, n = curl_off(world, body(world, "curls"), "right", CAN)
    suite.assert_test("AH4_curls_turn_each_segment_by_its_share", n >= 15 and curls < 0.01,
        string.format("%d segments, %.4f off", n, curls))

    local pose = body(world, "pose")
    local worst, found = 0, 0
    for k = 1, 3 do
        local _, now, link = bone(world, pose, "RightThumb" .. k)
        if link and POSED[link.name] then
            worst = math.max(worst, Quat.angle_between(now.rotation, POSED[link.name]))
            found = found + 1
        end
    end
    local index = curl_off(world, pose, "right", CAN)
    suite.assert_test("AH5_a_hand_pose_sets_the_thumb", found == 3 and worst < math.rad(1),
        string.format("%d thumb segments, %.3f deg off, the index %.4f off its curl", found, math.deg(worst), index))

    local ranks = body(world, "ranks")
    local right = Vec3.distance(bone(world, ranks, "RightHand").translation, in_world(ranks, RIGHT))
    local left = Vec3.distance(bone(world, ranks, "LeftHand").translation, in_world(ranks, { x = 0.2, y = 0.45, z = 0.3 }))
    local fingers = curl_off(world, ranks, "right", GRIP)
    suite.assert_test("AH6_the_highest_priority_places_a_separate_one_closes_a_tie_goes_by_name",
        right < 0.02 and left < 0.02 and fingers < 0.01,
        string.format("right %.4f, left %.4f from their winners, fingers %.4f off", right, left, fingers))

    local bare = body(world, "bare")
    suite.assert_test("AH7_a_body_with_no_request_has_no_rig", not bare:has("avatar/rig") and not bare:has("avatar/solver"), "")

    commands:entity(body(world, "mixamo"):id()):entry("avatar/hands"):and_modify(function(hands)
        hands.item = nil
    end)
end)
local mid
step(after(0.12), function(world)
    local e = body(world, "mixamo")
    mid = {
        target = Vec3.distance(bone(world, e, "RightHand").translation, in_world(e, RIGHT)),
        clip = off_clip(world, e, body(world, "clip_mixamo"), "RightHand"),
    }
end)
step(after(0.6), function(world)
    local e = body(world, "mixamo")
    local clip = off_clip(world, e, body(world, "clip_mixamo"), "RightHand")
    suite.assert_test("AH3_the_request_removed_the_hand_fades_back_to_the_clip",
        mid.target > 0.005 and mid.clip > 0.005 and clip < 0.01,
        string.format("midway %.4f from its point and %.4f from the clip's; after, %.4f from the clip's",
            mid.target, mid.clip, clip))
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        os.remove("assets/" .. POSE)
        suite.finish("AvatarHandsSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("AH0_stuck_at_step_" .. at, false, "")
        done = true
        os.remove("assets/" .. POSE)
        suite.finish("AvatarHandsSuite")
    end
end):in_set("zz/avatar_hands_drive")
