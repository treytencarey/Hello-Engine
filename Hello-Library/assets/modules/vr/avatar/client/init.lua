-- The client half: this client's own player turns its headset and controllers into a pose in the
-- body's own space, and sends it; another client's player eases toward the pose that arrives. On
-- every client the pose asks `avatar` for the hands (`avatar/hands["vr/avatar"]`), which brings the
-- rig (`avatar/rig`) and the arms and fingers; the head, spine and legs are this mod's own parts.
--
-- vr/avatar/solver = {
--     w_head, w_legs = <how much tracking holds the head and the legs, fading in and out>,
--     revision = <the rig these were kept for>,
-- }: read by the part mods, which pose the body after this, with `avatar/solver`'s `posed`, `size`
--     and `floor`
--
-- vr/avatar/spine, vr/avatar/legs: the part mods, added with the first tracked pose when the body
--     has none, so a game's own tuning stays, and taken off with `vr/avatar`
--
-- vr/avatar/pose/live = <a pose, as `vr/avatar/pose`, every frame, for this client's own body>
--
-- vr/avatar/pose/sent = {
--     at = <when a send was last weighed>,
--     pose = <the last pose sent>,
--     seen = <when the last headset pose arrived>,
-- }

local Skeleton = require("modules/avatar/shared/skeleton.lua")
local AnimationSystems = require("bevy::app::AnimationSystems")
local bevy = require("bevy::prelude")
local Quat = require("bevy::math::Quat")
local Time = require("bevy::time::Time")
local TransformSystems = require("bevy::transform::TransformSystems")
local Vec3 = require("bevy::math::Vec3")
local VrInputRaw = require("hello::vr_messages::VrInputRaw")
local VrPoseInput = require("hello::vr_messages::VrPoseInput")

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

-- The headset is one asker of `avatar`'s: on every client, once a pose tracks anything, the body's
-- `avatar/hands["vr/avatar"]` places each tracked controller's hand and closes its fingers by its
-- trigger and grip, at priority 10, so a game's request at the default 0 never moves a tracked hand.
-- The pose is already in the body's own space, as a request's place is. `by` gives the arms' poles
-- the body's yaw. A controller lost leaves its hand to other requests, or to the clip.
app:add_systems(PostUpdate, {
    Query[{
        with = { "vr/avatar", "avatar" },
        optional = { "vr/avatar/pose", "vr/avatar/pose/live", Mut["avatar/hands"] },
    }],
    Commands,
}, function(bodies, commands)
    for _, e in ipairs(bodies:iter_mut()) do
        local pose = e:get("vr/avatar/pose/live") or e:get("vr/avatar/pose")
        local conf = pose and pose.conf or {}
        local tracked = (conf.h or 0) > 0 or (conf.l or 0) > 0 or (conf.r or 0) > 0
        local entry
        if tracked then
            entry = { priority = 10, by = pose.by }
            if (conf.l or 0) > 0 and pose.cl then
                entry.left = { p = pose.cl.p, r = pose.cl.r, curl = pose.fl }
            end
            if (conf.r or 0) > 0 and pose.cr then
                entry.right = { p = pose.cr.p, r = pose.cr.r, curl = pose.fr }
            end
        end
        if e:has("avatar/hands") then
            if entry ~= nil or e:get("avatar/hands")["vr/avatar"] ~= nil then
                e:get_mut("avatar/hands")["vr/avatar"] = entry
            end
        elseif entry then
            commands:entity(e:id()):insert({ ["avatar/hands"] = { ["vr/avatar"] = entry } })
        end
    end
end):in_set("vr/avatar/hands"):after("vr/avatar/pose/write"):after(AnimationSystems):before("avatar/solve")

-- The headset's own parts come with the first tracked pose, a part only where the body has none, so a
-- game's own tuning stays. The rig and the arms and fingers are `avatar`'s, which its request brings.
app:add_systems(First, {
    Query[{
        ["or"] = {
            changed = { "vr/avatar/pose", "vr/avatar/pose/live" },
        },
        with = { "vr/avatar" },
        optional = { "vr/avatar/pose", "vr/avatar/pose/live", "vr/avatar/solver", "vr/avatar/spine", "vr/avatar/legs" },
    }],
    Commands,
}, function(posed, commands)
    for _, e in ipairs(posed:iter()) do
        local pose = e:get("vr/avatar/pose/live") or e:get("vr/avatar/pose")
        local conf = pose.conf or {}
        local tracked = (conf.h or 0) > 0 or (conf.l or 0) > 0 or (conf.r or 0) > 0
        if tracked then
            local add = {}
            if not e:has("vr/avatar/solver") then add["vr/avatar/solver"] = {} end
            if not e:has("vr/avatar/spine") then add["vr/avatar/spine"] = {} end
            if not e:has("vr/avatar/legs") then add["vr/avatar/legs"] = {} end
            if next(add) ~= nil then
                commands:entity(e:id()):insert(add)
            end
        end
    end
end):in_set("vr/avatar/attach")

