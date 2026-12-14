-- A part's bones for one frame of the solve, and the turns the parts share. Functions on plain
-- values, for `avatar`'s and `vr/avatar`'s part mods.
--
-- The parts run between the clip's sampling and Bevy's propagation, so a bone's `GlobalTransform` is
-- last frame's. `TransformHelper` composes a world from the local transforms with an earlier
-- system's writes in it, but not the asking system's own: so a part asks it only for the world its
-- bones hang from as the system starts, and composes each bone below one it wrote from that write.
-- Scale is taken as uniform, as a calibration grows a body.

local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")

local Skeleton = {}

local function compose(a, b)
    return {
        translation = Vec3.add(a.translation, Quat.mul_vec3(a.rotation, Vec3.mul(a.scale, b.translation))),
        rotation = Quat.mul_quat(a.rotation, b.rotation),
        scale = Vec3.mul(a.scale, b.scale),
    }
end

local function inverse(a)
    local rotation = Quat.inverse(a.rotation)
    local scale = Vec3.div(Vec3.splat(1), a.scale)
    return {
        translation = Vec3.mul(Vec3.mul(scale, Quat.mul_vec3(rotation, a.translation)), Vec3.splat(-1)),
        rotation = rotation,
        scale = scale,
    }
end

--- `TransformHelper.compute_global_transform`'s answer as `{ translation, rotation, scale }`.
function Skeleton.global(g)
    local m = g.matrix3
    return {
        translation = g.translation,
        -- glam's `look_to_lh` answers the inverse of the rotation whose axes these are
        rotation = Quat.inverse(Quat.look_to_lh(Vec3.normalize(m.z_axis), Vec3.normalize(m.y_axis))),
        scale = { x = Vec3.length(m.x_axis), y = Vec3.length(m.y_axis), z = Vec3.length(m.z_axis) },
    }
end

--- `bones[i] = { entity, parent = <its `ChildOf`>, up = <the place in `bones` of the nearest bone
--- above it, nil for none>, own = <its own copy of its Transform> }`, a bone after the one above it.
--- `start(entity)` answers an entity's world as the system started. A bone is written by changing its
--- `own`; `s.changed[i]` marks the ones to write back.
function Skeleton.new(bones, start)
    for _, b in ipairs(bones) do
        b.direct = b.up ~= nil and bones[b.up].entity == b.parent
        if not b.direct then
            b.above = start(b.parent)
            if b.up then
                -- what lies between the bone above and this one's parent, which nothing here writes
                b.between = compose(inverse(start(bones[b.up].entity)), b.above)
            end
        end
    end
    return { bones = bones, world = {}, changed = {} }
end

local function parent_world(s, i)
    local b = s.bones[i]
    if b.up == nil then
        return b.above
    end
    if b.direct then
        return Skeleton.world(s, b.up)
    end
    return compose(Skeleton.world(s, b.up), b.between)
end

function Skeleton.world(s, i)
    local w = s.world[i]
    if w == nil then
        w = compose(parent_world(s, i), s.bones[i].own)
        s.world[i] = w
    end
    return w
end

-- A bone below `i` comes after it, and the bone above it was looked at first.
local function forget(s, i)
    s.world[i] = nil
    s.changed[i] = true
    for j = i + 1, #s.bones do
        local up = s.bones[j].up
        if s.world[j] and up and s.world[up] == nil then
            s.world[j] = nil
        end
    end
end

--- Rotation only, as a bone's translation is the rig's proportions. Nothing is marked when the
--- rotation is already there: a write is a change.
function Skeleton.set_world_rot(s, i, rotation)
    Skeleton.set_local_rot(s, i, Quat.normalize(Quat.mul_quat(Quat.inverse(parent_world(s, i).rotation), rotation)))
end

function Skeleton.set_local_rot(s, i, rotation)
    local own = s.bones[i].own
    if Quat.abs_diff_eq(own.rotation, rotation, 1e-5) then
        return
    end
    own.rotation = rotation
    forget(s, i)
end

--- The hips' place, the one bone tracking moves.
function Skeleton.set_world_pos(s, i, translation)
    local up = parent_world(s, i)
    local here = Vec3.div(Quat.mul_vec3(Quat.inverse(up.rotation), Vec3.sub(translation, up.translation)), up.scale)
    local own = s.bones[i].own
    if Vec3.distance(own.translation, here) < 1e-5 then
        return
    end
    own.translation = here
    forget(s, i)
end

function Skeleton.set_scale(s, i, scale)
    local v = { x = scale, y = scale, z = scale }
    local own = s.bones[i].own
    if Vec3.distance(own.scale, v) < 1e-6 then
        return
    end
    own.scale = v
    forget(s, i)
end

--- The world rotation that points `bone`'s own `dir` along `target` (a unit vector), from `current`.
--- The correction goes on the left, in world space: on the right it would turn about the bone's own
--- axes, which looks right only while the parent is unturned.
function Skeleton.aim(bone, current, target)
    if bone.dir == nil then
        return current
    end
    local now = Vec3.normalize(Quat.mul_vec3(current, bone.dir))
    return Quat.normalize(Quat.mul_quat(Quat.from_rotation_arc(now, target), current))
end

--- As `aim`, then rolled about `target` so that `bone_ref` (in the bone's space) lines up with
--- `target_ref` as near as the aim allows.
function Skeleton.aim_with_roll(bone, current, target, bone_ref, target_ref)
    local aimed = Skeleton.aim(bone, current, target)
    local have = Vec3.reject_from_normalized(Quat.mul_vec3(aimed, bone_ref), target)
    local want = Vec3.reject_from_normalized(target_ref, target)
    if Vec3.length_squared(have) < 1e-8 or Vec3.length_squared(want) < 1e-8 then
        return aimed
    end
    local roll = Quat.from_rotation_arc(Vec3.normalize(have), Vec3.normalize(want))
    return Quat.normalize(Quat.mul_quat(roll, aimed))
end

--- `q` brought toward no rotation, to at most `max` radians.
function Skeleton.clamp_angle(q, max)
    local angle = Quat.angle_between({ x = 0, y = 0, z = 0, w = 1 }, q)
    if angle <= max then
        return q
    end
    return Quat.slerp({ x = 0, y = 0, z = 0, w = 1 }, q, max / angle)
end

--- A pose target (`{ p, r }` in the body's space) in the world, by the body's `Transform`.
function Skeleton.placed(root, t)
    return {
        p = Vec3.add(root.translation, Quat.mul_vec3(root.rotation, Vec3.mul(root.scale, t.p))),
        r = Quat.normalize(Quat.mul_quat(root.rotation, t.r)),
    }
end

--- The body's frame in the tracking convention (-Z forward), for directions such as an elbow's pole,
--- never to give a bone an absolute rotation: `{ rotation, forward, right, up }`.
function Skeleton.facing(root, yaw)
    local body = Quat.normalize(Quat.mul_quat(root.rotation, Quat.from_rotation_y(yaw)))
    return {
        rotation = body,
        forward = Quat.mul_vec3(body, { x = 0, y = 0, z = -1 }),
        right = Quat.mul_vec3(body, { x = 1, y = 0, z = 0 }),
        up = { x = 0, y = 1, z = 0 },
    }
end

function Skeleton.wrap(a)
    return (a + math.pi) % (2 * math.pi) - math.pi
end

return Skeleton
