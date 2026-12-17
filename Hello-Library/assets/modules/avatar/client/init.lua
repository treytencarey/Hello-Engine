-- The client half: the first request in `avatar/hands` or `avatar/ragdoll` brings the rig and the
-- parts that pose the body, and each frame the solve picks, per hand, the request that places it and
-- the one that closes its fingers, and fades each hand toward them. A body with no request pays for
-- no rig.
--
-- avatar/rig, avatar/arms, avatar/fingers: added here with the first request, a part only where the
--     body has none, so a game's own tuning stays; taken off with `avatar`. `lod` comes with them and
--     stays, as another mod may read it.
--
-- avatar/solver = {
--     posed = <whether the parts pose the body this frame: its rig found, its model there, and within
--         `detail.body` of a camera and seen, or this client's own>,
--     size = <the model's scale in the world times the growth of its top node, this frame>,
--     floor = <the height of the model's origin in the world, this frame>,
--     w_hand_l, w_hand_r = <how much a place holds each hand, fading toward 1 while a request places
--         it, through `avatar.fade`>,
--     w_fingers_l, w_fingers_r = <how much a request holds each hand's fingers, fading as those do>,
--     left, right = {
--         place = { asker, p, r, elbow, by, from, blend } = <where the hand goes, in the body's own
--             space: the winning request's place, blended from `from` while a new winner takes over;
--             kept while the hand fades back to the clip>,
--         fingers = { asker, curl, pose, from, blend } = <the winning request's fingers, blended from
--             `from` (a `curl` or a `pose`) as the place is>,
--     },
--     revision = <the rig these were kept for>,
-- }: read by the part mods, which pose the body after this

local AnimationSystems = require("bevy::app::AnimationSystems")
local Quat = require("bevy::math::Quat")
local Time = require("bevy::time::Time")
local TransformSystems = require("bevy::transform::TransformSystems")
local Vec3 = require("bevy::math::Vec3")

local function mine(own, e)
    return e:has("core/net/owner") and own:contains(e:get("core/net/owner"))
end

-- How far a weight moves toward `target` this frame.
local function fade(current, target, dt, times)
    if target > current then
        return math.min(target, current + dt / times.in_time)
    end
    return math.max(target, current - dt / times.out_time)
end

-- The askers, the winner first: the higher priority, then the name in order.
local function ranked(hands)
    local keys = {}
    for asker, entry in pairs(hands or {}) do
        if type(entry) == "table" then
            keys[#keys + 1] = asker
        end
    end
    table.sort(keys, function(a, b)
        local pa, pb = hands[a].priority or 0, hands[b].priority or 0
        if pa ~= pb then
            return pa > pb
        end
        return tostring(a) < tostring(b)
    end)
    return keys
end

-- Per hand, the request that places it and the one that closes its fingers.
local function winners(hands, side)
    local place, fingers
    for _, asker in ipairs(ranked(hands)) do
        local entry = hands[asker]
        local hand = entry[side]
        if type(hand) == "table" then
            if place == nil and hand.p ~= nil and hand.r ~= nil then
                place = { asker = asker, p = hand.p, r = hand.r, elbow = hand.elbow, by = entry.by }
            end
            if fingers == nil and (hand.pose ~= nil or hand.curl ~= nil) then
                fingers = { asker = asker, curl = hand.curl, pose = hand.pose }
            end
        end
        if place and fingers then
            break
        end
    end
    return place, fingers
end

-- The hand's place this frame: a new winner, while the hand still holds an old one, blends from
-- where the hand was; the same winner follows its request outright; no winner keeps the last.
local function next_place(was, win, weight, dt, times)
    if win == nil then
        return was
    end
    local from, blend
    if was == nil or weight <= 0.001 then
        from, blend = nil, 1
    elseif was.asker ~= win.asker then
        from, blend = { p = was.p, r = was.r }, 0
    else
        from, blend = was.from, was.blend or 1
    end
    blend = math.min(1, blend + dt / times.in_time)
    local p, r = win.p, win.r
    if from and blend < 1 then
        p = Vec3.lerp(from.p, win.p, blend)
        r = Quat.slerp(from.r, win.r, blend)
    else
        from = nil
    end
    return { asker = win.asker, p = p, r = r, elbow = win.elbow, by = win.by, from = from, blend = blend }
end

local function next_fingers(was, win, weight, dt, times)
    if win == nil then
        return was
    end
    local from, blend
    if was == nil or weight <= 0.001 then
        from, blend = nil, 1
    elseif was.asker ~= win.asker then
        from, blend = { curl = was.curl, pose = was.pose }, 0
    else
        from, blend = was.from, was.blend or 1
    end
    blend = math.min(1, blend + dt / times.in_time)
    if blend >= 1 then
        from = nil
    end
    return { asker = win.asker, curl = win.curl, pose = win.pose, from = from, blend = blend }
end

-- The first request, for the hands or to go limp (`avatar/ragdoll`), brings the rig, the solver and
-- the parts.
app:add_systems(First, {
    Query[{
        ["or"] = {
            changed = { "avatar/hands", "avatar/ragdoll" },
            added = { "avatar" },
        },
        with = { "avatar" },
        optional = { "avatar/hands", "avatar/ragdoll", "avatar/rig", "avatar/arms", "avatar/fingers", "lod" },
    }],
    Commands,
}, function(asking, commands)
    for _, e in ipairs(asking:iter()) do
        if next(e:get("avatar/hands") or {}) == nil and next(e:get("avatar/ragdoll") or {}) == nil then
            goto next_body
        end
        do
            local add = {}
            if not e:has("avatar/rig") then
                add["avatar/rig"] = {}
                add["avatar/solver"] = {}
            end
            -- a game may have set a part's own tuning on the body already
            if not e:has("avatar/arms") then add["avatar/arms"] = {} end
            if not e:has("avatar/fingers") then add["avatar/fingers"] = {} end
            -- like a required component, it stays when `avatar` goes: another mod may read it
            if not e:has("lod") then add.lod = {} end
            if next(add) ~= nil then
                commands:entity(e:id()):insert(add)
            end
        end
        ::next_body::
    end
end):in_set("avatar/attach")

-- `avatar` taken off a body that stays: the rig, the parts and a ragdoll's request go (the ragdoll
-- despawns its bodies as its request leaves). The registry takes the rest.
app:add_systems(First, {
    Query[{ removed = { "avatar" } }],
    Commands,
}, function(removed, commands)
    for _, e in ipairs(removed:iter()) do
        local carrier = commands:get_entity(e:id())
        if carrier ~= nil then
            carrier:try_remove("avatar/rig")
            carrier:try_remove("avatar/arms")
            carrier:try_remove("avatar/fingers")
            carrier:try_remove("avatar/ragdoll")
        end
    end
end):in_set("avatar/removed")