-- `vr/avatar` taken off a player that stays: its request goes, so the hands fade to what others ask
-- or to the clip; a calibrated body goes back to the model's own size; a crouch it started ends; its
-- parts go. The registry takes the rest.
app:add_systems(First, {
    Query[{ removed = { "vr/avatar" }, optional = { "avatar/rig/bones", "animation/action", "avatar/hands" } }],
    Query[{ with = { "avatar/rig/bone" } }],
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
        if e:has("avatar/hands") then
            carrier:entry("avatar/hands"):and_modify(function(hands)
                hands["vr/avatar"] = nil
            end)
        end
        for _, h in ipairs(handles:iter_many(e:get("avatar/rig/bones") or {})) do
            local link = h:get("avatar/rig/bone")
            local top = link.role == "Top" and nodes:iter_many_mut({ link.entity })[1]
            if top then
                local t = top:get_mut("Transform")
                t.translation, t.scale = link.rest_p, link.rest_scale
            end
        end
        carrier:try_remove("vr/avatar/spine")
        carrier:try_remove("vr/avatar/legs")
        ::next_carrier::
    end
end):in_set("vr/avatar/removed")

-- Motion, so it polls: the clip rewrites every bone each frame. Before `avatar` reads the body's
-- size: a calibrated player's body grows to its height, about the floor, on every client, the top
-- node grown about the model's origin. Every length the rig measured is the model's own, so the parts
-- work at the model's scale in the world times that.
app:add_systems(PostUpdate, {
    Query[{
        with = { "vr/avatar", "avatar/rig", "avatar/rig/bones" },
        without = { "avatar/rig/settle" },
        optional = { "vr/avatar/calibration" },
    }],
    Query[{ with = { "avatar/rig/bone" } }],
    Query[{ with = { Mut["Transform"] }, without = { "vr/avatar", "animation/model" } }],
}, function(bodies, handles, nodes)
    for _, e in ipairs(bodies:iter()) do
        if not e:get("avatar/rig").ready then goto next_body end
        do
            local calibration = e:get("vr/avatar/calibration")
            local grow = calibration and calibration.scale or 1
            for _, h in ipairs(handles:iter_many(e:get("avatar/rig/bones"))) do
                local top = h:get("avatar/rig/bone")
                local node = top.role == "Top" and nodes:iter_many_mut({ top.entity })[1]
                if node then
                    local scale = Vec3.mul(top.rest_scale, Vec3.splat(grow))
                    local translation = Vec3.mul(top.rest_p, Vec3.splat(grow))
                    local t = node:get("Transform")
                    if Vec3.distance(t.scale, scale) > 1e-7 or Vec3.distance(t.translation, translation) > 1e-6 then
                        local w = node:get_mut("Transform")
                        w.scale, w.translation = scale, translation
                    end
                end
            end
        end
        ::next_body::
    end
end):in_set("vr/avatar/grow"):after(AnimationSystems):before("avatar/solve")

-- Motion, so it polls. After `avatar`'s solve has said whether the body is posed and found its size
-- and floor, before the headset's parts: how much tracking holds the head and the legs, and the
-- crouch. A body whose model is being looked at again plays the clip until its rig is found anew.
app:add_systems(PostUpdate, {
    Res[Time],
    Query[{
        with = { "vr/avatar", "avatar", "avatar/rig", "avatar/solver", Mut["vr/avatar/solver"], "Transform" },
        without = { "avatar/rig/settle" },
        optional = { "vr/avatar/pose", "vr/avatar/pose/live", "core/net/owner", "animation/playing", "animation",
            "animation/action", "avatar/rig/bones" },
    }],
    -- the spine's handles: the hips' height says when to crouch
    Query[{ with = { "avatar/rig/bone", "avatar/rig/spine" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(time, carriers, handles, own, commands)
    local dt = time:delta_secs()
    for _, e in ipairs(carriers:iter_mut()) do
        local memo = e:get_mut("vr/avatar/solver")
        local body = e:get("avatar/solver")
        local rig = e:get("avatar/rig")
        local pose = e:get("vr/avatar/pose/live") or e:get("vr/avatar/pose")
        if not body.posed or pose == nil or pose.h == nil then
            goto next_carrier
        end
        do
            local hips
            for _, h in ipairs(handles:iter_many(e:get("avatar/rig/bones") or {})) do
                if h:get("avatar/rig/bone").role == "Hips" then
                    hips = h:get("avatar/rig/spine")
                end
            end
            if hips == nil then
                goto next_carrier
            end
            local vr = e:get("vr/avatar")
            local times = e:get("avatar").fade
            if memo.revision ~= rig.revision then
                memo.revision = rig.revision
                memo.w_head, memo.w_legs = 0, 0
            end
            local conf = pose.conf
            memo.w_head = fade(memo.w_head, confidence(conf.h) * vr.weights.head, dt, times)
            -- the legs stand while the clip would: walking, jumping and falling are its own
            local playing = e:get("animation/playing")
            local standing = playing == nil or playing.state == "idle"
            memo.w_legs = fade(memo.w_legs or 0, standing and confidence(conf.h) or 0, dt, times)

            -- A head lowered past `crouch_at` of standing plays the model's crouch, when it has one:
            -- decided by the client moving the body, which every copy plays through `animation/playing`.
            -- Without one the knees keep bending. This writes `animation/action` only when none is
            -- there, and takes off only its own.
            local clips = e:has("animation") and e:get("animation").clips
            if clips and clips.crouch and mine(own, e) then
                local action = e:get("animation/action")
                local ours = action ~= nil and action.state == "crouch"
                local head = Skeleton.placed(e:get("Transform"), pose.h)
                local size, base_y = body.size, body.floor
                local share = (head.p.y - rig.measure.spine_len * size - base_y) / (hips.height * size)
                local line = vr.legs.crouch_at + (ours and 0.05 or 0)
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
end):in_set("vr/avatar/solve"):after("avatar/solve"):after("vr/avatar/pose/write"):after(AnimationSystems)
    :before(TransformSystems.Propagate)
