-- A VR player's body, driven by the headset and controllers on every client that sees it: the head,
-- spine and legs here, the hands through `avatar`. The server adds `vr/avatar` and carries the pose;
-- each client poses the model. The tuning is here, for both sides: the server's value is what
-- crosses, and a value is whole. The arms' and the fades' tuning is `avatar`'s.
--
-- vr/avatar = {
--     hide_head = <collapse the own head while it is tracked>,
--     weights = { head, torso } = <how much tracking holds the head and the torso, at most>,
--     send_rate = <poses sent a second, at most>,
--     ease = <how fast another client's pose follows, per second>,
--     max_reach = <metres from the root a tracked point may be>,
--     stale_after = <seconds without a pose before it counts as stale>,
--     curl_deadzone = <how far a trigger or grip goes before a finger curls>,
--     legs = {
--         step_distance = <metres a planted foot may be from under the hips before it steps>,
--         step_angle = <radians the body may turn from a foot before it steps>,
--         step_time = <seconds a step takes>,
--         step_height = <metres a step lifts the foot at its middle>,
--         crouch_at = <how low the hips go, as a share of their standing height, before a crouch>,
--         knee_out = <metres outward of straight ahead each knee points>,
--     }, lengths in the model's own metres, scaled with it
-- }
--
-- vr/avatar/pose = {
--     h = { p, r }, cl = { p, r }, cr = { p, r },
--     by = <the body's yaw>,
--     fl = { <thumb to pinky curl, 0 to 1> }, fr = { ... },
--     conf = { h, l, r },
-- }

return {
    defaults = {
        ["vr/avatar"] = {
            hide_head = true,
            weights = { head = 1, torso = 1 },
            send_rate = 20,
            ease = 12,
            max_reach = 3,
            stale_after = 0.35,
            curl_deadzone = 0.06,
            legs = {
                step_distance = 0.25,
                step_angle = math.rad(40),
                step_time = 0.2,
                step_height = 0.06,
                crouch_at = 0.7,
                knee_out = 0.1,
            },
        },
    },
}
