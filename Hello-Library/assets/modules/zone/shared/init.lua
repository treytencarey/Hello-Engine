-- zone's shared half: its defaults, on both sides, so a zone a client holds (each side's own copy
-- of a map's node) is whole too. Who is inside is decided on the server (`server/`).
--
-- zone = {
--     shape = "box" | "sphere" | "cone",
--     size = { x, y, z },          -- a box's full size, in the node's axes, before its scale
--     radius = <metres>,           -- a sphere's
--     range = <metres>, angle = <radians>,   -- a cone's, its apex at the node, along -Z
--     sight = false,               -- true: only players it can see from its node
-- }
-- zone/inside = { <player>, ... }

return {
    defaults = {
        zone = {
            shape = "box",
            size = { x = 4, y = 3, z = 4 },
            radius = 2,
            range = 10,
            angle = math.rad(30),
            sight = false,
        },
    },
}
