-- The legs of a body standing in VR: each foot planted on the body's floor, stepping when the hips
-- leave it behind, and each leg bent by two-bone IK from the hip the spine put down to its foot.
-- Reads its bones through the body's rig handles (`avatar/rig`), its size and floor from `avatar/solver`.
-- Client only, never synced: `vr/avatar` adds it with the first tracked pose and takes it off with
-- itself. The steps' tuning is `vr/avatar.legs`, which crosses from the server.
--
-- A headset tracks no feet, so they are kept here, as world points. A planted foot stays put while
-- the hips sway over it, and steps, one foot at a time, when the head has carried the hips away from
-- it, the body has turned from it, or its leg would overstretch. Walking with the stick, jumping and
-- falling are the clip's: the legs fade to it, and are planted again where it left them once the
-- body stands. Slopes and stairs are not followed: a foot stands on the floor plane under the body.
--
-- vr/avatar/legs = {
--     knee_max = <radians a knee may bend>,
-- }
--
-- vr/avatar/legs/feet = {
--     left, right = { at = <the planted foot's world point, on the floor>, yaw,
--         step = { from, to, from_yaw, to_yaw, t } while it steps },
--     revision = <the rig these were kept for>,
-- }: this mod's own
--
-- vr/avatar/legs/hold = {
--     low = <the lowest the hips may stand, in the world: the knees bent their most>,
--     anchor = <where the hips lean from: over the planted feet; none while the legs are the clip's>,
--     reach = { { from = <the hip joint from the hips, flat, in the world>, foot = <a planted foot's
--         point>, length = <the leg's length>, base = <the height the hips stand at over that foot
--         with the leg flat> } },
--     weight = <how much the legs hold>,
-- }: written each frame before `vr/avatar/spine`, which keeps the hips within it

local AnimationSystems = require("bevy::app::AnimationSystems")
local Ik = require("modules/avatar/shared/ik.lua")
local Quat = require("bevy::math::Quat")
local Skeleton = require("modules/avatar/shared/skeleton.lua")
local Time = require("bevy::time::Time")
local TransformHelper = require("bevy::transform::helper::TransformHelper")
local TransformSystems = require("bevy::transform::TransformSystems")
local Vec3 = require("bevy::math::Vec3")

local SIDES = {
    { name = "Left", key = "left", out = -1 },
    { name = "Right", key = "right", out = 1 },
}

-- A straight knee has no plane to bend in, and flips; the hips stand short of it by this much.
local SLACK = 0.995

-- `v`, flat and in a body facing +Z, turned to face `yaw` and sized into the world.
local function turned(v, yaw, size)
    local c, s = math.cos(yaw), math.sin(yaw)
    return { x = (v.x * c + v.z * s) * size, y = 0, z = (-v.x * s + v.z * c) * size }
end

-- Each side's upper leg, lower leg and foot, each `{ i, link, part }`, when the rig has both legs.
local function sides_of(list)
    local by = {}
    for i, h in ipairs(list) do
        local link = h:get("avatar/rig/bone")
        by[link.role] = { i = i, link = link, part = h:get("avatar/rig/leg") }
    end
    local out = {}
    for _, side in ipairs(SIDES) do
        local upper, lower, foot = by[side.name .. "UpperLeg"], by[side.name .. "LowerLeg"], by[side.name .. "Foot"]
        if not (upper and lower and foot and foot.part.stance) then
            return nil
        end
        out[side.key] = { upper = upper, lower = lower, foot = foot }
    end
    return out, by
end

-- The body's frame for the legs: its floor and size, its yaw, how much the legs hold.
local function context(body, memo, pose)
    local root = body:get("Transform")
    local frame = Skeleton.facing(root, pose.by)
    return {
        floor = memo.floor,
        size = memo.size,
        yaw = math.atan(frame.forward.x, frame.forward.z),
        right = frame.right,
        weight = memo.w_head > 0.001 and memo.w_legs or 0,
        want = Skeleton.placed(root, pose.h).p,
        avatar = body:get("vr/avatar"),
        max_stretch = body:get("avatar").max_stretch,
    }
end

