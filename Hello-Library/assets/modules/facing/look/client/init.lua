-- A variant of `facing`: the body faces where its camera looks while it moves (strafing, as
-- `facing/camera` does), and standing it holds still until the look is more than `threshold` from
-- where it faces, then turns to face the look. A glance turns the head (`avatar/look`), not the
-- body, and a look over the shoulder turns the body before the eye can see through it. Standing,
-- the body turns at `standing_turn_rate`, slower than moving's `turn_rate`, so the feet have time to
-- step round. A body's front is +Z and a look's is -Z, hence the half turn.
--
-- facing/look = {
--     threshold = <radians the look may be from the body before a standing body turns>,
--     turn_rate = <radians a second a moving body turns>,
--     standing_turn_rate = <radians a second a standing body turns>,
-- }

local Quat = require("bevy::math::Quat")

app:add_systems(Update, {
    Query[{ with = { "facing/look", Mut["facing"], "Velocity3d", "camera", "Transform" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
}, function(bodies, own)
    for _, n in ipairs(own:iter()) do
        for _, e in ipairs(bodies:iter_many_mut(n:get("core/net/owns"))) do
            local cfg = e:get("facing/look")
            local v = e:get("Velocity3d").linvel
            local f = e:get("facing")
            local look = (e:get("camera").yaw or 0) + math.pi
            local target = f.target
            local moving = v.x * v.x + v.z * v.z > 1e-4
            local front = Quat.mul_vec3(e:get("Transform").rotation, { x = 0, y = 0, z = 1 })
            -- the look's angle from the body's front, the short way round
            local off = (look - math.atan2(front.x, front.z) + math.pi) % (2 * math.pi) - math.pi
            if moving or math.abs(off) > cfg.threshold then
                target = Quat.from_rotation_y(look)
            end
            local rate = moving and cfg.turn_rate or cfg.standing_turn_rate
            -- Standing within the threshold, a turn under way finishes and nothing more is asked.
            if (target ~= nil and (f.target == nil or not Quat.abs_diff_eq(f.target, target, 1e-4)))
                or f.turn_rate ~= rate then
                local m = e:get_mut("facing")
                m.target = target
                m.turn_rate = rate
            end
        end
    end
end):in_set("facing/look"):after("movement/walk"):before("facing")

return {
    base = "facing",
}
