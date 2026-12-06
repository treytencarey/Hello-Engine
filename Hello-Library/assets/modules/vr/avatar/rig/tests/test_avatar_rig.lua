-- The rig (`vr/avatar/rig`), found on the model `animation` draws, for each of the two skeletons Hello
-- worlds ship: Mixamo's and Unreal's mannequin (a MetaHuman's), as `vr/avatar/tests/fixtures` copies them.
--
--   AR1 a tracked pose brings the rig; it is ready on both skeletons
--   AR2 the bones are found by role, through each rig's names and shape
--   AR3 Unreal's fingers start after the metacarpal, and its twist bones are not limb links
--   AR4 a bone aimed at one below it through others (Unreal's hand at its middle finger, through the
--       metacarpal) has the length of the whole way, in metres
--   AR5 every handle but the top names the nearest handle above it, earlier in the list and an
--       ancestor of its bone
--   AR6 nothing in the rig is an entity
--   AR7 the model's meshes keep culling (`animation` grows their boxes), with the rig and after it
--   AR8 a curl closes every finger toward the palm, the side a rest pose's palms face (down), and the
--       thumb across it toward the pinky, both read from copies nothing tracks
--   AR9 a model whose file arrives after discovery gave up (a joining client fetching it) still gets
--       its rig once its scene spawns, and a new one when the file is switched for another skeleton
--   AR10 each bone a part poses has one handle, linked to the bone and to the body, with its part's data;
--       each hand carries its palm
--   AR11 nothing is added to the model's entities but the engine's list of handles
--   AR12 a body's handles are in the walk's order, a parent before its children
--   AR13 the rig taken off takes its handles, and the bones' lists with them
--   AR14 a model switched for another skeleton has only the new skeleton's handles
--   AR15 the rig mod's reload, which reaps the handles it spawned, finds the rig again: one set of handles
--   AR16 a body despawned takes its handles
--   AR17 a rig looked for again on the same model keeps one set of handles
--   AR18 a model whose bones carry a prefix the defaults do not know has no rig, and is found once its
--        body has `vr/avatar/rig/names` with the prefix
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
-- a full curl, as `vr/avatar/fingers` turns each segment by default, base to tip
local CURL = {
    thumb = { math.rad(35), math.rad(45), math.rad(45) },
    index = { math.rad(80), math.rad(90), math.rad(70) },
    middle = { math.rad(80), math.rad(90), math.rad(70) },
    ring = { math.rad(80), math.rad(90), math.rad(70) },
    pinky = { math.rad(80), math.rad(90), math.rad(70) },
}
local Net = require("modules/core/net/shared/net.lua")
local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")

local suite = helpers.create_suite("AvatarRigSuite")

local IDENTITY = { x = 0, y = 0, z = 0, w = 1 }

-- AR9's model: absent at the start, copied in from the Mixamo fixture once its rig has given up
local LATE = "modules/vr/avatar/tests/fixtures/zz_late_humanoid"
os.remove("assets/" .. LATE .. ".gltf")

-- AR18's model: the Mixamo one with its bones renamed `zzbone.LeftHand`
local ODD = "modules/vr/avatar/tests/fixtures/zz_odd_humanoid"
write_file_bytes("assets/" .. ODD .. ".gltf",
    (string.gsub(read_file_bytes("assets/modules/vr/avatar/tests/fixtures/humanoid_mixamo.gltf"), "mixamorig:", "zzbone.")))

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzavr" },
        ["core/net/sync"] = false,
    })
    local other = commands:spawn({ ["zz/other_connection"] = {}, ["core/net/sync"] = false }):id()
    for k, style in ipairs({ "mixamo", "ue" }) do
        commands:spawn({
            ["zz/rig"] = { style = style },
            ["vr/avatar"] = {},
            ["vr/avatar/pose"] = {
                h = { p = { x = 0, y = 1.6, z = 0 }, r = IDENTITY },
                cl = { p = { x = -0.2, y = 1, z = -0.3 }, r = IDENTITY },
                cr = { p = { x = 0.2, y = 1, z = -0.3 }, r = IDENTITY },
                by = 0,
                fl = { 0, 0, 0, 0, 0 },
                fr = { 0, 0, 0, 0, 0 },
                conf = { h = 2, l = 2, r = 2 },
            },
            animation = {
                model = "modules/vr/avatar/tests/fixtures/humanoid_" .. style,
                scene = ".gltf#Scene0",
                clips = {},
            },
            ["core/net/owner"] = other,
            ["core/net/sync"] = false,
            Transform = { translation = { x = 3 * k, y = 0, z = 0 } },
        })
        -- the same model untracked: its bones stay at rest
        commands:spawn({
            ["zz/rest"] = { style = style },
            animation = {
                model = "modules/vr/avatar/tests/fixtures/humanoid_" .. style,
                scene = ".gltf#Scene0",
                clips = {},
            },
            ["core/net/sync"] = false,
            Transform = { translation = { x = 3 * k, y = 0, z = 10 } },
        })
    end
    commands:spawn({
        ["zz/late"] = {},
        ["vr/avatar"] = {},
        ["vr/avatar/pose"] = {
            h = { p = { x = 0, y = 1.6, z = 0 }, r = IDENTITY },
            cl = { p = { x = -0.2, y = 1, z = -0.3 }, r = IDENTITY },
            cr = { p = { x = 0.2, y = 1, z = -0.3 }, r = IDENTITY },
            by = 0,
            fl = { 0, 0, 0, 0, 0 },
            fr = { 0, 0, 0, 0, 0 },
            conf = { h = 2, l = 2, r = 2 },
        },
        animation = { model = LATE, scene = ".gltf#Scene0", clips = {} },
        ["core/net/owner"] = other,
        ["core/net/sync"] = false,
        Transform = { translation = { x = 9, y = 0, z = 0 } },
    })
    for k, named in ipairs({ false, true }) do
        commands:spawn({
            ["zz/odd"] = { named = named },
            ["vr/avatar"] = {},
            ["vr/avatar/rig/names"] = named and { strip_prefixes = { "zzbone." } } or nil,
            ["vr/avatar/pose"] = {
                h = { p = { x = 0, y = 1.6, z = 0 }, r = IDENTITY },
                cl = { p = { x = -0.2, y = 1, z = -0.3 }, r = IDENTITY },
                cr = { p = { x = 0.2, y = 1, z = -0.3 }, r = IDENTITY },
                by = 0,
                fl = { 0, 0, 0, 0, 0 },
                fr = { 0, 0, 0, 0, 0 },
                conf = { h = 2, l = 2, r = 2 },
            },
            animation = { model = ODD, scene = ".gltf#Scene0", clips = {} },
            ["core/net/owner"] = other,
            ["core/net/sync"] = false,
            Transform = { translation = { x = 12 + 3 * k, y = 0, z = 0 } },
        })
    end