-- The body's size and floor (`avatar/solver`) with the headset's weights (`vr/avatar/solver`).
local function posed(body)
    local shared, memo = body:get("avatar/solver"), body:get("vr/avatar/solver")
    local pose = body:get("vr/avatar/pose/live") or body:get("vr/avatar/pose")
    if shared.posed and pose ~= nil and pose.h ~= nil then
        return { floor = shared.floor, size = shared.size, w_head = memo.w_head or 0, w_legs = memo.w_legs or 0 }, pose
    end
end

-- Before the spine: a foot not yet planted is planted where the clip has it, and the hips are given
-- how low and how high over the feet they may stand (`vr/avatar/legs/hold`).
app:add_systems(PostUpdate, {
    Query[{
        with = { "vr/avatar/legs", "vr/avatar", "avatar", "avatar/rig", "avatar/rig/bones", "avatar/solver", "vr/avatar/solver", "Transform" },
        without = { "avatar/rig/settle" },
        optional = { "vr/avatar/pose", "vr/avatar/pose/live", Mut["vr/avatar/legs/feet"], Mut["vr/avatar/legs/hold"] },
    }],
    Query[{ with = { "avatar/rig/bone", "avatar/rig/leg" } }],
    Query[{ with = { "avatar/rig/bone", "avatar/rig/spine" } }],
    TransformHelper,
    Commands,
}, function(bodies, legs, spines, helper, commands)
    for _, body in ipairs(bodies:iter_mut()) do
        local memo, pose = posed(body)
        if memo == nil then
            goto next_body
        end
        do
            local sides = sides_of(legs:iter_many(body:get("avatar/rig/bones")))
            local hips
            for _, h in ipairs(spines:iter_many(body:get("avatar/rig/bones"))) do
                local link = h:get("avatar/rig/bone")
                if link.role == "Hips" then
                    hips = { link = link, part = h:get("avatar/rig/spine") }
                end
            end
            if sides == nil or hips == nil then
                goto next_body
            end
            local ctx = context(body, memo, pose)
            local tune = body:get("vr/avatar/legs")
            local rig = body:get("avatar/rig")
            local feet = body:get("vr/avatar/legs/feet") and body:get_mut("vr/avatar/legs/feet")
                or { revision = rig.revision }
            if feet.revision ~= rig.revision then
                feet.revision, feet.left, feet.right = rig.revision, nil, nil
            end
            local hold = { reach = {}, weight = ctx.weight }
            local inner = math.pi - tune.knee_max
            for _, side in ipairs(SIDES) do
                local leg = sides[side.key]
                local a, b = leg.upper.link.len, leg.lower.link.len
                local closest = math.sqrt(math.max(0, a * a + b * b - 2 * a * b * math.cos(inner)))
                local low = ctx.floor + ctx.size * (leg.foot.part.height + hips.part.height - leg.upper.part.height + closest)
                hold.low = math.max(hold.low or -math.huge, low)
            end
            if ctx.weight <= 0.001 then
                feet.left, feet.right = nil, nil
            else
                local mid, stance = { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0 }
                for _, side in ipairs(SIDES) do
                    local leg = sides[side.key]
                    local f = feet[side.key]
                    if f == nil then
                        local at = helper:compute_global_transform(leg.foot.link.entity)[1].translation
                        f = { at = { x = at.x, y = 0, z = at.z }, yaw = ctx.yaw }
                        feet[side.key] = f
                    end
                    mid = Vec3.add(mid, Vec3.mul(f.at, Vec3.splat(0.5)))
                    stance = Vec3.add(stance, Vec3.mul(leg.foot.part.stance, Vec3.splat(0.5)))
                end
                local over = Vec3.sub(mid, turned(stance, ctx.yaw, ctx.size))
                local clip = helper:compute_global_transform(hips.link.entity)[1].translation
                hold.anchor = Vec3.lerp(clip, { x = over.x, y = clip.y, z = over.z }, ctx.weight)
                -- Each planted foot holds its hip within the leg's length; a foot in the air steps instead.
                for _, side in ipairs(SIDES) do
                    local leg = sides[side.key]
                    local f = feet[side.key]
                    if f.step == nil and leg.upper.part.from_hips then
                        hold.reach[#hold.reach + 1] = {
                            from = turned(leg.upper.part.from_hips, ctx.yaw, ctx.size),
                            foot = f.at,
                            length = (leg.upper.link.len + leg.lower.link.len) * ctx.size * SLACK,
                            base = ctx.floor + leg.foot.part.height * ctx.size
                                - (leg.upper.part.height - hips.part.height) * ctx.size,
                        }
                    end
                end
            end
            if body:has("vr/avatar/legs/feet") then
                local h = body:get_mut("vr/avatar/legs/hold")
                h.low, h.anchor, h.reach, h.weight = hold.low, hold.anchor, hold.reach, hold.weight
            else
                commands:entity(body:id()):insert({ ["vr/avatar/legs/feet"] = feet, ["vr/avatar/legs/hold"] = hold })
            end
        end
        ::next_body::
    end
end):in_set("vr/avatar/legs/plan"):after("vr/avatar/solve"):after(AnimationSystems)
    :before(TransformSystems.Propagate)

