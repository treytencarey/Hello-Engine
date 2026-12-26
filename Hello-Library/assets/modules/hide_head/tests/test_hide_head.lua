-- --host
-- `hide_head` on its owner's client, headless, on the library's test models playing their idle
-- (whose clip keys no scale), each head's world scale read after propagation against a copy that
-- hides nothing. No body names a joint unless the case says so.
--
--   H1 the heads are found with no names given: Mixamo's, Unreal's (not the mesh `SM_Box_Head`),
--      both of a model with a face skeleton of its own, and on a skeleton with no neck named so the
--      shallowest skin joint named as a head (not the mesh, not a deeper `FACIAL_C_Forehead`)
--   H2 frame after frame, each head's world scale is under 1 % of the copy's, with what it carries
--      (Mixamo's `HeadTop_End`), and the neck is whole; the heads were written once
--   H3 a name given is used exactly: `head` on a Mixamo body finds nothing, and its head is whole
--   H4 a hot reload of the client half: the heads stay found and shrunk
--   H5 the model replaced by the other skeleton: its head found and shrunk
--   H6 `joint` named on the two-headed model: the face's head, held no more, is whole again, the
--      body's stays shrunk; then taken off, the body's is whole again
--   H7 taken off a Mixamo body, its head is whole again
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local json = require("modules/core/dkjson.lua")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("HideHeadSuite")

local FIXTURES = "modules/avatar/tests/fixtures/"
local CLIENT = "modules/hide_head/client/init.lua"
local TWIN = FIXTURES .. "zz_hide_twin.gltf"
local NONECK = FIXTURES .. "zz_hide_noneck.gltf"
local MIXAMO = FIXTURES .. "humanoid_mixamo.gltf"
local UE = FIXTURES .. "humanoid_ue.gltf"

-- The Unreal model with a second skeleton under a node of its own, from `root` to its head, as a
-- MetaHuman's face comes: its own skin, a mesh moved by it, its head named `face_head`.
do
    local doc = json.decode(read_file_bytes("assets/" .. UE))
    local at = {}
    for i, node in ipairs(doc.nodes) do at[node.name or ""] = i - 1 end
    local names = { "root", "pelvis", "spine_01", "spine_02", "spine_03", "spine_04", "spine_05", "neck_01", "neck_02", "head" }
    local copies = {}
    for k, name in ipairs(names) do
        local src = doc.nodes[at[name] + 1]
        copies[k] = #doc.nodes
        doc.nodes[#doc.nodes + 1] = {
            name = name == "head" and "face_head" or name,
            translation = src.translation, rotation = src.rotation, scale = src.scale,
        }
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
    write_file_bytes("assets/" .. TWIN, json.encode(doc))
end

-- The Unreal model with its necks named as no rule knows them, its head with Blender's index, and a
-- finger's tip, deeper than the head, named like a face's joint that ends as a head does.
do
    local doc = json.decode(read_file_bytes("assets/" .. UE))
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

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    local own = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzhide" },
        ["core/net/sync"] = false,
    }):id()
    local bodies = {
        { name = "mixamo", path = MIXAMO },
        { name = "ue", path = UE },
        { name = "twin", path = TWIN },
        { name = "noneck", path = NONECK },
        { name = "named", path = MIXAMO, hide = { joint = "head" } },
        { name = "swap", path = UE },
        { name = "clip_mixamo", path = MIXAMO, bare = true },
        { name = "clip_ue", path = UE, bare = true },
        { name = "clip_twin", path = TWIN, bare = true },
        { name = "clip_noneck", path = NONECK, bare = true },
    }
    for k, b in ipairs(bodies) do
        commands:spawn({
            ["zz/body"] = { name = b.name },
            animation = model(b.path),
            hide_head = not b.bare and (b.hide or {}) or nil,
            ["core/net/owner"] = own,
            ["core/net/sync"] = false,
            Transform = { translation = { x = 3 * k, y = 0, z = 0 } },
        })
    end
end)

local function body(world, name)
    for _, e in ipairs(world:query({ with = { "zz/body" }, optional = { "hide_head", "hide_head/joints" } })) do
        if e:get("zz/body").name == name then return e end
    end
end