end)

-- The handles of AR18's bodies, which every count of all handles includes.
local function odd_handles(world)
    local n = 0
    for _, e in ipairs(world:query({ with = { "zz/odd" }, optional = { "vr/avatar/rig/bones" } })) do
        n = n + #(e:get("vr/avatar/rig/bones") or {})
    end
    return n
end

local function odd_rigs(world)
    local out = {}
    for _, e in ipairs(world:query({ with = { "zz/odd" }, optional = { "vr/avatar/rig" } })) do
        out[e:get("zz/odd").named and "named" or "plain"] = e:get("vr/avatar/rig")
    end
    return out
end

local function late_rig(world)
    local e = world:query({ with = { "zz/late" }, optional = { "vr/avatar/rig" } })[1]
    return e and e:get("vr/avatar/rig")
end

local function late_body(world)
    return world:query({ with = { "zz/late" }, optional = { "vr/avatar/rig", "vr/avatar/rig/bones" } })[1]
end

local PARTS = { "vr/avatar/rig/spine", "vr/avatar/rig/arm", "vr/avatar/rig/leg", "vr/avatar/rig/finger" }

-- A body's handles, in its list's order.
local function handles_of(world, body)
    return world:query({
        iter_many = body:get("vr/avatar/rig/bones") or {},
        with = { "vr/avatar/rig/bone", "vr/avatar/rig/of" },
        optional = PARTS,
    })
