-- The arms of a posable body: each hand at the place its winning request asks (`avatar/solver`'s
-- `left.place`, `right.place`) by two-bone IK from the shoulder, the clavicle leaning toward a hand
-- out of reach, the elbow toward the request's `elbow` direction or else a pole from the shoulder and
-- the hand alone, and the hand's roll shared along the forearm. Reads its bones through the body's
-- rig handles (`avatar/rig`). Client only, never synced: `avatar` adds it with the rig and takes it
-- off with itself. The elbow's tuning is `avatar.elbow` and `max_stretch`, which cross from the
-- server.
--
-- avatar/arms = {
--     shoulder_max = <radians a clavicle may lean toward a hand out of reach>,
--     twist_share = <how much of the hand's roll about the forearm the forearm takes on a rig with no
--         twist bones there; the wrist takes the rest. Either joint taking all of it wrings the skin
--         like a sweet wrapper. A rig's own twist bones take it by where they sit instead>,
--     grip_axes = { finger, palm } = <a grip pose (a request's `r`, a controller's), in its own space:
--         where the fingers point, and the right palm's outward normal. The bone's side of each comes
--         from the rig, and already flips between hands, so the left uses the same axes>,
-- }
--
-- avatar/arms/poles = {
--     left, right = <last frame's elbow poles, in the world>,
--     revision = <the rig these were kept for>,
-- }: this mod's own

local AnimationSystems = require("bevy::app::AnimationSystems")
local Ik = require("modules/avatar/shared/ik.lua")
local Quat = require("bevy::math::Quat")
local Skeleton = require("modules/avatar/shared/skeleton.lua")
local Time = require("bevy::time::Time")
local TransformHelper = require("bevy::transform::helper::TransformHelper")
local TransformSystems = require("bevy::transform::TransformSystems")
local Vec3 = require("bevy::math::Vec3")

--- Where the elbow wants to be, from the shoulder and the hand alone: down and out from the torso,
--- swinging out as the hand rises (or the forearm passes through the head), and turning with the
--- wrist: palm up tucks it in, palm down lifts it out. `body` is `{ right, forward, up }`.
local function pole_of(shoulder, hand, hand_rot, body, side, cfg)
    local sign = side == "left" and -1 or 1
    local axis = Vec3.normalize_or(Vec3.sub(hand, shoulder), body.forward)
    -- the wrist's roll about the arm, apart from where it points
    local roll = 2 * math.atan(Vec3.dot(Quat.xyz(hand_rot), axis), hand_rot.w)
    local roll_term = math.sin(roll) * cfg.roll
    local lift = math.max(-0.5, math.min(1, (hand.y - shoulder.y) * 2))
    local out = (cfg.out + lift * 0.4 - roll_term * 0.5) * sign
    local back = cfg.back + math.max(0, lift) * 0.25
    local down = cfg.down - math.max(0, lift) * 0.5 + roll_term * 0.3
    return Vec3.add(shoulder, Vec3.add(Vec3.mul(body.right, Vec3.splat(out)),
        Vec3.add(Vec3.mul(body.forward, Vec3.splat(-back)), Vec3.mul(body.up, Vec3.splat(-down)))))
end

