-- key/lock/clip's defaults, on both sides. What it does is its server half's.
--
-- key/lock/clip = {
--     clip = "<name>",        -- an animation of the node's scene; "" the clip already on the root (a
--                             --   lever's own)
--     target = "<Name>" | "", -- the node the clip moves, looked for under the lock's own root; "" the
--                             --   lock's node
--     speed = 1,              -- forward at speed while the lock is open, backward at speed while closed
-- }
-- key/lock/clip/gave = { lock = <entity> }   on a clip's animation root: the `animation/clip` there is
--                                            the one this lock gave it

return {
    base = "key/lock",
    defaults = {
        ["key/lock/clip"] = { clip = "", target = "", speed = 1 },
    },
}
