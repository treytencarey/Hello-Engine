-- The animation root a lock's clip moves, for both of key/lock/clip's halves: the target (`target`,
-- by `Name` under the lock's own root, or the lock's node), itself or its nearest ancestor with an
-- AnimationPlayer (Bevy's glTF loader puts the player on the animation's root). `named` holds the
-- entities with `Name`, `players` those with an AnimationPlayer; the root comes back as a `players`
-- item, or nil.
local M = {}

local function target_of(lock, cfg, named)
    if cfg.target == "" then return lock:id() end
    local root = named:root_ancestor(lock:id())
    for _, n in ipairs(named:iter()) do
        if n:get("Name").name == cfg.target and named:root_ancestor(n:id()) == root then return n:id() end
    end
end

function M.of(lock, cfg, named, players)
    local at = target_of(lock, cfg, named)
    if at == nil then return nil end
    return players:iter_many({ at })[1] or players:iter_many(players:iter_ancestors(at))[1]
end

return M