local function arm(s, at, ctx, target, side, weight, poles)
    local S = side == "left" and "Left" or "Right"
    local upper, lower, hand = at[S .. "UpperArm"], at[S .. "LowerArm"], at[S .. "Hand"]
    if weight <= 0.001 or upper == nil or lower == nil or hand == nil then
        return
    end
    local U, L, H = s.bones[upper], s.bones[lower], s.bones[hand]
    local tune, avatar, size = ctx.tune, ctx.avatar, ctx.size
    -- The clavicle leans toward a target out of reach, up to its limit: real reach, and the arm
    -- stops looking pinned to the ribs.
    local clavicle = at[S .. "Shoulder"]
    if clavicle then
        local cw = Skeleton.world(s, clavicle)
        local to = Vec3.sub(target.p, cw.translation)
        local reach = (U.len + L.len) * size
        local over = Vec3.length(to) - reach
        if over > 0 then
            local aimed = Skeleton.aim(s.bones[clavicle], cw.rotation, Vec3.normalize(to))
            local limited = Skeleton.clamp_angle(Quat.mul_quat(aimed, Quat.inverse(cw.rotation)),
                math.min(1, over / math.max(reach, 0.01)) * tune.shoulder_max)
            Skeleton.set_world_rot(s, clavicle, Quat.slerp(cw.rotation, Quat.mul_quat(limited, cw.rotation), weight))
        end
    end

    local uw = Skeleton.world(s, upper)
    local shoulder = uw.translation
    -- a request's elbow direction stands in for the computed pole: the triangle takes only its side
    -- of the shoulder-to-hand line
    local pole = target.elbow
        and Vec3.add(shoulder, Quat.mul_vec3(ctx.root.rotation, Vec3.normalize_or(target.elbow, { x = 0, y = -1, z = 0 })))
        or pole_of(shoulder, target.p, target.r, Skeleton.facing(ctx.root, target.by), side, avatar.elbow)
    -- the hint is smoothed, not the elbow, so the arm never lags the hand
    if poles[side] then
        pole = Vec3.lerp(poles[side], pole, math.min(1, avatar.elbow.stabilize * ctx.dt))
    end
    poles[side] = pole
    local elbow = Ik.elbow(shoulder, target.p, U.len * size, L.len * size, pole, avatar.max_stretch)
    -- The upper arm is rolled so the elbow folds toward its front, as a hinge does; aimed alone, it
    -- keeps whatever roll the clip gave it, and the elbow bends sideways through the skin.
    local to_elbow = Vec3.normalize(Vec3.sub(elbow, shoulder))
    local upper_rot = U.bend
        and Skeleton.aim_with_roll(U, uw.rotation, to_elbow, U.bend, Vec3.sub(target.p, elbow))
        or Skeleton.aim(U, uw.rotation, to_elbow)
    Skeleton.set_world_rot(s, upper, Quat.slerp(uw.rotation, upper_rot, weight))
    -- read after the upper arm's write, or the forearm trails it by a frame
    local lw = Skeleton.world(s, lower)
    local axis = Vec3.normalize(Vec3.sub(target.p, lw.translation))
    -- the forearm bent from its rest under the upper arm, about the elbow's hinge alone
    local from = L.rest_in_upper and Quat.mul_quat(Skeleton.world(s, upper).rotation, L.rest_in_upper) or lw.rotation
    local forearm = Skeleton.aim(L, from, axis)

    -- The hand points its own way (toward its middle finger) where the controller's fingers point,
    -- rolled so the palms agree (the rig's `palm`). Only the controller's half is configured, as only
    -- that half is the hardware's convention.
    local resting = H.rest_in_lower and Quat.mul_quat(forearm, H.rest_in_lower) or Skeleton.world(s, hand).rotation
    local finger = Quat.mul_vec3(target.r, tune.grip_axes.finger)
    local solved
    if H.palm then
        solved = Skeleton.aim_with_roll(H, resting, finger, H.palm, Quat.mul_vec3(target.r, tune.grip_axes.palm))
    else
        solved = Skeleton.aim(H, resting, finger)
    end

    -- The hand's roll about the forearm, from where the forearm alone would hold it, is shared out
    -- along the forearm, as a forearm turns along its length.
    local turn = Quat.mul_quat(solved, Quat.inverse(resting))
    local roll = Skeleton.wrap(2 * math.atan(Vec3.dot(Quat.xyz(turn), axis), turn.w))
    local twists = {}
    for k = 1, math.huge do
        local i = at[S .. "LowerArmTwist" .. k]
        if i == nil then break end
        twists[k] = i
    end
    local share = #twists == 0 and tune.twist_share or 0
    forearm = Quat.mul_quat(Quat.from_axis_angle(axis, roll * share), forearm)
    Skeleton.set_world_rot(s, lower, Quat.slerp(lw.rotation, forearm, weight))
    for _, i in ipairs(twists) do
        local tww = Skeleton.world(s, i)
        Skeleton.set_world_rot(s, i, Quat.slerp(tww.rotation,
            Quat.mul_quat(Quat.from_axis_angle(axis, roll * (s.bones[i].along - share)), tww.rotation), weight))
    end
    local hw = Skeleton.world(s, hand)
    Skeleton.set_world_rot(s, hand, Quat.slerp(hw.rotation, solved, weight))
end

-- Motion, so it polls: the clip rewrites every bone each frame. After the torso (`avatar/torso`), which
-- the shoulders hang from, before propagation.
app:add_systems(PostUpdate, {
    Res[Time],
    Query[{
        with = { "avatar/arms", "avatar", "avatar/rig", "avatar/rig/bones", "avatar/solver", "Transform" },
        without = { "avatar/rig/settle" },
        optional = { Mut["avatar/arms/poles"] },
    }],
    Query[{ with = { "avatar/rig/bone", "avatar/rig/arm" } }],
    Query[{ with = { Mut["Transform"] }, optional = { "ChildOf" }, without = { "avatar", "animation/model" } }],
    TransformHelper,
    Commands,
}, function(time, bodies, handles, nodes, helper, commands)
    local dt = time:delta_secs()
    local function start(entity)
        return Skeleton.global(helper:compute_global_transform(entity)[1])
    end
    for _, body in ipairs(bodies:iter_mut()) do
        local memo = body:get("avatar/solver")
        if not memo.posed or ((memo.w_hand_l or 0) <= 0.001 and (memo.w_hand_r or 0) <= 0.001) then
            goto next_body
        end
        do
            local list = handles:iter_many(body:get("avatar/rig/bones"))
            local ids, links, at = {}, {}, {}
            for i, h in ipairs(list) do
                links[i] = h:get("avatar/rig/bone")
                ids[i], at[links[i].role] = links[i].entity, i
            end
            local rows = nodes:iter_many_mut(ids)
            if #rows ~= #list then
                goto next_body
            end
            local bones = {}
            for i, row in ipairs(rows) do
                local t, part = row:get("Transform"), list[i]:get("avatar/rig/arm")
                bones[i] = {
                    entity = row:id(),
                    parent = row:get("ChildOf"),
                    up = links[i].up and at[links[i].up],
                    own = { translation = t.translation, rotation = t.rotation, scale = t.scale },
                    dir = links[i].dir,
                    len = links[i].len,
                    bend = part.bend,
                    rest_in_upper = part.rest_in_upper,
                    rest_in_lower = part.rest_in_lower,
                    palm = part.palm,
                    along = part.along,
                }
            end
            local s = Skeleton.new(bones, start)
            local rig = body:get("avatar/rig")
            local was = body:get("avatar/arms/poles")
            local poles = { revision = rig.revision }
            if was and was.revision == rig.revision then
                poles.left, poles.right = was.left, was.right
            end
            local root = body:get("Transform")
            local ctx = {
                tune = body:get("avatar/arms"),
                avatar = body:get("avatar"),
                size = memo.size,
                root = root,
                dt = dt,
            }
            for _, side in ipairs({ "left", "right" }) do
                local place = memo[side] and memo[side].place
                local weight = memo[side == "left" and "w_hand_l" or "w_hand_r"] or 0
                if place then
                    -- the request's place in the world, its elbow direction kept in the body's space;
                    -- the pole's frame is the request's yaw, or the way the model faces
                    local target = Skeleton.placed(root, place)
                    target.elbow = place.elbow
                    target.by = place.by or rig.measure.look_yaw or 0
                    arm(s, at, ctx, target, side, weight, poles)
                end
            end
            for i in pairs(s.changed) do
                local own = bones[i].own
                local t = rows[i]:get_mut("Transform")
                t.translation, t.rotation, t.scale = own.translation, own.rotation, own.scale
            end
            if was then
                local w = body:get_mut("avatar/arms/poles")
                w.left, w.right, w.revision = poles.left, poles.right, poles.revision
            else
                commands:entity(body:id()):insert({ ["avatar/arms/poles"] = poles })
            end
        end
        ::next_body::
    end
end):in_set("avatar/arms"):after("avatar/solve"):after("avatar/torso"):after(AnimationSystems)
    :before(TransformSystems.Propagate)

return {
    defaults = {
        ["avatar/arms"] = {
            shoulder_max = math.rad(35),
            twist_share = 0.5,
            grip_axes = {
                finger = { x = 0, y = -1, z = 0 },
                palm = { x = 1, y = 0, z = 0 },
            },
        },
    },
}
