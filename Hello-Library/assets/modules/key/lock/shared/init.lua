-- key/lock's defaults, on both sides. What the lock does is its server half's.
--
-- key/lock = {
--     needs = {                              -- every one met at once
--         { name = "<name>", n = 1,          -- at least n holders of it (an anyone-need)
--           by = "anyone" | "user",          -- anyone: any holder in the world; user: the player who
--                                            --   presses the lock, or an entity below it
--           consume = false,                 -- a user's key, used up as it is given
--           label = <name> },                -- what the words call it
--     },
--     hold = "live" | "latch",
--     words = { need = "Needs %s" },         -- the prompt while closed; the HUD on a refused press
-- }
-- key/lock/given = { "<name>", ... }          user keys put in so far; kept
-- key/lock/open = {}                          while it is open

return {
    defaults = {
        ["key/lock"] = { needs = {}, hold = "live", words = { need = "Needs %s" } },
    },
}