-- Motion, so it polls: the clip rewrites every bone each frame. After the clip has sampled this
-- frame's pose and before the parts: whether they pose the body, its size and floor, and each
-- hand's place, fingers and weights. A body whose model is being looked at again plays the clip
-- until its rig is found anew.
app:add_systems(PostUpdate, {
    Res[Time],
    Query[{
        with = { "avatar", "avatar/rig", Mut["avatar/solver"], "Transform", "Children" },
        without = { "avatar/rig/settle" },
        optional = { "avatar/hands", "core/net/owner", "lod/view", "avatar/rig/bones" },
    }],
    Query[{ with = { "animation/model", "Transform" } }],
    Query[{ with = { "avatar/rig/bone" } }],
    Query[{ with = { "Transform" }, without = { "avatar", "animation/model" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
}, function(time, carriers, models, handles, nodes, own)
    local dt = time:delta_secs()
    for _, e in ipairs(carriers:iter_mut()) do
        local memo = e:get_mut("avatar/solver")
        local rig = e:get("avatar/rig")
        local avatar = e:get("avatar")
        local model = models:iter_many(e:get("Children"))[1]
        -- another player's body only within `detail.body` of a camera and seen last frame (`lod`);
        -- farther or out of view, the clip alone
        local view = e:get("lod/view")
        local far = view and not mine(own, e) and (view.distance > avatar.detail.body or not view.seen)
        if not rig.ready or model == nil or far then
            if memo.posed ~= false then
                memo.posed = false
            end
            goto next_carrier
        end
        do
            local top
            for _, h in ipairs(handles:iter_many(e:get("avatar/rig/bones") or {})) do
                local link = h:get("avatar/rig/bone")
                if link.role == "Top" then
                    top = link
                    break
                end
            end
            if top == nil then
                memo.posed = false
                goto next_carrier
            end
            -- the top node as it stands this frame: grown about the model's origin by whatever grows
            -- the body (a calibration), so every length the rig measured scales with it
            local node = nodes:iter_many({ top.entity })[1]
            local grow = node and node:get("Transform").scale.y / top.rest_scale.y or 1
            local root, placed = e:get("Transform"), model:get("Transform")
            memo.posed = true
            memo.size = root.scale.y * placed.scale.y * grow
            memo.floor = root.translation.y + Quat.mul_vec3(root.rotation, Vec3.mul(root.scale, placed.translation)).y

            if memo.revision ~= rig.revision then
                memo.revision = rig.revision
                memo.w_hand_l, memo.w_hand_r, memo.w_fingers_l, memo.w_fingers_r = 0, 0, 0, 0
                memo.left, memo.right = {}, {}
            end
            local hands = e:get("avatar/hands")
            for _, side in ipairs({ "left", "right" }) do
                local s = side == "left" and "l" or "r"
                local was = memo[side] or {}
                local place, fingers = winners(hands, side)
                local w_hand, w_fingers = memo["w_hand_" .. s] or 0, memo["w_fingers_" .. s] or 0
                local now = {
                    place = next_place(was.place, place, w_hand, dt, avatar.fade),
                    fingers = next_fingers(was.fingers, fingers, w_fingers, dt, avatar.fade),
                }
                w_hand = fade(w_hand, place and 1 or 0, dt, avatar.fade)
                w_fingers = fade(w_fingers, fingers and 1 or 0, dt, avatar.fade)
                -- faded out, the last request is let go
                if w_hand <= 0 then now.place = nil end
                if w_fingers <= 0 then now.fingers = nil end
                memo["w_hand_" .. s], memo["w_fingers_" .. s] = w_hand, w_fingers
                memo[side] = now
            end
        end
        ::next_carrier::
    end
end):in_set("avatar/solve"):after(AnimationSystems):before(TransformSystems.Propagate)
