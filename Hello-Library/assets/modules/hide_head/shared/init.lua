-- hide_head's defaults, on both sides: the server's value crosses whole, and a value added on a
-- client is filled the same. `joint` has none: absent, each head of the model's skeletons is found
-- (`avatar/shared/head.lua`).
--
-- hide_head = {
--     joint = <the Name of the model's joint to shrink, with everything under it>,
--     scale = <what it is shrunk to; not 0, which a skin cannot invert>,
-- }

return {
    defaults = {
        hide_head = { scale = 0.001 },
    },
}
