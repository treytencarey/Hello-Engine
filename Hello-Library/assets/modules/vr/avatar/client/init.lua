-- The client half: this client's own player turns its headset and controllers into a pose in the
-- body's own space, and sends it; another client's player eases toward the pose that arrives. Once a
-- pose says the body is tracked, `vr/avatar/rig` finds the bones of the model `animation` draws.
--
-- vr/avatar/rig: added here on the first tracked pose, and taken off with `vr/avatar`; the rig mod
-- finds the skeleton and links its bones
--
-- vr/avatar/solver = {
--     w_head, w_arm_l, w_arm_r, w_legs = <how much tracking holds each part, fading in and out>,
--     posed = <whether the parts pose the body this frame: its rig found, its pose there, and within
--         `detail.body` of a camera and seen, or this client's own>,
--     size = <the model's scale in the world times its calibration, this frame>,
--     floor = <the height of the model's origin in the world, this frame>,
--     revision = <the rig these were kept for>,
-- }: read by the part mods, which pose the body after this
--
-- vr/avatar/spine, vr/avatar/legs, vr/avatar/arms, vr/avatar/fingers: the part mods, added with the
--     rig when the body has none, so a game's own tuning stays, and taken off with `vr/avatar`
--
-- vr/avatar/pose/live = <a pose, as `vr/avatar/pose`, every frame, for this client's own body>
--
-- vr/avatar/pose/sent = {
--     at = <when a send was last weighed>,
--     pose = <the last pose sent>,
--     seen = <when the last headset pose arrived>,
-- }

local Skeleton = require("modules/vr/avatar/shared/skeleton.lua")
local AnimationSystems = require("bevy::app::AnimationSystems")
local bevy = require("bevy::prelude")
local Quat = require("bevy::math::Quat")
local Time = require("bevy::time::Time")
local TransformSystems = require("bevy::transform::TransformSystems")
local Vec3 = require("bevy::math::Vec3")
local VrInputRaw = require("hello::vr_messages::VrInputRaw")
local VrPoseInput = require("hello::vr_messages::VrPoseInput")

-- The part mods, in the order they pose a body.
local PARTS = { "vr/avatar/spine", "vr/avatar/legs", "vr/avatar/arms", "vr/avatar/fingers" }

local function mine(own, e)
    return e:has("core/net/owner") and own:contains(e:get("core/net/owner"))
end

-- How far a part's tracking moves its weight toward `target` this frame: lost and found tracking
-- ramp, so a controller blinking out does not snap its arm across the body.
local function fade(current, target, dt, fade_times)
    local time = target > current and fade_times.in_time or fade_times.out_time
    if target > current then
        return math.min(target, current + dt / time)
    end
    return math.max(target, current - dt / time)
end

-- Tracked holds fully; stale, the last pose, holds at less.
local function confidence(conf)
    return conf == 2 and 1 or conf == 1 and 0.65 or 0
end

local function wrap(a)
    return (a + math.pi) % (2 * math.pi) - math.pi
end

local function rounded(v, places)
    local m = 10 ^ places
    return math.floor(v * m + 0.5) / m
end

