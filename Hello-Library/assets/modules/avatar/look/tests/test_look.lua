-- --host
-- `avatar/look` on a client, headless, on the library's test models playing their idle (which holds
-- the rest pose), each head measured against a copy that does not look: its world turn in the
-- body's own space. Owned bodies look through their own `camera`; a body this client does not own
-- shows the look that arrives (`avatar/look/aim`). No body names a joint unless the case says so,
-- and no body has a first-person eye.
--
--   K1  the owner sends its look rounded to a hundredth, a still look sends nothing more, and its
--       joints are written once; a look that moves again within `1 / send_rate` of a send waits
--   K2  a look 40 degrees round turns the head 40 on the Mixamo and the Unreal skeletons, found with no
--       names given, the necks taking their shares; the Unreal body faces elsewhere, and its turn
--       is from its own front; the Mixamo body has a third-person camera
--   K3  a look 90 degrees round turns the head only to the 55 degree limit
--   K4  a look 30 degrees down tips the head 30, and one 70 down only to the 40 degree limit
--   K5  another client's copy eases round, at its own `ease`, to a sent look 40 degrees the other way, and follows a
--       sent pitch though its own camera says otherwise
--   K6  a model with two skeletons (a face exported apart from its body, as a MetaHuman's): both
--       heads turn, the face's though no clip writes its joints
--   K7  a skeleton with no bone named as a neck: the head (`head.001`), the shallowest skin joint
--       named as one, turns by the whole look, and neither the mesh named like a head
--       (`SM_Box_Head`) nor a deeper joint (`FACIAL_C_Forehead`) is taken for it
--   K8  names given are used exactly: a chain naming only the Mixamo head over `Spine1` turns the
--       head by the whole look through the joints between, which stay on the clip; a chain naming a
--       joint the model lacks (`Neck` on Unreal's) finds nothing, nor one whose `from` it lacks
--   K9  a hot reload of the client half: the head is turned once, as before
--   K10 the model replaced by the other skeleton: its joints found and turned
--   K12 the face's chain changed while it is turned: each head, named alone, turns by the whole look
--       once
--   K11 taken off, the head is the clip's again, and the face's, which no clip writes, is put back
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local json = require("modules/core/dkjson.lua")
local Net = require("modules/core/net/shared/net.lua")
local Quat = require("bevy::math::Quat")

local suite = helpers.create_suite("AvatarLookSuite")

local FIXTURES = "modules/avatar/tests/fixtures/"
local CLIENT = "modules/avatar/look/client/init.lua"
local FACE = FIXTURES .. "zz_look_face.gltf"
local NONECK = FIXTURES .. "zz_look_noneck.gltf"

-- The Unreal model with a second skeleton under a node of its own, from `root` to `head`, as a
-- MetaHuman's face comes: its own skin, the same names, a mesh moved by it. Nothing animates it, so
-- it stays at rest, as the idle holds the body.
do
    local doc = json.decode(read_file_bytes("assets/" .. FIXTURES .. "humanoid_ue.gltf"))
    local at = {}
    for i, node in ipairs(doc.nodes) do at[node.name or ""] = i - 1 end
    local names = { "root", "pelvis", "spine_01", "spine_02", "spine_03", "spine_04", "spine_05", "neck_01", "neck_02", "head" }
    local copies = {}
    for k, name in ipairs(names) do
        local src = doc.nodes[at[name] + 1]
        copies[k] = #doc.nodes
        doc.nodes[#doc.nodes + 1] = { name = name, translation = src.translation, rotation = src.rotation, scale = src.scale }
    end
    for k = 1, #copies - 1 do doc.nodes[copies[k] + 1].children = { copies[k + 1] } end
    local skin = doc.skins[1]
    local joints = {}
    for k, j in ipairs(skin.joints) do
        joints[k] = j
        for n, name in ipairs(names) do
            if j == at[name] then joints[k] = copies[n] end
        end
    end
    doc.skins[2] = { joints = joints, inverseBindMatrices = skin.inverseBindMatrices }
    local mesh
    for _, node in ipairs(doc.nodes) do
        if node.skin ~= nil then mesh = node.mesh end
    end
    local face_mesh = #doc.nodes
    doc.nodes[face_mesh + 1] = { name = "SM_Face", mesh = mesh, skin = 1 }
    local face = #doc.nodes
    doc.nodes[face + 1] = { name = "face", children = { copies[1], face_mesh } }
    local armature = doc.nodes[at["Armature"] + 1]
    armature.children[#armature.children + 1] = face
    write_file_bytes("assets/" .. FACE, json.encode(doc))
end

-- The Unreal model with its necks named as no rule knows them, its head with Blender's index, and a
-- finger's tip, deeper than the head, named like a face's joint that ends as a head does.
do
    local doc = json.decode(read_file_bytes("assets/" .. FIXTURES .. "humanoid_ue.gltf"))
    for _, node in ipairs(doc.nodes) do
        if node.name == "neck_01" then node.name = "cervical_01" end
        if node.name == "neck_02" then node.name = "cervical_02" end
        if node.name == "head" then node.name = "head.001" end
        if node.name == "index_03_r" then node.name = "FACIAL_C_Forehead" end
    end
    write_file_bytes("assets/" .. NONECK, json.encode(doc))
end

local function model(path)
    return { model = path, scene = "#Scene0", clips = { idle = "#Animation0" } }
end
local MIXAMO = FIXTURES .. "humanoid_mixamo.gltf"
local UE = FIXTURES .. "humanoid_ue.gltf"

local AHEAD = math.pi -- a camera looking down +Z, the way an unturned body faces
local UE_FACING = 0.5 -- the Unreal body is turned this far about +Y

local own, other
app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    own = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzlook" },
        ["core/net/sync"] = false,
    }):id()
    other = commands:spawn({ ["core/net/sync"] = false }):id()
    local bodies = {
        { name = "mixamo", path = MIXAMO, cam = AHEAD + 0.7, look = { send_rate = 2 }, extra = { ["camera/third_person"] = {} } },
        { name = "ue", path = UE, cam = UE_FACING + AHEAD + 0.7, turn = UE_FACING },
        { name = "face", path = FACE, cam = AHEAD + 0.7 },
        { name = "noneck", path = NONECK, cam = AHEAD + 0.7 },
        { name = "gap", path = MIXAMO, cam = AHEAD + 0.7,
            look = { from = "mixamorig:Spine1", chain = { { joint = "mixamorig:Head", share = 1 } } } },
        { name = "named", path = UE, cam = AHEAD + 0.7, look = { from = "spine_05", chain = {
            { joint = "Neck", share = 0.5 }, { joint = "head", share = 0.5 } } } },
        { name = "nofrom", path = MIXAMO, cam = AHEAD + 0.7,
            look = { from = "mixamorig:Spine9", chain = { { joint = "mixamorig:Head", share = 1 } } } },
        { name = "far", path = MIXAMO, cam = AHEAD + math.pi / 2 },
        { name = "down", path = MIXAMO, cam = AHEAD, pitch = -math.pi / 6 },
        { name = "deep", path = MIXAMO, cam = AHEAD, pitch = -math.rad(70) },
        { name = "remote", path = MIXAMO, remote = true, look = { ease = 2 } },
        { name = "clip_mixamo", path = MIXAMO, bare = true },
        { name = "clip_ue", path = UE, bare = true },
        { name = "clip_face", path = FACE, bare = true },
        { name = "clip_noneck", path = NONECK, bare = true },
    }
    for k, b in ipairs(bodies) do
        local spawned = {
            ["zz/body"] = { name = b.name },
            animation = model(b.path),
            ["core/net/sync"] = false,
            Transform = {
                translation = { x = 3 * k, y = 0, z = 0 },
                rotation = Quat.from_rotation_y(b.turn or 0),
            },
        }
        if not b.bare then
            spawned["avatar/look"] = b.look or {}
            if b.remote then
                spawned["core/net/owner"] = other
                spawned.camera = { yaw = 0, pitch = 0.3 }
                spawned["avatar/look/aim"] = { yaw = AHEAD, pitch = 0 }
            else
                spawned["core/net/owner"] = own
                spawned.camera = { yaw = b.cam, pitch = b.pitch or 0 }
            end
        end
        for key, value in pairs(b.extra or {}) do spawned[key] = value end
        commands:spawn(spawned)
    end
end)

local function body(world, name)
    for _, e in ipairs(world:query({
        with = { "zz/body" },
        optional = { "avatar/look", "avatar/look/aim", "avatar/look/joints", "camera", "Transform" },
    })) do
        if e:get("zz/body").name == name then return e end
    end
end

-- The world rotations of a body's nodes named `name`, in the body's own space.
local function turns(world, e, name)
    local undo = Quat.inverse(e:get("Transform").rotation)
    local out = {}
    for _, id in ipairs(world:descendants(e:id())) do
        local node = world:get_entity(id)
        if node:has("Name") and node:get("Name").name == name then
            out[#out + 1] = Quat.mul_quat(undo, node.GlobalTransform:compute_transform().rotation)
        end
    end
    return out
end

-- The largest angle, over a body's nodes named `name`, between each one's turn from the copy's same
-- node and `want`, in degrees, and how many there were.
local function off(world, e, copy, name, want)
    local rest = turns(world, copy, name)
    local worst, n = 0, 0
    for i, q in ipairs(turns(world, e, name)) do
        local from_rest = Quat.mul_quat(q, Quat.inverse(rest[i] or rest[1]))
        worst = math.max(worst, math.deg(Quat.angle_between(from_rest, want)))
        n = n + 1
    end
    return worst, n
end

local function yaw(a) return Quat.from_rotation_y(a) end
local NONE = { x = 0, y = 0, z = 0, w = 1 }

-- `avatar/look/aim` and `avatar/look/joints` written on the owner's Mixamo body, counted as they land.
local sends, writes = 0, 0
app:add_systems(Update, {
    Query[{ changed = { "avatar/look/aim" }, with = { "zz/body", "camera" } }],
    Query[{ changed = { "avatar/look/joints" }, with = { "zz/body" } }],
}, function(aims, chains)
    for _, e in ipairs(aims:iter()) do
        if e:get("zz/body").name == "mixamo" then sends = sends + 1 end
    end
    for _, e in ipairs(chains:iter()) do
        if e:get("zz/body").name == "mixamo" then writes = writes + 1 end
    end
end):in_set("zz/look_sends")

-- Taken off in `First`, before the client's own systems, as a removal synced from the server lands.
local take_off = {}
app:add_systems(First, { World, Commands }, function(world, commands)
    for _, name in ipairs(take_off) do commands:entity(body(world, name):id()):remove("avatar/look") end
    take_off = {}
end):in_set("zz/look_take_off")

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

-- every looking body has its joints, but the one whose names its model lacks
step(function(world)
    for _, name in ipairs({ "mixamo", "ue", "face", "noneck", "gap", "far", "down", "deep", "remote" }) do
        local e = body(world, name)
        if not (e and e:has("avatar/look/joints")) then return false end
    end
    return true
end, function() end)
step(after(1), function(world, commands)
    local mixamo, ue = body(world, "mixamo"), body(world, "ue")
    local copy_m, copy_u = body(world, "clip_mixamo"), body(world, "clip_ue")
    local aim = mixamo:get("avatar/look/aim")
    suite.assert_test("K1_the_owner_sends_its_look_rounded_and_a_still_look_sends_nothing_more",
        aim.yaw == -2.44 and aim.pitch == 0 and sends == 1 and writes == 1,
        string.format("aim %s, %s, sent %d times, its joints written %d times", tostring(aim.yaw), tostring(aim.pitch),
            sends, writes))

    local head_m = off(world, mixamo, copy_m, "mixamorig:Head", yaw(0.7))
    local neck_m = off(world, mixamo, copy_m, "mixamorig:Neck", yaw(0.35))
    local head_u = off(world, ue, copy_u, "head", yaw(0.7))
    local neck_u = off(world, ue, copy_u, "neck_01", yaw(0.7 * 0.3))
    local neck2_u = off(world, ue, copy_u, "neck_02", yaw(0.7 * 0.5))
    suite.assert_test("K2_a_look_40_degrees_round_turns_the_head_40_on_both_skeletons",
        head_m < 1 and neck_m < 1 and head_u < 1 and neck_u < 1 and neck2_u < 1,
        string.format("Mixamo head %.2f and neck %.2f deg off, Unreal head %.2f, neck_01 %.2f, neck_02 %.2f",
            head_m, neck_m, head_u, neck_u, neck2_u))

    local far = off(world, body(world, "far"), copy_m, "mixamorig:Head", yaw(math.rad(55)))
    suite.assert_test("K3_a_look_90_degrees_round_turns_the_head_only_to_the_limit", far < 1,
        string.format("%.2f deg from 55", far))

    local down = off(world, body(world, "down"), copy_m, "mixamorig:Head", Quat.from_rotation_x(math.pi / 6))
    local deep = off(world, body(world, "deep"), copy_m, "mixamorig:Head", Quat.from_rotation_x(math.rad(40)))
    suite.assert_test("K4_a_look_30_degrees_down_tips_the_head_30_and_70_only_to_the_limit", down < 1 and deep < 1,
        string.format("30 down %.2f deg off, 70 down %.2f deg from 40", down, deep))

    local face, n = off(world, body(world, "face"), body(world, "clip_face"), "head", yaw(0.7))
    suite.assert_test("K6_a_model_with_two_skeletons_turns_both_heads", n == 2 and face < 1,
        string.format("%d heads, the worst %.2f deg off", n, face))

    local noneck = body(world, "noneck")
    local copy_n = body(world, "clip_noneck")
    local head_n, found = off(world, noneck, copy_n, "head.001", yaw(0.7))
    local mesh_n = off(world, noneck, copy_n, "SM_Box_Head", NONE)
    local chains = noneck:get("avatar/look/joints")
    suite.assert_test("K7_with_no_neck_named_the_skin_head_turns_by_the_whole_look_and_no_mesh",
        found == 1 and head_n < 1 and mesh_n < 0.5 and #chains == 1,
        string.format("head %.2f deg off, the mesh turned %.2f deg, %d chains", head_n, mesh_n, #chains))

    local gap = body(world, "gap")
    local head_g = off(world, gap, copy_m, "mixamorig:Head", yaw(0.7))
    local neck_g = math.max((off(world, gap, copy_m, "mixamorig:Neck", NONE)), (off(world, gap, copy_m, "mixamorig:Spine2", NONE)))
    local named, nofrom = body(world, "named"), body(world, "nofrom")
    suite.assert_test("K8_names_given_are_used_exactly",
        head_g < 1 and neck_g < 0.5 and not named:has("avatar/look/joints") and not nofrom:has("avatar/look/joints"),
        string.format("the head %.2f deg off, the joints between turned %.2f deg, a missing joint's chain found %s",
            head_g, neck_g, tostring(named:has("avatar/look/joints"))))

    commands:entity(body(world, "remote"):id()):insert({ ["avatar/look/aim"] = { yaw = AHEAD - 0.7, pitch = -0.4 } })
end)
local midway
step(after(0.1), function(world)
    midway = off(world, body(world, "remote"), body(world, "clip_mixamo"), "mixamorig:Head", NONE)
end)
-- easing at 2 a second, within a tenth of a degree after 3 s
step(after(3), function(world, commands)
    local remote, copy = body(world, "remote"), body(world, "clip_mixamo")
    -- each of the two links turns by half, about the body's axes: the neck's, then the head's over it
    local half = Quat.mul_quat(yaw(-0.35), Quat.from_rotation_x(0.2))
    local want = Quat.mul_quat(half, half)
    local there = off(world, remote, copy, "mixamorig:Head", want)
    local from_full = math.deg(Quat.angle_between(want, NONE))
    suite.assert_test("K5_another_clients_copy_eases_round_to_the_sent_look",
        midway > 2 and midway < from_full - 2 and there < 1.5,
        string.format("midway %.2f deg from straight (of %.2f), after %.2f deg off", midway, from_full, there))
    commands:entity(body(world, "mixamo"):id()):entry("camera"):and_modify(function(c) c.yaw = AHEAD + 0.75 end)
end)
-- a move half a second after the last send goes at once; the next, within `1 / send_rate`, waits
step(function(world) return body(world, "mixamo"):get("avatar/look/aim").yaw == -2.39 end, function(world, commands)
    commands:entity(body(world, "mixamo"):id()):entry("camera"):and_modify(function(c) c.yaw = AHEAD + 0.8 end)
end)
local held
step(after(0.2), function(world) held = body(world, "mixamo"):get("avatar/look/aim").yaw end)
step(after(0.5), function(world)
    local aim = body(world, "mixamo"):get("avatar/look/aim").yaw
    suite.assert_test("K1_a_look_that_moves_again_within_the_send_rate_waits", held == -2.39 and aim == -2.34,
        string.format("%s after 0.2 s, %s after 0.7 s", tostring(held), tostring(aim)))
    write_file_bytes("assets/" .. CLIENT, read_file_bytes("assets/" .. CLIENT))
end)
-- the reload lands in a frame or two; the copies compared after it settles
step(after(1.5), function(world, commands)
    local ue = body(world, "ue")
    local head = off(world, ue, body(world, "clip_ue"), "head", yaw(0.7))
    suite.assert_test("K9_after_a_hot_reload_the_head_is_turned_once", ue:has("avatar/look/joints") and head < 1,
        string.format("joints %s, %.2f deg off", tostring(ue:has("avatar/look/joints")), head))
    commands:entity(ue:id()):insert({ animation = model(MIXAMO) })
    commands:entity(body(world, "face"):id()):insert({ ["avatar/look"] = { chain = { { joint = "head", share = 1 } } } })
end)
step(function(world)
    local ue = body(world, "ue")
    local chains = ue:has("avatar/look/joints") and ue:get("avatar/look/joints") or {}
    local last = chains[1] and chains[1][#chains[1]]
    local node = last and last.entity and world:get_entity(last.entity)
    return node ~= nil and node:has("Name") and node:get("Name").name == "mixamorig:Head"
end, function() end)
step(after(0.5), function(world, commands)
    local head = off(world, body(world, "ue"), body(world, "clip_mixamo"), "mixamorig:Head", yaw(0.7))
    suite.assert_test("K10_the_model_replaced_its_joints_found_and_turned", head < 1, string.format("%.2f deg off", head))
    local face, n = off(world, body(world, "face"), body(world, "clip_face"), "head", yaw(0.7))
    local chains = body(world, "face"):get("avatar/look/joints")
    suite.assert_test("K12_the_faces_chain_changed_while_turned_each_head_turns_once",
        n == 2 and face < 1 and #chains == 2 and #chains[1] == 1,
        string.format("%d heads, the worst %.2f deg off, %d chains", n, face, #chains))
    take_off = { "mixamo", "face" }
end)
step(after(0.5), function(world)
    local mixamo = body(world, "mixamo")
    local head = off(world, mixamo, body(world, "clip_mixamo"), "mixamorig:Head", NONE)
    local face, n = off(world, body(world, "face"), body(world, "clip_face"), "head", NONE)
    suite.assert_test("K11_taken_off_the_head_is_the_clips_again_and_the_face_put_back",
        head < 0.5 and n == 2 and face < 0.5 and not mixamo:has("avatar/look/joints"),
        string.format("%.3f deg from the clip; %d face heads, the worst %.3f deg from rest", head, n, face))
end)

local done = false
local function finish()
    done = true
    os.remove("assets/" .. FACE)
    os.remove("assets/" .. NONECK)
    suite.finish("AvatarLookSuite")
end
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        finish()
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("K0_stuck_at_step_" .. at, false, "")
        finish()
    end
end):in_set("zz/look_drive")