-- The knee points the foot's way and a little outward; the thigh is rolled so the knee folds
-- forward, as a hinge does, and the foot keeps its rest rotation turned to its yaw.
local function bend(s, leg, ankle, yaw, out, ctx)
    local upper, lower, foot = leg.upper.i, leg.lower.i, leg.foot.i
    local U, L = s.bones[upper], s.bones[lower]
    local uw = Skeleton.world(s, upper)
    local hip = uw.translation
    local a, b = U.len * ctx.size, L.len * ctx.size
    local ahead = { x = math.sin(yaw), y = 0, z = math.cos(yaw) }
    local pole = Vec3.add(Vec3.lerp(hip, ankle, 0.5), Vec3.add(Vec3.mul(ahead, Vec3.splat(a + b)),
        Vec3.mul(ctx.right, Vec3.splat(out * ctx.avatar.legs.knee_out * ctx.size))))
    local knee = Ik.elbow(hip, ankle, a, b, pole, ctx.max_stretch)
    local to_knee = Vec3.normalize(Vec3.sub(knee, hip))
    local thigh = U.bend and Skeleton.aim_with_roll(U, uw.rotation, to_knee, U.bend, Vec3.sub(ankle, knee))
        or Skeleton.aim(U, uw.rotation, to_knee)
    Skeleton.set_world_rot(s, upper, Quat.slerp(uw.rotation, thigh, ctx.weight))
    local lw = Skeleton.world(s, lower)
    local from = Quat.mul_quat(Skeleton.world(s, upper).rotation, L.rest_in_upper)
    local shin = Skeleton.aim(L, from, Vec3.normalize(Vec3.sub(ankle, lw.translation)))
    Skeleton.set_world_rot(s, lower, Quat.slerp(lw.rotation, shin, ctx.weight))
    local fw = Skeleton.world(s, foot)
    local planted = Quat.normalize(Quat.mul_quat(Quat.from_rotation_y(yaw), s.bones[foot].rest_facing))
    Skeleton.set_world_rot(s, foot, Quat.slerp(fw.rotation, planted, ctx.weight))
end

