-- key/lock/clip's shared half: a kind of `key/lock`, authored beside it on a node. A clip that plays
-- forward while the lock is open and backward while it is closed: a door, a lift, a plate sinking.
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
--
-- It readies the clip, on each side, as a map's node is each side's own copy: a root (`root.lua`)
-- with no `animation/clip` is given `animation/clip = { clips = { [clip] = 1 } }` and marked; a
-- changed `clip` gives the new one; a marked root no lock uses loses both. A root whose
-- `animation/clip` is its own is never given or taken. Given at `speed` while the lock is open and
-- `-speed` while closed. On a client `key/lock/open` is only a copy, put there from the server's
-- record by `key/lock`'s client half and maybe not yet, so `animation/clip`'s client half then puts
-- the server's speed and time on the root from the server's record of it, a late joiner's too.
-- The speed after that is the server half's.
-- A root whose player arrives late is readied then.

local Root = require("modules/key/lock/clip/shared/root.lua")

local function listed(list, x)
    for _, y in ipairs(list) do
        if y == x then return true end
    end
    return false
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
        local p = Root.of(lock, cfg, named, players)
        if p ~= nil then
            local gave = p:has("key/lock/clip/gave") and p:get("key/lock/clip/gave").lock or nil
            local current = p:has("animation/clip") and p:get("animation/clip") or nil
            if gave == lock:id() then used[#used + 1] = p:id() end
            if cfg.clip ~= "" and (current == nil or (gave == lock:id() and (current.clips or {})[cfg.clip] == nil)) then
                commands:entity(p:id()):insert({
                    ["animation/clip"] = { clips = { [cfg.clip] = 1 }, speed = lock:has("key/lock/open") and cfg.speed or -cfg.speed },
                    ["key/lock/clip/gave"] = { lock = lock:id() },
                })
            end
        end
    end
    for _, r in ipairs(marked:iter()) do
        if not listed(used, r:id()) then
            commands:entity(r:id()):try_remove("animation/clip")
            commands:entity(r:id()):try_remove("key/lock/clip/gave")
        end
    end
end):in_set("key/lock/clip/ready"):run_if({
    Query[{
        ["or"] = {
            added = { "AnimationPlayer" },
            changed = { "key/lock/clip" },
            removed = { "key/lock/clip" },
        },
    }],
}, function(touched)
    return not touched:is_empty()
end)

return {
    base = "key/lock",
    defaults = {
        ["key/lock/clip"] = { clip = "", target = "", speed = 1 },
    },
}
