-- The rig: the humanoid bones of the model `animation` draws under a body, found by name and shape,
-- on this client only. `avatar` adds it with the first hand request. Each bone a part poses gets a
-- handle, an entity of this mod's own linked to the bone and to the body, so the parts reach their
-- bones without walking the model and nothing is added to the model's bones.
--
-- avatar/rig = {
--     ready = <found>, error = <why not>, revision = <counts each finding>,
--     measure = { upper_left, lower_left, upper_right, lower_right, arm_left, arm_right, spine_len,
--         leg_len, eye_height = <the eyes above the model's floor>,
--         look_yaw = <the yaw, in the model's space, of a frame looking down its -Z the way the model
--         faces> },
--     unmapped = { <roles the model has no bone for> },
-- }
--
-- avatar/rig/names = {
--     strip_prefixes, side_affixes = { { pat, side } }, anchors = { <role> = { tokens } },
--     finger_tokens = { <finger> = { ... } }, finger_skip, leaf_markers, twist_markers,
-- } = <more names a model's bones may have, lowercase, as NAMES below, each list added to the defaults; put on a
--     body by a game whose model names its bones otherwise, and read only while the rig is looked for>
--
-- avatar/rig/settle = {
--     frames_left = <tries left>,
--     last_count = <the model's descendants last try>,
--     stable = <tries the count has held>,
-- }
--
-- A handle, one for each bone a part poses, spawned in the walk's order (a parent before its children):
--
-- avatar/rig/bone = { entity = <the model's bone>, role, name, rest, rest_p, dir, len, rest_scale,
--     up = <the role of the nearest bone above it with a handle; none on the top> }
-- avatar/rig/handles: on a model's bone, its handles, kept by the engine
-- avatar/rig/of = { entity = <the body> }
-- avatar/rig/bones: on a body, its handles, kept by the engine
--
-- and the part that poses it, as plain data:
--
-- avatar/rig/spine = { front, height, from_look }: Hips, Spine, Chest, UpperChest, Neck, Head
-- avatar/rig/arm = { side, bend, rest_in_upper, rest_in_lower, palm, along }: Shoulder, UpperArm,
--     LowerArm, Hand (`palm`: its palm's normal in its own space, from its length and its thumb),
--     and a forearm's twist bones (`<Side>LowerArmTwist<k>`, with `along`)
-- avatar/rig/leg = { side, bend, height, from_hips, rest_in_upper, stance, rest_facing }:
--     UpperLeg, LowerLeg, Foot
-- avatar/rig/finger = { side, finger, segment, curl_axis }: each segment (`LeftIndex2`)
--
-- The topmost node the solve writes, the armature on most rigs, has a handle with `role = "Top"`
-- and no part: a calibration grows it about the model's origin.

local On = require("bevy::ecs::prelude::On")
local Quat = require("bevy::math::Quat")
local SceneInstanceReady = require("bevy::scene::SceneInstanceReady")
local Vec3 = require("bevy::math::Vec3")

-- The names bones are found by: only the extremities are found by name; every other bone comes from
-- the skeleton's shape between them, as names are the least portable thing about a rig and "the arm
-- is the chain between the chest and the hand" holds for all of them.
--
-- A name matches an anchor when, lowercased, with a namespace prefix and a side affix taken off and
-- a trailing index dropped, it ends with one of the anchor's tokens. Ending with, not containing,
-- is what keeps `LeftHand` apart from `LeftHandIndex1`.
local NAMES = {
    strip_prefixes = { "mixamorig:", "mixamorig_", "mixamorig", "bip01 ", "bip01_", "bip001 ", "armature|", "root|" },

    -- Whole words before single letters, so `left...` is never taken by the bare `l` rule.
    side_affixes = {
        { pat = "^left[_%.%-]?", side = "left" },
        { pat = "[_%.%-]left$", side = "left" },
        { pat = "^right[_%.%-]?", side = "right" },
        { pat = "[_%.%-]right$", side = "right" },
        { pat = "^l[_%.%-]", side = "left" },
        { pat = "[_%.%-]l$", side = "left" },
        { pat = "^r[_%.%-]", side = "right" },
        { pat = "[_%.%-]r$", side = "right" },
    },

    anchors = {
        Hips = { tokens = { "hips", "pelvis", "hip" }, required = true },
        Head = { tokens = { "head" }, required = true },
        Neck = { tokens = { "neck" } },
        LeftHand = { tokens = { "hand", "wrist" }, side = "left", required = true },
        RightHand = { tokens = { "hand", "wrist" }, side = "right", required = true },
        LeftFoot = { tokens = { "foot", "ankle" }, side = "left" },
        RightFoot = { tokens = { "foot", "ankle" }, side = "right" },
    },

    -- Under a hand only. A chain starts at the shallowest bone naming the finger that is not a
    -- metacarpal (an Unreal rig's palm bone, which must not curl), and runs down its children.
    finger_tokens = {
        thumb = { "thumb" },
        index = { "index", "point", "fore" },
        middle = { "middle", "mid" },
        ring = { "ring" },
        pinky = { "pinky", "little", "pink" },
    },
    finger_skip = { "metacarpal", "meta" },

    -- Exporters' tip markers, which carry no weight.
    leaf_markers = { "_end$", "end$", "_tip$", "tip$", "nub$" },

    -- Inside a limb but not one of its links: mapped as one, a forearm twist would put the elbow
    -- in the wrong place.
    twist_markers = { "twist", "roll", "helper", "bend" },

    -- From the hips up; a longer spine fills the first and last, and the middle one at its middle.
    spine_slots = { "Spine", "Chest", "UpperChest" },
    -- From the torso out, counted back from the hand: no clavicle leaves `Shoulder` unmapped.
    arm_slots = { "Shoulder", "UpperArm", "LowerArm" },
    leg_slots = { "UpperLeg", "LowerLeg" },
}

-- From a skeleton as plain data to the humanoid bones the solve needs. `nodes` is a list in
-- depth-first order, the model's descendants: `{ name, joint, parent, children, t = <its Transform>,
-- ws = <its world scale> }`, `parent` and `children` being places in the list (`parent` nil under
-- the model), and `joint` whether a skin moves with it. Only joints are bones when any node is one.
local Discover = {}

local function find_any(s, patterns)
    for _, pat in ipairs(patterns) do
        if string.find(s, pat) then
            return true
        end
    end
    return false
end

local function ends_with_any(s, tokens)
    for _, tok in ipairs(tokens) do
        if #s >= #tok and string.sub(s, -#tok) == tok then
            return true
        end
    end
    return false
end

--- Lowercased, without a namespace prefix.
function Discover.normalize(name, names)
    local n = string.lower(name or "")
    for _, prefix in ipairs(names.strip_prefixes) do
        if string.sub(n, 1, #prefix) == prefix then
            n = string.sub(n, #prefix + 1)
            break
        end
    end
    return (string.gsub(n, "^[%s_%.%-|:]+", ""))
end

--- The bare token and the side: `LeftHand` and `hand_l` are both `hand`, left; `spine_01` is `spine`.
function Discover.analyze(name, names)
    local base, side = Discover.normalize(name, names), nil
    for _, affix in ipairs(names.side_affixes) do
        if string.find(base, affix.pat) then
            base = string.gsub(base, affix.pat, "")
            side = affix.side
            break
        end
    end
    base = string.gsub(base, "[_%.%-]?%d+$", "")
    base = string.gsub(base, "[%s_%.%-|:]+$", "")
    return base, side
end

local function depth(nodes, i)
    local d = 0
    while nodes[i].parent do
        i = nodes[i].parent
        d = d + 1
    end
    return d
end

local function plain(nodes, i, names)
    local norm = Discover.normalize(nodes[i].name, names)
    return not find_any(norm, names.leaf_markers) and not find_any(norm, names.twist_markers)
end

--- The places strictly between `from` and the first ancestor `stop` answers true for, top down,
--- without twists and leaves.
local function chain_between(nodes, from, stop, names)
    local links = {}
    local i = nodes[from].parent
    while i and not stop(i) do
        if plain(nodes, i, names) then
            table.insert(links, 1, i)
        end
        i = nodes[i].parent
    end
    return links
end

local function assign_slots(links, slots, from_base)
    local out = {}
    local n = #links
    if from_base then
        out[slots[1]] = links[1]
        if n == 2 then
            out[slots[2]] = links[2]
        elseif n > 2 then
            out[slots[#slots]] = links[n]
            local mid = math.ceil(n / 2)
            if #slots >= 3 and mid > 1 and mid < n then
                out[slots[2]] = links[mid]
            end
        end
    else
        for k = 0, math.min(#slots, n) - 1 do
            out[slots[#slots - k]] = links[n - k]
        end
    end
    return out
end

--- Where `to`'s origin is in `from`'s own space, `to` being below `from`.
local function offset(nodes, from, to)
    local p = nodes[to].t.translation
    local i = nodes[to].parent
    while i and i ~= from do
        local t = nodes[i].t
        p = Vec3.add(t.translation, Quat.mul_vec3(t.rotation, Vec3.mul(t.scale, p)))
        i = nodes[i].parent
    end
    return p
end

--- `i`'s rest rotation in `from`'s own space, `i` being below `from`.
local function rotation_in(nodes, from, i)
    local r = nodes[i].t.rotation
    local k = nodes[i].parent
    while k and k ~= from do
        r = Quat.mul_quat(nodes[k].t.rotation, r)
        k = nodes[k].parent
    end
    return r
end

--- The side a hand's palm faces and the way across its knuckles toward the pinky, in the hand's own
--- space, or nil. The knuckles span a plane with the hand's length, and the thumb's base sits off it
--- on the palm's side: on every rig measured (Mixamo, an Unreal mannequin, a MetaHuman) that side is
--- where the rest pose's palm faces.
local function palm_and_pinky(nodes, hand, set)
    local function base(finger)
        return set[finger] and set[finger][1] and offset(nodes, hand, set[finger][1])
    end
    local first, last = base("index"), base("pinky") or base("ring")
    local mid, thumb = base("middle") or base("ring") or base("index"), base("thumb")
    if not (first and last and mid and thumb) then
        return nil
    end
    local across = Vec3.sub(last, first)
    local n = Vec3.cross(mid, across)
    if Vec3.length_squared(n) < 1e-12 or Vec3.length_squared(across) < 1e-12 then
        return nil
    end
    n = Vec3.normalize(n)
    if Vec3.dot(n, Vec3.sub(thumb, first)) < 0 then
        n = Vec3.mul(n, { x = -1, y = -1, z = -1 })
    end
    return n, Vec3.normalize(across)
end

--- What the solve keeps of a bone: the direction it points in its own space, toward `aim` (any
--- bone below it), and its length in metres, scaled by the bone's own world scale (an armature's
--- 0.01 applies below it). A clip keys rotations, never a child's translation, so both are the same
--- in any pose and on any frame.
local function capture(nodes, i, aim)
    local bone = { name = nodes[i].name, at = i, rest = nodes[i].t.rotation, rest_p = nodes[i].t.translation, len = 0 }
    if aim then
        local p = offset(nodes, i, aim)
        local len = Vec3.length(p)
        if len > 1e-6 then
            bone.dir = Vec3.normalize(p)
            bone.len = len * nodes[i].ws
        end
    end
    return bone
end

local function fingers_of(nodes, hand, names)
    local below = {}
    local stack = { hand }
    while #stack > 0 do
        for _, c in ipairs(nodes[table.remove(stack)].children) do
            below[#below + 1] = c
            stack[#stack + 1] = c
        end
    end
    local out = {}
    for finger, tokens in pairs(names.finger_tokens) do
        local function names_it(i)
            local norm = Discover.normalize(nodes[i].name, names)
            return find_any(norm, tokens) and not find_any(norm, names.leaf_markers)
                and not find_any(norm, names.finger_skip)
        end
        local root, root_depth = nil, math.huge
        for _, i in ipairs(below) do
            if names_it(i) and depth(nodes, i) < root_depth then
                root, root_depth = i, depth(nodes, i)
            end
        end
        if root then
            local chain = { root }
            local next_one = root
            while next_one do
                local cur = next_one
                next_one = nil
                for _, c in ipairs(nodes[cur].children) do
                    if names_it(c) then
                        next_one = c
                        chain[#chain + 1] = c
                        break
                    end
                end
            end
            out[finger] = chain
        end
    end
    return out
end

--- The rig: `{ chain, count, bones, fingers, measure, unmapped, top }`, nil and the handles; or nil and the
--- missing anchors.
--- `chain` is every node from the model down to each bone the solve reads, top down, a parent
--- before its children: `{ name, parent = <place in chain>, index = <place in `nodes`>, read }`,
--- and `t` for a node with no name, which the solve takes as it stood. A bone's `at` is its place
--- in `chain`. `count` is how many nodes the model had, so the solve can tell its walk still holds.
function Discover.build(nodes, names)
    local skinned = false
    for _, node in ipairs(nodes) do
        skinned = skinned or node.joint
    end
    local sem = {}
    for role, spec in pairs(names.anchors) do
        local best, best_depth = nil, math.huge
        for i, node in ipairs(nodes) do
            if node.name and (node.joint or not skinned)
                and not find_any(Discover.normalize(node.name, names), names.leaf_markers) then
                local base, side = Discover.analyze(node.name, names)
                if ends_with_any(base, spec.tokens) and (spec.side == nil or spec.side == side)
                    and depth(nodes, i) < best_depth then
                    best, best_depth = i, depth(nodes, i)
                end
            end
        end
        sem[role] = best
    end
    local missing = {}
    for role, spec in pairs(names.anchors) do
        if spec.required and not sem[role] then
            missing[#missing + 1] = role
        end
    end
    if #missing > 0 then
        table.sort(missing)
        return nil, missing
    end

    local hips = sem.Hips
    local spine = chain_between(nodes, sem.Neck or sem.Head, function(i) return i == hips end, names)
    for slot, i in pairs(assign_slots(spine, names.spine_slots, true)) do
        sem[slot] = i
    end
    local torso = { [hips] = true }
    for _, i in ipairs(spine) do
        torso[i] = true
    end
    for _, side in ipairs({ "Left", "Right" }) do
        if sem[side .. "Hand"] then
            local arm = chain_between(nodes, sem[side .. "Hand"], function(i) return torso[i] end, names)
            for slot, i in pairs(assign_slots(arm, names.arm_slots, false)) do
                sem[side .. slot] = i
            end
        end
        if sem[side .. "Foot"] then
            local leg = chain_between(nodes, sem[side .. "Foot"], function(i) return i == hips end, names)
            for slot, i in pairs(assign_slots(leg, names.leg_slots, false)) do
                sem[side .. slot] = i
            end
        end
    end

    local fingers = {
        left = fingers_of(nodes, sem.LeftHand, names),
        right = fingers_of(nodes, sem.RightHand, names),
    }

    local aim = {
        Hips = sem.Spine or sem.Chest or sem.UpperChest,
        Spine = sem.Chest or sem.UpperChest or sem.Neck or sem.Head,
        Chest = sem.UpperChest or sem.Neck or sem.Head,
        UpperChest = sem.Neck or sem.Head,
        Neck = sem.Head,
        Head = nodes[sem.Head].children[1],
    }
    for _, side in ipairs({ "Left", "Right" }) do
        local f = fingers[string.lower(side)]
        aim[side .. "Shoulder"] = sem[side .. "UpperArm"]
        aim[side .. "UpperArm"] = sem[side .. "LowerArm"]
        aim[side .. "LowerArm"] = sem[side .. "Hand"]
        -- down the middle finger, so the palm's forward is defined on a rig with no palm bone
        aim[side .. "Hand"] = (f.middle and f.middle[1]) or (f.index and f.index[1]) or nodes[sem[side .. "Hand"]].children[1]
        aim[side .. "UpperLeg"] = sem[side .. "LowerLeg"]
        aim[side .. "LowerLeg"] = sem[side .. "Foot"]
    end

    local bones = {}
    for role, i in pairs(sem) do
        bones[role] = capture(nodes, i, aim[role])
    end
    -- The way the body faces at rest, in the model's space: across the shoulders and up the spine, or
    -- glTF's +Z without both shoulders. The hips keep it in their own space, so the solve can turn
    -- them to face where the body does; the head keeps its rest rotation from a headset looking that
    -- way (a headset looks down its -Z), so it can take the headset's rotation outright. Neither is
    -- caught from a tracked frame, which would keep whatever the player looked at then.
    local facing
    if sem.LeftUpperArm and sem.RightUpperArm then
        local across = Vec3.sub(offset(nodes, nil, sem.LeftUpperArm), offset(nodes, nil, sem.RightUpperArm))
        local up = Vec3.sub(offset(nodes, nil, sem.Head), offset(nodes, nil, hips))
        local f = Vec3.cross(across, up)
        facing = Vec3.length_squared(f) > 1e-12 and Vec3.normalize(f) or nil
    end
    local front = facing or { x = 0, y = 0, z = 1 }
    bones.Hips.front = Vec3.normalize(Quat.mul_vec3(Quat.inverse(rotation_in(nodes, nil, hips)), front))
    local look = Quat.from_rotation_y(math.atan(-front.x, -front.z))
    bones.Head.from_look = Quat.normalize(Quat.mul_quat(Quat.inverse(look), rotation_in(nodes, nil, sem.Head)))
    -- An elbow folds toward the arm's front, the way the body faces. A rest pose's arms are near
    -- straight, so their bends cannot say which way they fold. The forearm and hand keep their rest
    -- rotation under the bone above them, so the solve can bend the elbow as a hinge and tell the
    -- wrist's roll from it. A forearm's twist bones take that roll by how far along it they sit.
    for _, side in ipairs({ "Left", "Right" }) do
        local upper, lower, hand = bones[side .. "UpperArm"], bones[side .. "LowerArm"], bones[side .. "Hand"]
        if upper and lower and upper.dir then
            if facing then
                local front = Vec3.reject_from_normalized(
                    Quat.mul_vec3(Quat.inverse(rotation_in(nodes, nil, upper.at)), facing), upper.dir)
                if Vec3.length_squared(front) > 1e-8 then
                    upper.bend = Vec3.normalize(front)
                end
            end
            lower.rest_in_upper = rotation_in(nodes, upper.at, lower.at)
            if hand then
                hand.rest_in_lower = rotation_in(nodes, lower.at, hand.at)
            end
            local reach = hand and Vec3.length(offset(nodes, lower.at, hand.at)) or 0
            lower.twists = {}
            for _, c in ipairs(nodes[lower.at].children) do
                if nodes[c].name and (nodes[c].joint or not skinned) and lower.dir and reach > 1e-6
                    and find_any(Discover.normalize(nodes[c].name, names), names.twist_markers) then
                    local along = Vec3.dot(offset(nodes, lower.at, c), lower.dir) / reach
                    lower.twists[#lower.twists + 1] = { name = nodes[c].name, at = c, along = math.max(0, math.min(1, along)) }
                end
            end
        end
    end
    -- A knee folds the other way, the shin swinging back from the way the body faces. Each foot keeps
    -- where it stands under the hips and its rest rotation, both turned to face +Z, so the solve can
    -- put it under the hips and turn it to any yaw; heights are above the model's origin, its floor.
    bones.Hips.height = offset(nodes, nil, hips).y
    local unface = Quat.from_rotation_y(-math.atan(front.x, front.z))
    for _, side in ipairs({ "Left", "Right" }) do
        local upper, lower, foot = bones[side .. "UpperLeg"], bones[side .. "LowerLeg"], bones[side .. "Foot"]
        if upper and lower and foot and upper.dir and lower.dir then
            local back = Vec3.reject_from_normalized(
                Quat.mul_vec3(Quat.inverse(rotation_in(nodes, nil, upper.at)), { x = -front.x, y = -front.y, z = -front.z }), upper.dir)
            if Vec3.length_squared(back) > 1e-8 then
                upper.bend = Vec3.normalize(back)
            end
            upper.height = offset(nodes, nil, upper.at).y
            upper.from_hips = Quat.mul_vec3(unface, Vec3.sub(offset(nodes, nil, upper.at), offset(nodes, nil, hips)))
            lower.rest_in_upper = rotation_in(nodes, upper.at, lower.at)
            local ankle = offset(nodes, nil, foot.at)
            foot.height = ankle.y
            local under = Quat.mul_vec3(unface, Vec3.sub(ankle, offset(nodes, nil, hips)))
            foot.stance = { x = under.x, y = 0, z = under.z }
            foot.rest_facing = Quat.normalize(Quat.mul_quat(unface, rotation_in(nodes, nil, foot.at)))
        end
    end
    -- A finger closes toward the palm, and the thumb across it toward the pinky, its pad facing the
    -- fingers: each segment turns about the normal of the finger's length and that way, signed so a
    -- positive curl closes it, kept in the segment's own space. A rest pose's fingers are near
    -- straight, so their bends cannot say which way they close.
    local finger_bones = {}
    for side, set in pairs(fingers) do
        finger_bones[side] = {}
        local hand = sem[side == "left" and "LeftHand" or "RightHand"]
        local palm, pinky
        if hand then
            palm, pinky = palm_and_pinky(nodes, hand, set)
        end
        for finger, list in pairs(set) do
            local segs = {}
            for k, i in ipairs(list) do
                segs[k] = capture(nodes, i, list[k + 1])
            end
            local across
            if palm and #list > 1 then
                local length = Vec3.sub(offset(nodes, hand, list[#list]), offset(nodes, hand, list[1]))
                local n = Vec3.cross(length, finger == "thumb" and pinky or palm)
                if Vec3.length_squared(n) > 1e-12 then
                    across = Vec3.normalize(n)
                end
            end
            for k, seg in ipairs(segs) do
                seg.curl_axis = across
                    and Vec3.normalize(Quat.mul_vec3(Quat.inverse(rotation_in(nodes, hand, list[k])), across))
                    or { x = 1, y = 0, z = 0 }
            end
            finger_bones[side][finger] = segs
        end
    end

    -- A handle for each bone a part poses, with that part's data; `index` is its place in `nodes`.
    local SPINE = { Hips = true, Spine = true, Chest = true, UpperChest = true, Neck = true, Head = true }
    local handles = {}
    local function handle(i, role, bone, part, data)
        handles[#handles + 1] = {
            index = i,
            link = { role = role, name = nodes[i].name, rest = bone.rest, rest_p = bone.rest_p, dir = bone.dir, len = bone.len },
            part = part,
            data = data,
        }
    end
    for role, bone in pairs(bones) do
        local side = role:match("^Left") and "left" or role:match("^Right") and "right" or nil
        if SPINE[role] then
            handle(bone.at, role, bone, "avatar/rig/spine", { front = bone.front, height = bone.height, from_look = bone.from_look })
        elseif role:match("Leg$") or role:match("Foot$") then
            handle(bone.at, role, bone, "avatar/rig/leg", {
                side = side, bend = bone.bend, height = bone.height, from_hips = bone.from_hips,
                rest_in_upper = bone.rest_in_upper, stance = bone.stance, rest_facing = bone.rest_facing,
            })
        else
            -- the hand's palm faces the normal of its length and its thumb's first segment
            local thumb = role:match("Hand$") and finger_bones[side] and finger_bones[side].thumb
            local palm = thumb and thumb[1] and bone.dir and Vec3.cross(bone.dir, Vec3.normalize(thumb[1].rest_p))
            handle(bone.at, role, bone, "avatar/rig/arm", {
                side = side, bend = bone.bend, rest_in_upper = bone.rest_in_upper, rest_in_lower = bone.rest_in_lower,
                palm = palm and Vec3.length_squared(palm) > 1e-8 and Vec3.normalize(palm) or nil,
            })
            for k, tw in ipairs(bone.twists or {}) do
                handle(tw.at, role .. "Twist" .. k, capture(nodes, tw.at), "avatar/rig/arm", { side = side, along = tw.along })
            end
        end
    end
    for side, set in pairs(finger_bones) do
        local S = side == "left" and "Left" or "Right"
        for finger, segs in pairs(set) do
            for k, seg in ipairs(segs) do
                handle(seg.at, S .. string.upper(string.sub(finger, 1, 1)) .. string.sub(finger, 2) .. k, seg,
                    "avatar/rig/finger", { side = side, finger = finger, segment = k, curl_axis = seg.curl_axis })
            end
        end
    end

    -- The chain: every ancestor of every captured bone, in the list's own (depth-first) order. The
    -- solve reads a node only for what it poses: `body` for the torso, head, arms and legs,
    -- `fingers` for the fingers alone.
    local RANK = { fingers = 1, body = 2 }
    local wanted = {}
    local function want(i, what)
        while i and (wanted[i] == nil or RANK[wanted[i]] < RANK[what]) do
            wanted[i] = what
            i = nodes[i].parent
        end
    end
    for role, bone in pairs(bones) do
        want(bone.at, "body")
        for _, tw in ipairs(bone.twists or {}) do
            want(tw.at, "body")
        end
    end
    for _, set in pairs(finger_bones) do
        for _, segs in pairs(set) do
            for _, bone in ipairs(segs) do
                want(bone.at, "fingers")
            end
        end
    end
    local chain, place = {}, {}
    for i, node in ipairs(nodes) do
        if wanted[i] then
            chain[#chain + 1] = {
                name = node.name,
                parent = node.parent and place[node.parent],
                t = node.name == nil and node.t or nil,
                index = i,
                read = wanted[i],
            }
            place[i] = #chain
        end
    end
    for _, bone in pairs(bones) do
        bone.at = place[bone.at]
        for _, tw in ipairs(bone.twists or {}) do
            tw.at = place[tw.at]
        end
    end
    for _, set in pairs(finger_bones) do
        for _, segs in pairs(set) do
            for _, bone in ipairs(segs) do
                bone.at = place[bone.at]
            end
        end
    end

    local function len(role)
        return bones[role] and bones[role].len or 0
    end
    local measure = {
        upper_left = len("LeftUpperArm"),
        lower_left = len("LeftLowerArm"),
        upper_right = len("RightUpperArm"),
        lower_right = len("RightLowerArm"),
        spine_len = len("Hips") + len("Spine") + len("Chest") + len("UpperChest") + len("Neck"),
        leg_len = len("LeftUpperLeg") + len("LeftLowerLeg"),
    }
    measure.arm_left = measure.upper_left + measure.lower_left
    measure.arm_right = measure.upper_right + measure.lower_right
    -- the eyes sit about two fifths of the way up the head bone, above the model's floor
    measure.eye_height = offset(nodes, nil, sem.Head).y + 0.4 * len("Head")
    -- a frame looking the way the model faces, for a part whose request gives no yaw of its own
    measure.look_yaw = math.atan(-front.x, -front.z)

    local unmapped = {}
    for _, role in ipairs({ "Neck", "Spine", "Chest", "UpperChest", "LeftShoulder", "LeftUpperArm", "LeftLowerArm",
        "RightShoulder", "RightUpperArm", "RightLowerArm", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
        "RightUpperLeg", "RightLowerLeg", "RightFoot" }) do
        if not bones[role] then
            unmapped[#unmapped + 1] = role
        end
    end

    -- The topmost node the solve writes, the armature on most rigs: a calibration scales it about the
    -- model's origin, the floor, so every bone below grows with it.
    local top
    for k, node in ipairs(chain) do
        if node.name then
            local t = nodes[node.index].t
            top = { at = k, translation = t.translation, scale = t.scale }
            handles[#handles + 1] = {
                index = node.index,
                link = { role = "Top", name = node.name, rest = t.rotation, rest_p = t.translation, rest_scale = t.scale, len = 0 },
            }
            break
        end
    end
    table.sort(handles, function(a, b) return a.index < b.index end)
    local role_at = {}
    for _, h in ipairs(handles) do
        role_at[h.index] = h.link.role
    end
    for _, h in ipairs(handles) do
        local i = nodes[h.index].parent
        while i and role_at[i] == nil do
            i = nodes[i].parent
        end
        h.link.up = i and role_at[i]
    end

    return { chain = chain, count = #nodes, bones = bones, fingers = finger_bones, measure = measure, unmapped = unmapped, top = top },
        nil, handles
end


local SETTLE = { frames_left = 240, last_count = -1, stable = 0 }

local function joined(first, second)
    local out = {}
    for _, v in ipairs(first or {}) do out[#out + 1] = v end
    for _, v in ipairs(second or {}) do out[#out + 1] = v end
    return out
end

-- The default names with a body's own added: a game's first, so its prefix or affix is tried before
-- a default one that would take part of it.
local function with_names(extra)
    if extra == nil then
        return NAMES
    end
    local out = {}
    for k, v in pairs(NAMES) do
        out[k] = v
    end
    for _, key in ipairs({ "strip_prefixes", "side_affixes", "finger_skip", "leaf_markers", "twist_markers" }) do
        out[key] = joined(extra[key], NAMES[key])
    end
    out.anchors = {}
    for role, spec in pairs(NAMES.anchors) do
        local more = extra.anchors and extra.anchors[role]
        out.anchors[role] = { tokens = joined(more and more.tokens, spec.tokens), side = spec.side, required = spec.required }
    end
    out.finger_tokens = {}
    for finger, tokens in pairs(NAMES.finger_tokens) do
        out.finger_tokens[finger] = joined(extra.finger_tokens and extra.finger_tokens[finger], tokens)
    end
    return out
end

-- The rig is looked for when it is added, and again after a reload, which reaps the handles this
-- script spawned.
app:add_systems(First, {
    Query[{ added = { "avatar/rig" } }],
    Commands,
}, function(added, commands)
    for _, e in ipairs(added:iter()) do
        commands:entity(e:id()):insert({ ["avatar/rig/settle"] = SETTLE })
    end
end):in_set("avatar/rig/look")

-- Each scene spawned on the model is a skeleton to find again, with a whole budget. Assets download on
-- demand and can be switched out, so a scene may arrive after discovery gave up, replace the one a
-- rig was found on, or come with another model named.
app:add_observer(On[SceneInstanceReady], {
    Query[{ with = { "animation/model", "ChildOf" } }],
    Query[{ with = { "avatar/rig" } }],
    Commands,
}, function(event, models, carriers, commands)
    local model = models:iter_many({ event.entity })[1]
    local e = model and carriers:iter_many({ model:get("ChildOf") })[1]
    if e then
        commands:entity(e:id()):insert({ ["avatar/rig/settle"] = SETTLE })
    end
end)

-- A bounded retry, so it polls. A skinned model's bones arrive over many frames after its scene
-- says it is ready, so the rig waits for the count of the model's descendants to hold for three
-- tries. The tree is rebuilt from the depth-first walk and each node's count of children.
app:add_systems(Update, {
    Query[{
        with = { "avatar/rig", Mut["avatar/rig/settle"], "Children" },
        optional = { "avatar/rig/bones", "avatar/rig/names" },
    }],
    Query[{ with = { "animation/model" }, optional = { "Children" } }],
    Query[{
        with = { "Transform" },
        optional = { "Name", "Children", "SkinnedMesh" },
    }],
    Commands,
}, function(carriers, models, nodes, commands)
    for _, e in ipairs(carriers:iter_mut()) do
        local settle = e:get_mut("avatar/rig/settle")
        settle.frames_left = settle.frames_left - 1
        local model = models:iter_many(e:get("Children"))[1]
        local list = model and nodes:iter_descendants_depth_first(model:id()) or {}
        local rows = nodes:iter_many(list)
        local count = #rows == #list and #rows or -1
        if count > 1 and count == settle.last_count then
            settle.stable = settle.stable + 1
        else
            settle.last_count, settle.stable = count, 0
        end
        local why, found
        if settle.stable >= 3 then
            -- only the skins' joints are bones: a mesh node may be named like one (`SM_Head`)
            local joints = {}
            for _, row in ipairs(rows) do
                for _, j in ipairs(row:has("SkinnedMesh") and row:get("SkinnedMesh").joints or {}) do
                    joints[#joints + 1] = j
                end
            end
            local tree = {}
            local open = { { left = #(model:get("Children") or {}) } }
            for k, row in ipairs(rows) do
                while open[#open].left == 0 do
                    table.remove(open)
                end
                local top = open[#open]
                top.left = top.left - 1
                local name = row:get("Name")
                local t = row:get("Transform")
                local up = top.at and tree[top.at]
                local joint = false
                for _, j in ipairs(joints) do
                    if j == row:id() then
                        joint = true
                        break
                    end
                end
                tree[k] = {
                    name = name and name.name,
                    joint = joint,
                    parent = top.at,
                    children = {},
                    t = t,
                    ws = (up and up.ws or 1) * math.abs(t.scale.y),
                }
                if up then
                    up.children[#up.children + 1] = k
                end
                local n = #(row:get("Children") or {})
                if n > 0 then
                    open[#open + 1] = { at = k, left = n }
                end
            end
            local rig, missing, handles = Discover.build(tree, with_names(e:get("avatar/rig/names")))
            if rig then
                local was = e:get("avatar/rig")
                rig.ready = true
                rig.revision = (was and was.revision or 0) + 1
                for _, old in ipairs(e:get("avatar/rig/bones") or {}) do
                    commands:entity(old):try_despawn()
                end
                for _, h in ipairs(handles) do
                    h.link.entity = rows[h.index]:id()
                    local spawned = {
                        ["avatar/rig/bone"] = h.link,
                        ["avatar/rig/of"] = { entity = e:id() },
                        ["core/net/sync"] = false,
                    }
                    if h.part then
                        spawned[h.part] = h.data
                    end
                    commands:spawn(spawned)
                end
                commands:entity(e:id()):insert({ ["avatar/rig"] = {
                    ready = true, revision = rig.revision, measure = rig.measure, unmapped = rig.unmapped,
                } })
                commands:entity(e:id()):remove("avatar/rig/settle")
                found = true
                print(string.format("[avatar/rig] found on %s: %d bones in a chain of %d, %d handles, unmapped [%s]",
                    e:id(), #rig.chain, #rows, #handles, table.concat(rig.unmapped, ",")))
            else
                why = "missing " .. table.concat(missing, ", ")
            end
        end
        if settle.frames_left <= 0 and not found then
            why = why or (model and "the skeleton never settled" or "no model")
            commands:entity(e:id()):insert({ ["avatar/rig"] = { ready = false, error = why } })
            commands:entity(e:id()):remove("avatar/rig/settle")
            print(string.format("[avatar/rig] none on %s: %s", e:id(), why))
        end
    end
end):in_set("avatar/rig/discover")

-- `avatar/rig` taken off a body that stays: its handles go. A despawned body takes its handles
-- by `linked_spawn`.
app:add_systems(First, {
    Query[{ removed = { "avatar/rig" }, optional = { "avatar/rig/bones" } }],
    Commands,
}, function(removed, commands)
    for _, e in ipairs(removed:iter()) do
        for _, handle in ipairs(e:get("avatar/rig/bones") or {}) do
            commands:entity(handle):try_despawn()
        end
    end
end):in_set("avatar/rig/removed")

return {
    relationships = {
        ["avatar/rig/bone"] = { target = "avatar/rig/handles", linked_spawn = true },
        ["avatar/rig/of"] = { target = "avatar/rig/bones", linked_spawn = true },
    },
}
