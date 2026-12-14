-- A posable body: the hands a game or a headset asks for, placed by the arms' IK and closed by the
-- fingers, on any client, with or without a headset. `player` adds it to every player; the server's
-- value crosses, and the tuning is here, for both sides, so a value is whole.
--
-- avatar = {
--     max_stretch = <how far past its length an arm may stretch to reach, as a factor>,
--     elbow = { out, back, down, roll, stabilize } = <the computed elbow pole: metres out, back and
--         down from the shoulder, how much the wrist's roll swings it, and how fast it follows, per
--         second>,
--     fade = { in_time, out_time } = <seconds a hand takes to come to a request and to go back to
--         the clip, and a change of the request that wins it to blend>,
--     detail = { body } = <metres from this client's nearest camera (`lod`) within which another
--         player's body is posed; farther, or out of view, the clip plays alone. The fingers' is
--         `avatar/fingers`'s>,
-- }
--
-- avatar/hands = {
--     [<asker>] = {
--         priority = <the higher wins; 0 when absent>,
--         left, right = {
--             p = <the wrist's point, in the body's own space (its Transform undone, scale included)>,
--             r = <the hand's rotation there, a grip pose read through `avatar/arms.grip_axes`>,
--             elbow = <a direction in the body's own space the elbow points toward, in place of the
--                 computed pole>,
--             curl = { <thumb, index, middle, ring, pinky: 0 open to 1 closed> },
--             pose = <the path of a posed model of the body's own skeleton, whose bones below the
--                 hand set each finger segment's rotation; it outranks `curl`>,
--         },
--     },
-- }: standing requests, each asker writing and removing its own key, on each client that wants
--     them; never synced by the library. Per hand, the place (`p` and `r`, and `elbow`) comes from the
--     highest-priority entry giving one, and the fingers (`curl` or `pose`) from the highest giving
--     them; a tie goes to the asker's name in order.
--
-- avatar/solver: the client's, see `client/init.lua`

return {
    defaults = {
        avatar = {
            max_stretch = 1.02,
            elbow = { out = 0.55, back = 0.45, down = 1, roll = 0.5, stabilize = 12 },
            fade = { in_time = 0.25, out_time = 0.4 },
            detail = { body = 40 },
        },
    },
}
