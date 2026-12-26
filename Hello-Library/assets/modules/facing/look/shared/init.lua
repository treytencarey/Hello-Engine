-- facing/look's defaults, on both sides: the server's value crosses whole, and a value added on a
-- client is filled the same.
--
-- facing/look = {
--     threshold = <radians the look may be from the body before a standing body turns>,
--     turn_rate = <radians a second a moving body turns>,
--     standing_turn_rate = <radians a second a standing body turns>,
-- }

return {
    defaults = {
        ["facing/look"] = { threshold = math.rad(55), turn_rate = 10, standing_turn_rate = 4 },
    },
}
