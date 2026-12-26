-- Keys as names on any holder: a player (a role), an item it carries, a player standing on a plate
-- (`zone/key`). Locks find them by name (`key/lock`); nothing points at a lock.
--
-- key = { [<source>] = { "<name>", ... } }   on any holder, server; synced where the holder is
--                                            replicated. One entry per source: the writing mod's
--                                            name, or `<mod>/<entity>` where one mod grants from
--                                            several places (`zone/key/<zone>`). A holder holds the
--                                            union of its entries. Each source writes and removes
--                                            only its own entry:
--                                              entry("key"):or_default():and_modify(function(k)
--                                                  k["<source>"] = { "<name>" }   -- or nil
--                                              end)

return {
    defaults = {
        key = {},
    },
}
