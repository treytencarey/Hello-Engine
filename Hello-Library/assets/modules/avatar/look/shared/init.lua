-- avatar/look's defaults, on both sides: the server's value crosses whole, and a value added on a
-- client is filled the same. `from` and `chain` have none: absent, each client finds them on the
-- model's skeleton (`avatar/shared/head.lua`).
--
-- avatar/look = {
--     from = <the Name of the joint the chain hangs from>,
--     chain = { { joint, share }, ... }: the joints that turn, from the top of the spine to the
--         head, each taking `share` of the turn,
--     yaw_limit = <radians the head turns from the body, at most>,
--     pitch_limit = <radians the head tips up or down, at most>,
--     send_rate = <times a second the owner sends its look, at most>,
--     ease = <how much of the way to an arrived look another client's copy moves each second>,
-- }

return {
    defaults = {
        ["avatar/look"] = {
            yaw_limit = math.rad(55),
            pitch_limit = math.rad(40),
            send_rate = 10,
            ease = 10,
        },
    },
}