-- Polls: the pose follows the headset every frame. It is taken against the body's Transform as it
-- stands for this frame's solve (physics has run, in `FixedUpdate`; just before the solve), so
-- walking and turning move the whole body, not the hands. The pose
-- crosses quantized to a millimetre and a thousandth, and only when that changes, so a still player
-- sends nothing; a pose leaves only once its sync has come from the server, as one written before
-- that is never sent. The index finger follows the trigger, the last three the grip, the thumb
-- between: a Touch controller tells nothing finer.
app:add_systems(PostUpdate, {
    Res[Time],
    bevy.MessageReader[VrPoseInput],
    bevy.MessageReader[VrInputRaw],
    Query[{
        with = { "vr/avatar", "vr/input/pose", "Transform", "core/net/sync" },
        optional = { "vr/avatar/pose/live", "vr/avatar/pose/sent", "vr/avatar/spine" },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(time, poses, raws, players, own, commands)
    local now = time:elapsed_secs()
    local arrived = #poses:read() > 0
    local raw = raws:read()
    raw = raw[#raw]
    for _, n in ipairs(own:iter()) do
        for _, e in ipairs(players:iter_many(n:get("core/net/owns"))) do
            local avatar = e:get("vr/avatar")
            local world = e:get("vr/input/pose")
            local root = e:get("Transform")
            local last = e:get("vr/avatar/pose/live")
            local sent = e:get("vr/avatar/pose/sent") or { at = now - 1, seen = now }
            local seen = arrived and now or sent.seen
            local conf = (now - seen) <= avatar.stale_after and 2 or 1

            local undo = Quat.inverse(root.rotation)
            local scale = root.scale
            local head = Quat.mul_quat(undo, world.hmd_rotation)
            -- The body keeps its yaw while the head turns on the neck, and is dragged round only past
            -- the neck's reach: a body facing the headset outright turns at every glance, and its head
            -- never turns at all. A new pose starts facing the head.
            local head_yaw = Quat.to_euler(head, "YXZ")[1]
            local by = last and last.by or head_yaw
            local gap = wrap(head_yaw - by)
            local spine = e:get("vr/avatar/spine")
            local reach = spine and spine.neck_yaw or math.pi
            if gap > reach then
                by = wrap(head_yaw - reach)
            elseif gap < -reach then
                by = wrap(head_yaw + reach)
            end
            local live = {
                h = {
                    p = Vec3.div(Quat.mul_vec3(undo, Vec3.sub(world.hmd_position, root.translation)), scale),
                    r = head,
                },
                cl = {
                    p = Vec3.div(Quat.mul_vec3(undo, Vec3.sub(world.left_position, root.translation)), scale),
                    r = Quat.mul_quat(undo, world.left_rotation),
                },
                cr = {
                    p = Vec3.div(Quat.mul_vec3(undo, Vec3.sub(world.right_position, root.translation)), scale),
                    r = Quat.mul_quat(undo, world.right_rotation),
                },
                by = by,
                fl = last and last.fl or { 0, 0, 0, 0, 0 },
                fr = last and last.fr or { 0, 0, 0, 0, 0 },
                conf = { h = conf, l = conf, r = conf },
            }
            if raw ~= nil then
                local zone = avatar.curl_deadzone
                local lt = math.max(0, math.min(1, (raw.left_trigger - zone) / (1 - zone)))
                local lg = math.max(0, math.min(1, (raw.left_grip - zone) / (1 - zone)))
                local rt = math.max(0, math.min(1, (raw.right_trigger - zone) / (1 - zone)))
                local rg = math.max(0, math.min(1, (raw.right_grip - zone) / (1 - zone)))
                live.fl = { (lt + lg) / 2, lt, lg, lg, lg }
                live.fr = { (rt + rg) / 2, rt, rg, rg, rg }
            end
            commands:entity(e:id()):insert({ ["vr/avatar/pose/live"] = live })

            local next_sent = { at = sent.at, pose = sent.pose, seen = seen }
            if e:get("core/net/sync")["vr/avatar/pose"] ~= nil and now - sent.at >= 1 / avatar.send_rate then
                next_sent.at = now
                local wire = { by = rounded(live.by, 3), fl = {}, fr = {}, conf = live.conf }
                local differs = sent.pose == nil or wire.by ~= sent.pose.by
                    or conf ~= sent.pose.conf.h
                for _, key in ipairs({ "h", "cl", "cr" }) do
                    local t = live[key]
                    wire[key] = {
                        p = { x = rounded(t.p.x, 3), y = rounded(t.p.y, 3), z = rounded(t.p.z, 3) },
                        r = { x = rounded(t.r.x, 3), y = rounded(t.r.y, 3), z = rounded(t.r.z, 3), w = rounded(t.r.w, 3) },
                    }
                    local was = sent.pose and sent.pose[key]
                    differs = differs or wire[key].p.x ~= was.p.x or wire[key].p.y ~= was.p.y
                        or wire[key].p.z ~= was.p.z or wire[key].r.x ~= was.r.x or wire[key].r.y ~= was.r.y
                        or wire[key].r.z ~= was.r.z or wire[key].r.w ~= was.r.w
                end
                for i = 1, 5 do
                    wire.fl[i] = rounded(live.fl[i], 2)
                    wire.fr[i] = rounded(live.fr[i], 2)
                    differs = differs or wire.fl[i] ~= sent.pose.fl[i] or wire.fr[i] ~= sent.pose.fr[i]
                end
                if differs then
                    next_sent.pose = wire
                    commands:entity(e:id()):insert({ ["vr/avatar/pose"] = wire })
                end
            end
            commands:entity(e:id()):insert({ ["vr/avatar/pose/sent"] = next_sent })
        end
    end
end):in_set("vr/avatar/pose/write"):after(AnimationSystems):before("vr/avatar/solve")

-- Another client's avatar: incoming poses land in the `core/net/sync/vr/avatar/pose` shadow, which
-- this client then eases toward.
app:add_systems(First, {
    Query[{
        added = { "vr/avatar/pose" },
        without = { "core/net/sync/vr/avatar/pose" },
        optional = { "core/net/owner" },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(others, own, commands)
    for _, e in ipairs(others:iter()) do
        if not mine(own, e) then
            commands:entity(e:id()):insert({ ["core/net/sync/vr/avatar/pose"] = e:get("vr/avatar/pose") })
        end
    end
end):in_set("vr/avatar/pose/shadow")

-- Follows, so it polls. A rotation goes by `slerp`, which takes the short way and stays a rotation;
-- the body's yaw takes the short way round too.
app:add_systems(Update, {
    Res[Time],
    Query[{
        with = { "vr/avatar", "core/net/sync/vr/avatar/pose", Mut["vr/avatar/pose"] },
        optional = { "core/net/owner" },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
}, function(time, others, own)
    local dt = time:delta_secs()
    for _, e in ipairs(others:iter_mut()) do
        if mine(own, e) then goto next_other end
        local want = e:get("core/net/sync/vr/avatar/pose")
        local t = math.min(1, e:get("vr/avatar").ease * dt)
        local pose = e:get_mut("vr/avatar/pose")
        for _, key in ipairs({ "h", "cl", "cr" }) do
            pose[key] = {
                p = Vec3.lerp(pose[key].p, want[key].p, t),
                r = Quat.slerp(pose[key].r, want[key].r, t),
            }
        end
        local turn = (want.by - pose.by + math.pi) % (2 * math.pi) - math.pi
        pose.by = pose.by + turn * t
        for i = 1, 5 do
            pose.fl[i] = pose.fl[i] + (want.fl[i] - pose.fl[i]) * t
            pose.fr[i] = pose.fr[i] + (want.fr[i] - pose.fr[i]) * t
        end
        pose.conf = want.conf
        ::next_other::
    end
end):in_set("vr/avatar/pose/ease")

-- A desktop player's avatar pays for no rig: the rig comes with the first tracked pose.
app:add_systems(First, {
    Query[{
        ["or"] = {
            changed = { "vr/avatar/pose", "vr/avatar/pose/live" },
        },
        with = { "vr/avatar" },
        optional = { "vr/avatar/pose", "vr/avatar/pose/live", "vr/avatar/rig", "vr/avatar/spine", "vr/avatar/legs",
            "vr/avatar/arms", "vr/avatar/fingers", "lod" },
    }],
    Commands,
}, function(posed, commands)
    for _, e in ipairs(posed:iter()) do
        local pose = e:get("vr/avatar/pose/live") or e:get("vr/avatar/pose")
        local conf = pose.conf or {}
        local tracked = (conf.h or 0) > 0 or (conf.l or 0) > 0 or (conf.r or 0) > 0
        if tracked and not e:has("vr/avatar/rig") then
            commands:entity(e:id()):insert({
                ["vr/avatar/rig"] = {},
                ["vr/avatar/solver"] = {},
            })
        end
        -- a game may have set a part's own tuning on the body already
        for _, part in ipairs(PARTS) do
            if tracked and not e:has(part) then
                commands:entity(e:id()):insert({ [part] = {} })
            end
        end
        -- like a required component, it stays when `vr/avatar` goes: another mod may read it
        if tracked and not e:has("lod") then
            commands:entity(e:id()):insert({ lod = {} })
        end
    end
end):in_set("vr/avatar/attach")

-- `vr/avatar` taken off a player that stays: its rig goes, a calibrated body goes back to the
-- model's own size, and a crouch it started ends. The registry takes the rest.
app:add_systems(First, {
    Query[{ removed = { "vr/avatar" }, optional = { "vr/avatar/rig", "vr/avatar/rig/bones", "animation/action" } }],
    Query[{ with = { "vr/avatar/rig/bone" } }],
    Query[{ with = { Mut["Transform"] } }],
    Commands,
}, function(removed, handles, nodes, commands)
    for _, e in ipairs(removed:iter()) do
        local carrier = commands:get_entity(e:id())
        if carrier == nil then goto next_carrier end
        local action = e:get("animation/action")
        if action and action.state == "crouch" then
            carrier:remove("animation/action")
        end
        for _, h in ipairs(handles:iter_many(e:get("vr/avatar/rig/bones") or {})) do
            local link = h:get("vr/avatar/rig/bone")
            local top = link.role == "Top" and nodes:iter_many_mut({ link.entity })[1]
            if top then
                local t = top:get_mut("Transform")
                t.translation, t.scale = link.rest_p, link.rest_scale
            end
        end
        if e:has("vr/avatar/rig") then
            carrier:try_remove("vr/avatar/rig")
        end
        for _, part in ipairs(PARTS) do
            carrier:try_remove(part)
        end
        ::next_carrier::
    end
end):in_set("vr/avatar/removed")

-- Motion, so it polls: the clip rewrites every bone each frame. After the clip has sampled this
-- frame's pose and before the parts: how much tracking holds each part, the body's size and floor,
-- and a calibration's growth, which every part reads; and whether the parts pose the body at all. A
-- body whose model is being looked at again plays the clip until its rig is found anew.
app:add_systems(PostUpdate, {
    Res[Time],
    Query[{
        with = { "vr/avatar", "vr/avatar/rig", Mut["vr/avatar/solver"], "Transform", "Children" },
        without = { "vr/avatar/rig/settle" },
        optional = { "vr/avatar/pose", "vr/avatar/pose/live", "core/net/owner", "animation/playing", "vr/avatar/calibration",
            "animation", "animation/action", "lod/view", "vr/avatar/rig/bones" },
    }],
    Query[{ with = { "animation/model", "Transform" } }],
    -- the top and the spine's handles: the top is grown, the hips' height says when to crouch
    Query[{
        with = { "vr/avatar/rig/bone" },
        without = { "vr/avatar/rig/arm", "vr/avatar/rig/leg", "vr/avatar/rig/finger" },
        optional = { "vr/avatar/rig/spine" },
    }],
    Query[{
        with = { Mut["Transform"] },
        without = { "vr/avatar", "animation/model" },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(time, carriers, models, handles, nodes, own, commands)
    local dt = time:delta_secs()
    for _, e in ipairs(carriers:iter_mut()) do
        local memo = e:get_mut("vr/avatar/solver")
        local rig = e:get("vr/avatar/rig")
        local pose = e:get("vr/avatar/pose/live") or e:get("vr/avatar/pose")
        local model = models:iter_many(e:get("Children"))[1]
        local avatar = e:get("vr/avatar")
        -- another player's body only within `detail.body` of a camera and seen last frame (`lod`);
        -- farther or out of view, the clip alone
        local view = e:get("lod/view")
        local far = view and not mine(own, e) and (view.distance > avatar.detail.body or not view.seen)
        if not rig.ready or pose == nil or pose.h == nil or model == nil or far then
            if memo.posed ~= false then
                memo.posed = false
            end
            goto next_carrier
        end
        do
            local top, hips
            for _, h in ipairs(handles:iter_many(e:get("vr/avatar/rig/bones") or {})) do
                local link = h:get("vr/avatar/rig/bone")
                if link.role == "Top" then
                    top = link
                elseif link.role == "Hips" then
                    hips = h:get("vr/avatar/rig/spine")
                end
            end
            if top == nil or hips == nil then
                memo.posed = false
                goto next_carrier
            end
            local root, placed = e:get("Transform"), model:get("Transform")

            if memo.revision ~= rig.revision then
                memo.revision = rig.revision
                memo.w_head, memo.w_arm_l, memo.w_arm_r, memo.w_legs = 0, 0, 0, 0
            end
            local conf = pose.conf
            memo.w_head = fade(memo.w_head, confidence(conf.h) * avatar.weights.head, dt, avatar.fade)
            memo.w_arm_l = fade(memo.w_arm_l, confidence(conf.l) * avatar.weights.arms, dt, avatar.fade)
            memo.w_arm_r = fade(memo.w_arm_r, confidence(conf.r) * avatar.weights.arms, dt, avatar.fade)
            -- the legs stand while the clip would: walking, jumping and falling are its own
            local playing = e:get("animation/playing")
            local standing = playing == nil or playing.state == "idle"
            memo.w_legs = fade(memo.w_legs or 0, standing and confidence(conf.h) or 0, dt, avatar.fade)

            -- A calibrated player's body grows to its height, about the floor, on every client: the top
            -- node grown about the model's origin. Every length the rig measured is the model's own, so
            -- the parts work at the model's scale in the world times that.
            local calibration = e:get("vr/avatar/calibration")
            local grow = calibration and calibration.scale or 1
            local node = nodes:iter_many_mut({ top.entity })[1]
            if node then
                local scale = Vec3.mul(top.rest_scale, Vec3.splat(grow))
                local translation = Vec3.mul(top.rest_p, Vec3.splat(grow))
                local t = node:get("Transform")
                if Vec3.distance(t.scale, scale) > 1e-7 or Vec3.distance(t.translation, translation) > 1e-6 then
                    local w = node:get_mut("Transform")
                    w.scale, w.translation = scale, translation
                end
            end
            local base_y = root.translation.y + Quat.mul_vec3(root.rotation, Vec3.mul(root.scale, placed.translation)).y
            local size = root.scale.y * placed.scale.y * grow
            memo.posed, memo.size, memo.floor = true, size, base_y

            -- A head lowered past `crouch_at` of standing plays the model's crouch, when it has one:
            -- decided by the client moving the body, which every copy plays through `animation/playing`.
            -- Without one the knees keep bending. This writes `animation/action` only when none is
            -- there, and takes off only its own.
            local clips = e:has("animation") and e:get("animation").clips
            if clips and clips.crouch and mine(own, e) then
                local action = e:get("animation/action")
                local ours = action ~= nil and action.state == "crouch"
                local head = Skeleton.placed(root, pose.h)
                local share = (head.p.y - rig.measure.spine_len * size - base_y) / (hips.height * size)
                local line = avatar.legs.crouch_at + (ours and 0.05 or 0)
                local crouch = memo.w_head > 0.5 and share < line
                if crouch and action == nil then
                    commands:entity(e:id()):insert({ ["animation/action"] = { state = "crouch", speed = 1 } })
                elseif ours and not crouch then
                    commands:entity(e:id()):remove("animation/action")
                end
            end
        end
        ::next_carrier::
    end
end):in_set("vr/avatar/solve"):after("vr/avatar/pose/write"):after(AnimationSystems):before(TransformSystems.Propagate)
