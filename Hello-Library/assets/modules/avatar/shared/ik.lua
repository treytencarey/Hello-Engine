-- Two-bone IK, for an arm or a leg: functions on plain values, for `avatar`'s and `vr/avatar`'s part mods.
--
-- A two-link chain has a closed form: one acos, no iteration, the same answer for the same input,
-- so an elbow never shivers while the hand is still. The triangle leaves the elbow free to turn
-- about the shoulder-to-wrist line; a pole decides that turn.

local Vec3 = require("bevy::math::Vec3")

local Ik = {}

--- The elbow's place, for a wrist at `target`. The distance stops just short of both a full
--- stretch and a full fold: at either the bend's plane is undefined, and the elbow flips.
function Ik.elbow(shoulder, target, upper, lower, pole, max_stretch)
    local to_target = Vec3.sub(target, shoulder)
    local dist = Vec3.length(to_target)
    local d = math.max(math.abs(upper - lower) + 1e-3, math.min(dist, (upper + lower) * max_stretch - 1e-3))
    local u = dist < 1e-5 and Vec3.normalize_or(Vec3.sub(pole, shoulder), { x = 0, y = 0, z = 1 })
        or Vec3.normalize(to_target)
    local alpha = math.acos(math.max(-1, math.min(1, (upper * upper + d * d - lower * lower) / (2 * upper * d))))
    -- the bend's plane is the pole's side of the line; a pole on the line falls back to any side
    local side = Vec3.reject_from_normalized(Vec3.sub(pole, shoulder), u)
    local v = Vec3.length_squared(side) > 1e-8 and Vec3.normalize(side) or Vec3.any_orthonormal_vector(u)
    return Vec3.add(shoulder, Vec3.add(
        Vec3.mul(u, Vec3.splat(math.cos(alpha) * upper)),
        Vec3.mul(v, Vec3.splat(math.sin(alpha) * upper))))
end

return Ik