end

-- What a body's handles say, as the parts read it: `bones` by role (the link with its part's data and
-- `at`, its place in the list), and `fingers` by side and finger, base to tip.
local function found(world, body)
    local out = { bones = {}, fingers = { left = {}, right = {} } }
    for k, h in ipairs(handles_of(world, body)) do
        local bone = { at = k }
        for key, v in pairs(h:get("vr/avatar/rig/bone")) do bone[key] = v end
        for _, p in ipairs(PARTS) do
            if h:has(p) then
                for key, v in pairs(h:get(p)) do bone[key] = v end
            end
        end
        out.bones[bone.role] = bone
        if h:has("vr/avatar/rig/finger") then
            local set = out.fingers[bone.side]
            set[bone.finger] = set[bone.finger] or {}
            set[bone.finger][bone.segment] = bone
        end
    end
    return out
end

-- Every handle, one that has lost a link too.
local function all_handles(world)
    local out = world:query({ with = { "vr/avatar/rig/of" }, optional = { "vr/avatar/rig/bone" } })
    for _, h in ipairs(world:query({ with = { "vr/avatar/rig/bone" }, without = { "vr/avatar/rig/of" } })) do
        out[#out + 1] = h
    end
    return out
end

local function name_of(world, entity)
    local row = world:query({ iter_many = { entity }, with = { "Name" } })[1]
    return row and row:get("Name").name
end

-- How many handles each test model has: each role, each twist, each finger segment, and the top.
local HANDLES = { mixamo = 61, ue = 55 }

local function part_for(role)
    if role == "Top" then return nil end
    if role:match("Twist%d+$") then return "vr/avatar/rig/arm" end
    for _, f in ipairs({ "Thumb", "Index", "Middle", "Ring", "Pinky" }) do
        if role:match("^%u%l+" .. f .. "%d+$") then return "vr/avatar/rig/finger" end
    end
    if ({ Hips = 1, Spine = 1, Chest = 1, UpperChest = 1, Neck = 1, Head = 1 })[role] then return "vr/avatar/rig/spine" end
    if role:match("Leg$") or role:match("Foot$") then return "vr/avatar/rig/leg" end
    return "vr/avatar/rig/arm"
end

-- Problems with a body's handles: count, links, parts. Empty when all hold.
local function check_handles(world, body, want)
    local out = {}
    local list = handles_of(world, body)
    local listed = #(body:get("vr/avatar/rig/bones") or {})
    if #list ~= want or listed ~= #list then
        out[#out + 1] = string.format("%d handles (%d listed), want %d", #list, listed, want)
    end
    for _, h in ipairs(list) do
        local link = h:get("vr/avatar/rig/bone")
        if h:get("vr/avatar/rig/of").entity ~= body:id() then
            out[#out + 1] = link.role .. " linked to another body"
        end
        if name_of(world, link.entity) ~= link.name then
            out[#out + 1] = link.role .. " links " .. tostring(name_of(world, link.entity)) .. " not " .. tostring(link.name)
        end
        local want, parts = part_for(link.role), {}
        for _, p in ipairs(PARTS) do
            if h:has(p) then parts[#parts + 1] = p end
        end
        if (want == nil and #parts ~= 0) or (want ~= nil and (#parts ~= 1 or parts[1] ~= want)) then
            out[#out + 1] = link.role .. " parts [" .. table.concat(parts, ",") .. "]"
        end
    end
    return out
end

-- A bone's rest rotation and place in the world, by name, on the untracked copy of `style`.
local function rest_bone(world, bones, style, name)
    for _, c in ipairs(world:query({ with = { "zz/rest" } })) do
        if c:get("zz/rest").style == style then
            for _, b in ipairs(bones:iter_many(world:descendants(c:id()))) do
                if b:get("Name").name == name then
                    return b.GlobalTransform:rotation(), b.GlobalTransform:translation()
                end
            end
        end
    end
end

local function rest_rotation(world, bones, style, name)
    return (rest_bone(world, bones, style, name))
end

-- A finger's last segment, in the space of the bone above its first, with each segment curled by
-- its angle (`angles`, a longer finger repeating the last; none for the rest) about its own axis on
-- its rest rotation, as the solve curls it.
local function fingertip(segs, angles)
    local p, r = { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0, w = 1 }
    for k, seg in ipairs(segs) do
        p = Vec3.add(p, Quat.mul_vec3(r, seg.rest_p))
        local angle = angles and angles[math.min(k, #angles)] or 0
        r = Quat.mul_quat(r, Quat.mul_quat(seg.rest, Quat.from_axis_angle(seg.curl_axis, angle)))
    end
    return p
end

local function rigs(world)
    local out = {}
    for _, e in ipairs(world:query({ with = { "zz/rig" }, optional = { "vr/avatar", "vr/avatar/rig", "vr/avatar/rig/bones", "Children" } })) do
        out[e:get("zz/rig").style] = e
    end
    return out
end

-- the tracked copies' meshes only: the untracked ones keep culling
local function meshes(world)
    local culled, kept = 0, 0
    for _, c in ipairs(world:query({ with = { "zz/rig" } })) do
        local list = world:descendants(c:id())
        for _, m in ipairs(world:query({ with = { "Mesh3d" }, optional = { "NoFrustumCulling" }, iter_many = list })) do
            if m:has("NoFrustumCulling") then kept = kept + 1 else culled = culled + 1 end
        end
    end
    return culled, kept
end

local function close(a, b, eps) return math.abs(a - b) < (eps or 0.003) end

local WANT = {
    mixamo = {
        Hips = "mixamorig:Hips", Spine = "mixamorig:Spine", Chest = "mixamorig:Spine1", UpperChest = "mixamorig:Spine2",
        Neck = "mixamorig:Neck", Head = "mixamorig:Head", LeftShoulder = "mixamorig:LeftShoulder",
        LeftUpperArm = "mixamorig:LeftArm", LeftLowerArm = "mixamorig:LeftForeArm", LeftHand = "mixamorig:LeftHand",
        RightHand = "mixamorig:RightHand", LeftUpperLeg = "mixamorig:LeftUpLeg", LeftLowerLeg = "mixamorig:LeftLeg",
        LeftFoot = "mixamorig:LeftFoot", RightFoot = "mixamorig:RightFoot",
    },
    ue = {
        Hips = "pelvis", Spine = "spine_01", Chest = "spine_03", UpperChest = "spine_05", Neck = "neck_01", Head = "head",
        LeftShoulder = "clavicle_l", LeftUpperArm = "upperarm_l", LeftLowerArm = "lowerarm_l", LeftHand = "hand_l",
        RightHand = "hand_r", RightLowerArm = "lowerarm_r", LeftUpperLeg = "thigh_l", LeftLowerLeg = "calf_l",
        LeftFoot = "foot_l", RightFoot = "foot_r",
    },
}

local function entity_in(v, depth)
    if type(v) == "userdata" then return true end
    if type(v) == "table" and depth < 12 then
        for k, x in pairs(v) do
            if entity_in(k, depth + 1) or entity_in(x, depth + 1) then return true end
        end
    end
    return false
end

local RIG_FILE = "assets/modules/vr/avatar/rig/init.lua"
local revision_before, handles_before
local late_handles = {}
local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end

step(function(world, bones)
    local r = rigs(world)
    return r.mixamo and r.ue and r.mixamo:has("vr/avatar/rig") and r.ue:has("vr/avatar/rig")
        and r.mixamo:get("vr/avatar/rig").ready ~= nil and r.ue:get("vr/avatar/rig").ready ~= nil
        and rest_rotation(world, bones, "mixamo", "mixamorig:LeftHand") ~= nil
        and rest_rotation(world, bones, "ue", "hand_l") ~= nil
end, function(world, bones, commands)
    local r = rigs(world)

    local wrong_way = {}
    for _, style in ipairs({ "mixamo", "ue" }) do
        local view = found(world, r[style])
        for _, side in ipairs({ "left", "right" }) do
            local set = view.fingers[side]
            local _, index_at = rest_bone(world, bones, style, set.index[1].name)
            local _, pinky_at = rest_bone(world, bones, style, set.pinky[1].name)
            for finger, segs in pairs(set) do
                local above = name_of(world, world:query({ iter_many = { segs[1].entity }, with = { "ChildOf" } })[1]:get("ChildOf"))
                local undo = Quat.inverse(rest_rotation(world, bones, style, above))
                local way = finger == "thumb" and Vec3.sub(pinky_at, index_at) or { x = 0, y = -1, z = 0 }
                local closing = Vec3.normalize(Quat.mul_vec3(undo, way))
                local move = Vec3.sub(fingertip(segs, CURL[finger]), fingertip(segs))
                local toward
                if finger == "thumb" then
                    -- its tip crosses the palm; one folding back toward the wrist is bent the wrong way
                    toward = Vec3.dot(Vec3.normalize(move), closing)
                else
                    -- closed, its tip comes back near the knuckle, so how far it went palmward tells,
                    -- as a share of the finger's length: a fist's is about a quarter on these models
                    local length = 0
                    for k = 2, #segs do
                        length = length + Vec3.length(segs[k].rest_p)
                    end
                    toward = Vec3.dot(move, closing) / length
                end
                if toward < (finger == "thumb" and 0.8 or 0.15) then
                    wrong_way[#wrong_way + 1] = string.format("%s %s %s %.2f", style, side, finger, toward)
                end
            end
        end
    end
    table.sort(wrong_way)
    suite.assert_test("AR8_a_curl_closes_every_finger_toward_the_palm", #wrong_way == 0, table.concat(wrong_way, "; "))
    for _, style in ipairs({ "mixamo", "ue" }) do
        local rig = r[style]:get("vr/avatar/rig")
        suite.assert_test("AR1_" .. style .. "_rig_is_ready", rig.ready == true, tostring(rig.error))
        local view = found(world, r[style])
        local wrong = {}
        for role, name in pairs(WANT[style]) do
            local got = view.bones[role] and view.bones[role].name
            if got ~= name then wrong[#wrong + 1] = role .. "=" .. tostring(got) end
        end
        table.sort(wrong)
        suite.assert_test("AR2_" .. style .. "_bones_found_by_role", #wrong == 0, table.concat(wrong, " "))
        local broken = {}
        for role, bone in pairs(view.bones) do
            local up = bone.up and view.bones[bone.up]
            if role == "Top" then
                if bone.up ~= nil then broken[#broken + 1] = "Top has " .. bone.up end
            elseif up == nil then
                broken[#broken + 1] = role .. " has none above"
            else
                local ancestor = false
                for _, id in ipairs(world:ancestors(bone.entity)) do
                    if id == up.entity then ancestor = true break end
                end
                if up.at >= bone.at or not ancestor then broken[#broken + 1] = role .. " under " .. bone.up end
            end
        end
        suite.assert_test("AR5_" .. style .. "_each_handle_names_the_one_above_it", #broken == 0, table.concat(broken, " "))
        suite.assert_test("AR6_" .. style .. "_nothing_in_the_rig_is_an_entity", not entity_in(rig, 0), "")
    end

    local ue = found(world, r.ue)
    local index = ue.fingers.left.index or {}
    suite.assert_test("AR3_unreal_fingers_start_after_the_metacarpal",
        #index == 3 and index[1].name == "index_01_l" and index[3].name == "index_03_l",
        (index[1] and index[1].name or "none") .. ", " .. #index .. " segments")
    local thumb = ue.fingers.right.thumb or {}
    suite.assert_test("AR3_the_thumb_has_no_metacarpal_and_three_segments", #thumb == 3 and thumb[1].name == "thumb_01_r", "")
    local mix = found(world, r.mixamo).fingers.left.index or {}
    suite.assert_test("AR3_mixamo_fingers_have_four_segments", #mix == 4 and mix[1].name == "mixamorig:LeftHandIndex1", "")
    suite.assert_test("AR3_twist_bones_are_not_limb_links", ue.bones.LeftUpperArm.name == "upperarm_l"
        and ue.bones.LeftLowerArm.name == "lowerarm_l" and ue.bones.LeftLowerLeg.name == "calf_l", "")

    -- the hand at (70, 143, -1) cm, its middle finger's first segment at (79.5, 143, 0.5)
    local hand = ue.bones.LeftHand
    suite.assert_test("AR4_a_bone_aimed_through_others_has_the_whole_length", close(hand.len, 0.0962),
        string.format("%.4f m", hand.len))
    suite.assert_test("AR4_lengths_are_in_metres", close(ue.bones.LeftLowerArm.len, 0.26)
        and close(r.ue:get("vr/avatar/rig").measure.arm_left, 0.53),
        string.format("forearm %.4f, arm %.4f", ue.bones.LeftLowerArm.len, r.ue:get("vr/avatar/rig").measure.arm_left))

    local culled, kept = meshes(world)
    suite.assert_test("AR7_the_meshes_keep_culling", culled >= 4 and kept == 0, culled .. " culled, " .. kept .. " not")

    for _, style in ipairs({ "mixamo", "ue" }) do
        local wrong = check_handles(world, r[style], HANDLES[style])
        local view = found(world, r[style])
        for _, role in ipairs({ "LeftHand", "RightHand" }) do
            if view.bones[role].palm == nil then wrong[#wrong + 1] = role .. " has no palm" end
        end
        suite.assert_test("AR10_" .. style .. "_one_handle_for_each_bone_linked_with_its_part", #wrong == 0,
            table.concat(wrong, "; "))
        local added = {}
        for _, id in ipairs(world:descendants(r[style]:id())) do
            for component in world:get_entity(id):pairs() do
                if component:sub(1, 10) == "vr/avatar/" and component ~= "vr/avatar/rig/handles" then
                    added[#added + 1] = component
                end
            end
        end
        suite.assert_test("AR11_" .. style .. "_nothing_on_the_model_but_the_engine_s_list", #added == 0,
            table.concat(added, ","))
        local at = {}
        for k, h in ipairs(handles_of(world, r[style])) do
            at[h:get("vr/avatar/rig/bone").role] = k
        end
        suite.assert_test("AR12_" .. style .. "_handles_in_the_walk_s_order",
            at.Top < at.Hips and at.Hips < at.Spine and at.Spine < at.LeftHand and at.LeftHand < at.LeftIndex1
                and at.LeftIndex1 < at.LeftIndex2,
            string.format("top %s hips %s spine %s hand %s index1 %s index2 %s", tostring(at.Top), tostring(at.Hips),
                tostring(at.Spine), tostring(at.LeftHand), tostring(at.LeftIndex1), tostring(at.LeftIndex2)))
    end
    local mixamo_index = {}
    for _, h in ipairs(handles_of(world, r.mixamo)) do
        local link = h:get("vr/avatar/rig/bone")
        if link.role == "LeftIndex1" then mixamo_index = h:get("vr/avatar/rig/finger") end
    end
    suite.assert_test("AR10_a_finger_handle_carries_its_finger", mixamo_index.side == "left"
        and mixamo_index.finger == "index" and mixamo_index.segment == 1 and mixamo_index.curl_axis ~= nil, "")
    commands:entity(r.ue:id()):remove("vr/avatar")
end)
step(function() return t - mark > 0.3 end, function(world, bones)
    local r = rigs(world)
    local culled = meshes(world)
    suite.assert_test("AR7_they_still_cull_when_vr_avatar_goes", culled >= 2 and not r.ue:has("vr/avatar/rig"),
        culled .. " culled")
    local left, lists = 0, 0
    for _, h in ipairs(all_handles(world)) do
        local of = h:get("vr/avatar/rig/of")
        if of == nil or of.entity == r.ue:id() then left = left + 1 end
    end
    for _, id in ipairs(world:descendants(r.ue:id())) do
        if world:get_entity(id):get("vr/avatar/rig/handles") ~= nil then lists = lists + 1 end
    end
    suite.assert_test("AR13_the_rig_taken_off_takes_its_handles", left == 0 and lists == 0 and not r.ue:has("vr/avatar/rig/bones"),
        left .. " handles, " .. lists .. " bones listing one")
end)
step(function(world)
    local rig = late_rig(world)
    return rig ~= nil and rig.ready == false
end, function()
    write_file_bytes("assets/" .. LATE .. ".gltf", read_file_bytes("assets/modules/vr/avatar/tests/fixtures/humanoid_mixamo.gltf"))
end)
step(function(world)
    local rig = late_rig(world)
    return (rig ~= nil and rig.ready == true) or t - mark > 15
end, function(world)
    local rig = late_rig(world)
    suite.assert_test("AR9_a_model_arriving_after_discovery_gave_up_gets_its_rig", rig ~= nil and rig.ready == true,
        rig and tostring(rig.error) or "no rig")
    write_file_bytes("assets/" .. LATE .. ".gltf", read_file_bytes("assets/modules/vr/avatar/tests/fixtures/humanoid_ue.gltf"))
end)
step(function(world)
    local rig = late_rig(world)
    local hand = rig ~= nil and rig.ready == true and found(world, late_body(world)).bones.LeftHand
    return (hand and hand.name == "hand_l") or t - mark > 15
end, function(world)
    local rig = late_rig(world)
    local hand = rig and rig.ready and found(world, late_body(world)).bones.LeftHand
    suite.assert_test("AR9_a_model_switched_for_another_skeleton_gets_a_new_rig", hand ~= nil and hand.name == "hand_l",
        hand and hand.name or tostring(rig and rig.error))
    os.remove("assets/" .. LATE .. ".gltf")
end)
-- the old skeleton's bones may go a frame after the new rig is found
step(function() return t - mark > 0.5 end, function(world)
    local body = late_body(world)
    local wrong = check_handles(world, body, HANDLES.ue)
    local stale = 0
    for _, h in ipairs(all_handles(world)) do
        local of, link = h:get("vr/avatar/rig/of"), h:get("vr/avatar/rig/bone")
        if of == nil or link == nil or (of.entity == body:id() and name_of(world, link.entity) == nil) then
            stale = stale + 1
        end
    end
    suite.assert_test("AR14_a_switched_model_has_only_the_new_skeleton_s_handles", #wrong == 0 and stale == 0,
        stale .. " stale; " .. table.concat(wrong, "; "))
    revision_before = rigs(world).mixamo:get("vr/avatar/rig").revision
    handles_before = #handles_of(world, rigs(world).mixamo)
    write_file_bytes(RIG_FILE, read_file_bytes(RIG_FILE))
end)
step(function() return t - mark > 2 end, function(world, bones, commands)
    local m = rigs(world).mixamo
    local wrong = check_handles(world, m, HANDLES.mixamo)
    suite.assert_test("AR15_a_reload_finds_the_rig_again_with_one_set_of_handles",
        m:get("vr/avatar/rig").revision == revision_before + 1 and #handles_of(world, m) == handles_before and #wrong == 0
            and #all_handles(world) == handles_before + #handles_of(world, late_body(world)) + odd_handles(world),
        string.format("revision %s (was %s), %d handles (was %d), %d in all", tostring(m:get("vr/avatar/rig").revision),
            tostring(revision_before), #handles_of(world, m), handles_before, #all_handles(world)) .. " " .. table.concat(wrong, "; "))
    for _, h in ipairs(handles_of(world, late_body(world))) do
        late_handles[#late_handles + 1] = h:id()
    end
    commands:entity(late_body(world):id()):despawn()
    -- as a scene ready again would
    commands:entity(m:id()):insert({ ["vr/avatar/rig/settle"] = { frames_left = 240, last_count = -1, stable = 0 } })
end)
step(function() return t - mark > 0.3 end, function(world)
    local m = rigs(world).mixamo
    -- a handle that lost both links has nothing left to query it by
    local kept = 0
    for _, id in ipairs(late_handles) do
        if world:get_entity(id) ~= nil then kept = kept + 1 end
    end
    suite.assert_test("AR16_a_body_despawned_takes_its_handles", #late_handles > 0 and kept == 0
        and #all_handles(world) == #handles_of(world, m) + odd_handles(world),
        string.format("%d of %d kept, %d in all, %d the mixamo body's", kept, #late_handles, #all_handles(world), #handles_of(world, m)))
end)
step(function(world) return rigs(world).mixamo:get("vr/avatar/rig").revision == revision_before + 2 or t - mark > 5 end, function(world)
    local m = rigs(world).mixamo
    local wrong = check_handles(world, m, HANDLES.mixamo)
    suite.assert_test("AR17_looked_for_again_one_set_of_handles", m:get("vr/avatar/rig").revision == revision_before + 2
        and #all_handles(world) == handles_before + odd_handles(world) and #wrong == 0,
        string.format("revision %s, %d in all (want %d) %s", tostring(m:get("vr/avatar/rig").revision), #all_handles(world),
            handles_before, table.concat(wrong, "; ")))
end)
step(function(world)
    local o = odd_rigs(world)
    return (o.plain and o.plain.ready ~= nil and o.named and o.named.ready ~= nil) or t - mark > 15
end, function(world)
    local o = odd_rigs(world)
    local named
    for _, e in ipairs(world:query({ with = { "zz/odd" }, optional = { "vr/avatar/rig/bones" } })) do
        if e:get("zz/odd").named then named = e end
    end
    local hand = o.named and o.named.ready and found(world, named).bones.LeftHand
    suite.assert_test("AR18_a_prefix_the_defaults_do_not_know_finds_no_rig", o.plain and o.plain.ready == false,
        o.plain and tostring(o.plain.error) or "none")
    suite.assert_test("AR18_names_on_the_body_find_it", o.named and o.named.ready == true and hand ~= nil and hand.name == "zzbone.LeftHand",
        o.named and (hand and hand.name or tostring(o.named.error)) or "none")
end)

local done = false
local function tidy()
    os.remove("assets/" .. ODD .. ".gltf")
end
app:add_systems(Update, {
    World,
    Query[{ with = { "Name", "GlobalTransform" } }],
    Commands,
}, function(world, bones, commands)
    t = t + world:delta_time()
    if done then
        return
    end
    local s = steps[at]
    if s == nil then
        done = true
        tidy()
        suite.finish("AvatarRigSuite")
    elseif s.ready(world, bones) then
        s.act(world, bones, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("AR0_stuck_at_step_" .. at, false, "")
        done = true
        tidy()
        suite.finish("AvatarRigSuite")
    end
end):in_set("zz/avatar_rig_drive")