-- The world scales of a body's nodes named `name`.
local function sizes(world, e, name)
    local out = {}
    for _, id in ipairs(world:descendants(e:id())) do
        local node = world:get_entity(id)
        if node:has("Name") and node:get("Name").name == name then
            out[#out + 1] = node.GlobalTransform:compute_transform().scale.y
        end
    end
    return out
end

-- The largest and smallest, over a body's nodes named `name`, of each one's world scale over the
-- copy's same node, and how many there were.
local function ratio(world, e, copy, name)
    local rest = sizes(world, copy, name)
    local most, least, n = 0, math.huge, 0
    for i, s in ipairs(sizes(world, e, name)) do
        local r = s / (rest[i] or rest[1])
        most, least, n = math.max(most, r), math.min(least, r), n + 1
    end
    return most, least, n
end

-- `hide_head/joints` written on the Mixamo body, counted as it lands.
local writes = 0
app:add_systems(Update, {
    Query[{ changed = { "hide_head/joints" }, with = { "zz/body" } }],
}, function(changed)
    for _, e in ipairs(changed:iter()) do
        if e:get("zz/body").name == "mixamo" then writes = writes + 1 end
    end
end):in_set("zz/hide_head_writes")

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(function(world)
    for _, name in ipairs({ "mixamo", "ue", "twin", "noneck", "swap" }) do
        local e = body(world, name)
        if not (e and e:has("hide_head/joints")) then return false end
    end
    return true
end, function() end)
step(after(1), function(world)
    local count = {}
    for _, name in ipairs({ "mixamo", "ue", "twin", "noneck" }) do count[name] = #body(world, name):get("hide_head/joints") end
    local _, mesh_u = ratio(world, body(world, "ue"), body(world, "clip_ue"), "SM_Box_Head")
    local _, mesh_n = ratio(world, body(world, "noneck"), body(world, "clip_noneck"), "SM_Box_Head")
    local _, tip_n = ratio(world, body(world, "noneck"), body(world, "clip_noneck"), "FACIAL_C_Forehead")
    suite.assert_test("H1_the_heads_are_found_with_no_names_given",
        count.mixamo == 1 and count.ue == 1 and count.twin == 2 and count.noneck == 1
            and mesh_u > 0.99 and mesh_n > 0.99 and tip_n > 0.99,
        string.format("heads: Mixamo %d, Unreal %d, two-headed %d, no neck %d; the meshes %.3f and %.3f, the tip %.3f of their size",
            count.mixamo, count.ue, count.twin, count.noneck, mesh_u, mesh_n, tip_n))
end)
local worst, neck, frames = 0, math.huge, 0
step(function(world)
    for _, c in ipairs({
        { "mixamo", "clip_mixamo", "mixamorig:Head" }, { "mixamo", "clip_mixamo", "mixamorig:HeadTop_End" },
        { "ue", "clip_ue", "head" }, { "twin", "clip_twin", "head" }, { "twin", "clip_twin", "face_head" },
        { "noneck", "clip_noneck", "head.001" },
    }) do
        local most, _, n = ratio(world, body(world, c[1]), body(world, c[2]), c[3])
        worst = math.max(worst, n == 1 and most or math.huge)
    end
    local _, least = ratio(world, body(world, "mixamo"), body(world, "clip_mixamo"), "mixamorig:Neck")
    neck = math.min(neck, least)
    frames = frames + 1
    return frames >= 10
end, function(world, commands)
    suite.assert_test("H2_frame_after_frame_each_head_is_under_1_percent_and_the_neck_whole",
        worst < 0.01 and neck > 0.99 and writes == 1,
        string.format("over %d frames the largest head %.4f, the neck at least %.3f; written %d times", frames, worst, neck, writes))
    local named = body(world, "named")
    local most = ratio(world, named, body(world, "clip_mixamo"), "mixamorig:Head")
    suite.assert_test("H3_a_name_given_is_used_exactly", not named:has("hide_head/joints") and most > 0.99,
        string.format("found %s, the head %.3f of its size", tostring(named:has("hide_head/joints")), most))
    write_file_bytes("assets/" .. CLIENT, read_file_bytes("assets/" .. CLIENT))
end)
step(after(1.5), function(world, commands)
    local mixamo = body(world, "mixamo")
    local most = ratio(world, mixamo, body(world, "clip_mixamo"), "mixamorig:Head")
    suite.assert_test("H4_after_a_hot_reload_the_heads_stay_found_and_shrunk",
        mixamo:has("hide_head/joints") and #mixamo:get("hide_head/joints") == 1 and most < 0.01,
        string.format("%s heads, the head %.4f of its size", mixamo:has("hide_head/joints") and #mixamo:get("hide_head/joints") or "no", most))
    commands:entity(body(world, "swap"):id()):insert({ animation = model(MIXAMO) })
    commands:entity(body(world, "twin"):id()):insert({ hide_head = { joint = "head" } })
end)
step(function(world)
    local list = body(world, "swap"):get("hide_head/joints") or {}
    local node = list[1] and list[1].entity and world:get_entity(list[1].entity)
    return node ~= nil and node:has("Name") and node:get("Name").name == "mixamorig:Head"
end, function() end)
step(after(0.5), function(world, commands)
    local most = ratio(world, body(world, "swap"), body(world, "clip_mixamo"), "mixamorig:Head")
    suite.assert_test("H5_the_model_replaced_its_head_found_and_shrunk", most < 0.01, string.format("the head %.4f of its size", most))
    local twin, copy = body(world, "twin"), body(world, "clip_twin")
    local head, face = ratio(world, twin, copy, "head"), ratio(world, twin, copy, "face_head")
    local _, face_least = ratio(world, twin, copy, "face_head")
    suite.assert_test("H6_joint_named_the_head_held_no_more_is_whole_and_the_named_one_shrunk",
        head < 0.01 and face > 0.99 and face_least > 0.99 and #twin:get("hide_head/joints") == 1,
        string.format("the body's head %.4f, the face's %.3f of their size", head, face))
    commands:entity(twin:id()):remove("hide_head")
    commands:entity(body(world, "mixamo"):id()):remove("hide_head")
end)
step(after(0.5), function(world)
    local twin = body(world, "twin")
    local _, head = ratio(world, twin, body(world, "clip_twin"), "head")
    suite.assert_test("H6_then_taken_off_the_bodys_head_is_whole_again", head > 0.99 and not twin:has("hide_head/joints"),
        string.format("the body's head %.3f of its size", head))
    local mixamo = body(world, "mixamo")
    local _, least = ratio(world, mixamo, body(world, "clip_mixamo"), "mixamorig:Head")
    suite.assert_test("H7_taken_off_the_head_is_whole_again", least > 0.99 and not mixamo:has("hide_head/joints"),
        string.format("the head %.3f of its size", least))
end)

local done = false
local function finish()
    done = true
    os.remove("assets/" .. TWIN)
    os.remove("assets/" .. NONECK)
    suite.finish("HideHeadSuite")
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
        suite.assert_test("H0_stuck_at_step_" .. at, false, "")
        finish()
    end
end):in_set("zz/hide_head_drive")
