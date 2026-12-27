-- key/lock/clip's server half: the speed. The clip is readied on each side by the shared half; here
-- only `animation/clip.speed` is written on a root this lock gave its clip, or one whose own clips
-- list it (or `clip` is ""): `speed` while the lock is open, `-speed` while closed, on its edges and
-- when a root's player arrives. `animation/clip` publishes the root's speed and time by `Name`, so
-- every client plays it.

local Root = require("modules/key/lock/clip/shared/root.lua")

app:add_systems(First, {
    Query[{ with = { "key/lock/clip" }, optional = { "key/lock/open" } }],
    Query[{ with = { "Name" } }],
    Query[{ with = { "AnimationPlayer" }, optional = { "animation/clip", "key/lock/clip/gave" } }],
    Commands,
}, function(locks, named, players, commands)
    for _, lock in ipairs(locks:iter()) do
        local cfg = lock:get("key/lock/clip")
        local p = Root.of(lock, cfg, named, players)
        local current = p ~= nil and p:has("animation/clip") and p:get("animation/clip") or nil
        if current ~= nil then
            local gave = p:has("key/lock/clip/gave") and p:get("key/lock/clip/gave").lock or nil
            if gave == lock:id() or (gave == nil and (cfg.clip == "" or (current.clips or {})[cfg.clip] ~= nil)) then
                -- An equal speed marks nothing changed.
                local want = lock:has("key/lock/open") and cfg.speed or -cfg.speed
                commands:entity(p:id()):entry("animation/clip"):and_modify(function(c) c.speed = want end)
            end
        end
    end
end):in_set("key/lock/clip"):after("key/lock/clip/ready"):run_if({
    Query[{
        ["or"] = {
            added = { "key/lock/open", "AnimationPlayer" },
            changed = { "key/lock/clip" },
            removed = { "key/lock/open" },
        },
    }],
}, function(touched)
    return not touched:is_empty()
end)