-- Motion, so it polls. After the spine: a foot steps if one is due, a step under way moves on, and
-- each leg bends to its foot. A foot's home is under its hip were the hips under the head, facing
-- the body's way.
app:add_systems(PostUpdate, {
    Res[Time],
    Query[{
        with = { "vr/avatar/legs", "vr/avatar", "avatar", "avatar/rig/bones", "avatar/solver", "vr/avatar/solver", "Transform",
            Mut["vr/avatar/legs/feet"] },
        without = { "avatar/rig/settle" },
        optional = { "vr/avatar/pose", "vr/avatar/pose/live" },
    }],
    Query[{ with = { "avatar/rig/bone", "avatar/rig/leg" } }],
    Query[{ with = { Mut["Transform"] }, optional = { "ChildOf" }, without = { "vr/avatar", "animation/model" } }],
    TransformHelper,
}, function(time, bodies, legs, nodes, helper)
    local dt = time:delta_secs()
    local function start(entity)
        return Skeleton.global(helper:compute_global_transform(entity)[1])
    end
    for _, body in ipairs(bodies:iter_mut()) do
        local memo, pose = posed(body)
        local ctx = memo and context(body, memo, pose)
        local planted = body:get("vr/avatar/legs/feet")
        if ctx == nil or ctx.weight <= 0.001 or planted.left == nil or planted.right == nil then
            goto next_body
        end
        do
            local list = legs:iter_many(body:get("avatar/rig/bones"))
            local sides = sides_of(list)
            if sides == nil then
                goto next_body
            end
            local ids, at = {}, {}
            for i, h in ipairs(list) do
                local link = h:get("avatar/rig/bone")
                ids[i], at[link.role] = link.entity, i
            end
            local rows = nodes:iter_many_mut(ids)
            if #rows ~= #list then
                goto next_body
            end
            local bones = {}
            for i, row in ipairs(rows) do
                local t, link, part = row:get("Transform"), list[i]:get("avatar/rig/bone"), list[i]:get("avatar/rig/leg")
                bones[i] = {
                    entity = row:id(),
                    parent = row:get("ChildOf"),
                    up = link.up and at[link.up],
                    own = { translation = t.translation, rotation = t.rotation, scale = t.scale },
                    dir = link.dir,
                    len = link.len,
                    bend = part.bend,
                    rest_in_upper = part.rest_in_upper,
                    rest_facing = part.rest_facing,
                }
            end
            local s = Skeleton.new(bones, start)
            local tune = ctx.avatar.legs
            local feet = body:get_mut("vr/avatar/legs/feet")
            local busy = feet.left.step ~= nil or feet.right.step ~= nil
            local homes, best, farthest = {}, nil, -1
            for _, side in ipairs(SIDES) do
                local leg = sides[side.key]
                local f = feet[side.key]
                local home = Vec3.add({ x = ctx.want.x, y = 0, z = ctx.want.z }, turned(leg.foot.part.stance, ctx.yaw, ctx.size))
                homes[side.key] = home
                local away = Vec3.length(Vec3.sub(home, f.at))
                local reach = (leg.upper.link.len + leg.lower.link.len) * ctx.size
                if away > 2 * reach then
                    -- carried off with the body (a crossing, a teleport): planted again, not walked there
                    feet[side.key] = { at = home, yaw = ctx.yaw }
                elseif not busy then
                    local ankle = { x = f.at.x, y = ctx.floor + leg.foot.part.height * ctx.size, z = f.at.z }
                    local due = away > tune.step_distance * ctx.size
                        or math.abs(Skeleton.wrap(ctx.yaw - f.yaw)) > tune.step_angle
                        or Vec3.distance(Skeleton.world(s, leg.upper.i).translation, ankle) > reach * ctx.max_stretch
                    if due and away > farthest then
                        best, farthest = side, away
                    end
                end
            end
            if best then
                local f = feet[best.key]
                feet[best.key] = {
                    at = f.at,
                    yaw = f.yaw,
                    step = { from = f.at, to = homes[best.key], from_yaw = f.yaw, to_yaw = ctx.yaw, t = 0 },
                }
            end
            for _, side in ipairs(SIDES) do
                local leg = sides[side.key]
                local f = feet[side.key]
                local where, yaw, lift = f.at, f.yaw, 0
                local st = f.step
                if st then
                    local t = math.min(1, st.t + dt / tune.step_time)
                    local eased = t * t * (3 - 2 * t)
                    where = Vec3.lerp(st.from, st.to, eased)
                    yaw = st.from_yaw + Skeleton.wrap(st.to_yaw - st.from_yaw) * eased
                    lift = math.sin(math.pi * t) * tune.step_height * ctx.size
                    if t >= 1 then
                        feet[side.key] = { at = st.to, yaw = st.to_yaw }
                    else
                        feet[side.key] = {
                            at = f.at,
                            yaw = f.yaw,
                            step = { from = st.from, to = st.to, from_yaw = st.from_yaw, to_yaw = st.to_yaw, t = t },
                        }
                    end
                end
                bend(s, leg, { x = where.x, y = ctx.floor + leg.foot.part.height * ctx.size + lift, z = where.z },
                    yaw, side.out, ctx)
            end
            for i in pairs(s.changed) do
                local own = bones[i].own
                local t = rows[i]:get_mut("Transform")
                t.translation, t.rotation, t.scale = own.translation, own.rotation, own.scale
            end
        end
        ::next_body::
    end
end):in_set("vr/avatar/legs"):after("avatar/torso"):after(AnimationSystems)
    :before(TransformSystems.Propagate)

return {
    defaults = {
        ["vr/avatar/legs"] = {
            knee_max = math.rad(150),
        },
    },
}
