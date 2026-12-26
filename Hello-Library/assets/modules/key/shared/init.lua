-- Keys as names on any holder: a player (a role), an item it carries, a source in the world (a
-- plate held down, a lever pulled). Locks find them by name (`key/lock`); nothing points at a lock.
--
-- key = { names = { "<name>", ... } }       on any holder, server; synced where the holder is replicated

return {
    defaults = {
        key = { names = {} },
    },
}
