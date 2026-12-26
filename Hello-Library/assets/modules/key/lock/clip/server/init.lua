-- key/lock/clip's server half: a kind of `key/lock`, authored beside it on a node. A clip that plays
-- forward while the lock is open and backward while it is closed: a door, a lift, a plate sinking.
--
-- It readies the clip: the node the clip moves (`target`, by `Name` under the lock's own root, or the
-- lock's node) has an animation root, itself or its nearest ancestor with an AnimationPlayer (Bevy's
-- glTF loader puts the player on the animation's root). A root with no `animation/clip` is given
-- `animation/clip = { clips = { [clip] = 1 } }` and marked `key/lock/clip/gave`; a root whose
-- `animation/clip` is its own is never given or taken, and is driven when its clips list the clip
-- (or `clip` is ""). It writes only `animation/clip.speed`: `speed` while open, `-speed`
-- while closed, so `animation/clip` publishes the node by `Name` and every client plays it. A root
-- whose player arrives late is readied then. Taken off, or the lock gone, a root it gave loses it.

local function listed(list, x)
    for _, y in ipairs(list) do
        if y == x then return true end
    end
    return false
end

-- The node a lock's clip moves.
local function target_of(lock, cfg, named)
    if cfg.target == "" then return lock:id() end
    local root = named:root_ancestor(lock:id())
    for _, n in ipairs(named:iter()) do
        if n:get("Name").name == cfg.target and named:root_ancestor(n:id()) == root then return n:id() end
    end
end

app:add_systems(First, {
    Query[{ with = { "key/lock/clip" }, optional = { "key/lock/open" } }],
    Query[{ with = { "Name" } }],
    Query[{ with = { "AnimationPlayer" }, optional = { "animation/clip", "key/lock/clip/gave" } }],
    Query[{ with = { "key/lock/clip/gave" } }],
    Commands,
}, function(locks, named, players, marked, commands)
    local used = {}
    for _, lock in ipairs(locks:iter()) do
        local cfg = lock:get("key/lock/clip")
        local at = target_of(lock, cfg, named)
        local p = at ~= nil and (players:iter_many({ at })[1] or players:iter_many(players:iter_ancestors(at))[1]) or nil
        if p ~= nil then
            local clip = cfg.clip
            local fast = cfg.speed
            local want = lock:has("key/lock/open") and fast or -fast
            local gave = p:has("key/lock/clip/gave") and p:get("key/lock/clip/gave").lock or nil
            local current = p:has("animation/clip") and p:get("animation/clip") or nil
            if gave == lock:id() then used[#used + 1] = p:id() end
            if current == nil or (gave == lock:id() and clip ~= "" and (current.clips or {})[clip] == nil) then
                if clip ~= "" then
                    commands:entity(p:id()):insert({
                        ["animation/clip"] = { clips = { [clip] = 1 }, speed = want },
                        ["key/lock/clip/gave"] = { lock = lock:id() },
                    })
                end
            elseif gave == lock:id() or (gave == nil and (clip == "" or (current.clips or {})[clip] ~= nil)) then
                -- An equal speed marks nothing changed.
                commands:entity(p:id()):entry("animation/clip"):and_modify(function(c) c.speed = want end)
            end
        end
    end
    for _, r in ipairs(marked:iter()) do
        if not listed(used, r:id()) then
            commands:entity(r:id()):try_remove("animation/clip")
            commands:entity(r:id()):try_remove("key/lock/clip/gave")
        end
    end
end):in_set("key/lock/clip"):run_if({
    Query[{
        ["or"] = {
            added = { "key/lock/open", "AnimationPlayer" },
            changed = { "key/lock/clip" },
            removed = { "key/lock/clip", "key/lock/open" },
        },
    }],
}, function(touched)
    return not touched:is_empty()
end)

