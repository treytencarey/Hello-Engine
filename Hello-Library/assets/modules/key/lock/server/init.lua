-- A lock: open while every need is met at once. It finds its keys itself, by name; nothing points
-- at it. An anyone-need `{ name, n }` is met while at least `n` holders of `name` (any entry of their
-- `key`) are in the world. A user-need is met once the player pressing the lock (`interact/pressed`) holds the
-- name, itself or an entity below it (a carried item), and stays met: it joins `key/lock/given`. The
-- lock opens nothing itself: its kinds do (`key/lock/clip`), or a game's door reads `key/lock/open`.
-- It never changes a holder's `key`. Server only.
--
-- event key/used = { entity = <the holder>, lock, name, source }   a consumed key given: the entry
--                                                                   that held it (`key[source]`), whose
--                                                                   own mod uses it up

local On = require("bevy::ecs::prelude::On")

local function listed(list, x)
    for _, y in ipairs(list or {}) do
        if y == x then return true end
    end
    return false
end

-- A holder's sources, in order, so "the first entry naming it" is the same each time.
local function sources(h)
    local out = {}
    for source in pairs(h:get("key")) do out[#out + 1] = source end
    table.sort(out)
    return out
end

-- The union of a holder's entries: { [<name>] = <the first source naming it> }.
local function names(h)
    local key, out = h:get("key"), {}
    for _, source in ipairs(sources(h)) do
        for _, name in ipairs(key[source]) do
            if out[name] == nil then out[name] = source end
        end
    end
    return out
end

-- How many holders hold each name; a holder naming one in several entries counts once.
local function counted(holders)
    local count = {}
    for _, h in ipairs(holders:iter()) do
        for name in pairs(names(h)) do count[name] = (count[name] or 0) + 1 end
    end
    return count
end

-- The first need, in order, that is not met: an anyone-need short of holders, a user-need not given.
local function first_missing(cfg, given, count)
    for _, need in ipairs(cfg.needs or {}) do
        local met
        if need.by == "user" then
            met = listed(given, need.name)
        else
            met = (count[need.name] or 0) >= (need.n or 1)
        end
        if not met then return need end
    end
end

local function has_user_need(cfg)
    for _, need in ipairs(cfg.needs or {}) do
        if need.by == "user" then return true end
    end
    return false
end

local function words(cfg, need)
    return string.format((cfg.words or {}).need or "Needs %s", need.label or need.name)
end

-- Open or closed, from every need now; a latch stays open once open. A lock with no user-need
-- writes its words into its target's `locked` while closed, so a press is refused with them; one
-- with a user-need writes none, so the press reaches it.
app:add_systems(Update, {
    Query[{ with = { "key/lock" }, optional = { "key/lock/given", "key/lock/open", "interact/target" } }],
    Query[{ with = { "key" } }],
    Commands,
}, function(locks, holders, commands)
    local count = counted(holders)
    for _, lock in ipairs(locks:iter()) do
        local cfg = lock:get("key/lock")
        local missing = first_missing(cfg, lock:has("key/lock/given") and lock:get("key/lock/given") or {}, count)
        local open = missing == nil or (cfg.hold == "latch" and lock:has("key/lock/open"))
        if open and not lock:has("key/lock/open") then
            commands:entity(lock:id()):insert({ ["key/lock/open"] = {} })
        elseif not open and lock:has("key/lock/open") then
            commands:entity(lock:id()):remove("key/lock/open")
        end
        if lock:has("interact/target") and not has_user_need(cfg) then
            local text = not open and words(cfg, missing) or nil
            if (lock:get("interact/target").locked or {})["key/lock"] ~= text then
                commands:entity(lock:id()):entry("interact/target"):and_modify(function(t)
                    t.locked = t.locked or {}
                    t.locked["key/lock"] = text
                end)
            end
        end
    end
end):in_set("key/lock/open"):run_if({
    Query[{
        ["or"] = {
            added = { "interact/target" },
            changed = { "key", "key/lock", "key/lock/given" }, -- added counts as changed
            removed = { "key" },
        },
    }],
}, function(touched)
    return not touched:is_empty()
end)

-- A press on a lock with a user-need: each such need not given yet, held by the presser or an entity
-- below it, is given and stays; a consumed one is said used, for its holder's mod to use it up. A
-- press that gives nothing while a user-need is missing puts the words on the presser's HUD, where it
-- has one.
app:add_observer(On["interact/pressed"], {
    Query[{ with = { "key/lock" }, optional = { "key/lock/given" } }],
    Query[{ with = { "key" } }],
    Query[{ with = { Mut["hud/message"] } }],
    Commands,
}, function(event, locks, holders, messages, commands)
    local lock = locks:iter_many({ event.entity })[1]
    if lock == nil or not has_user_need(lock:get("key/lock")) then return end
    local cfg = lock:get("key/lock")
    local given = {}
    for _, name in ipairs(lock:has("key/lock/given") and lock:get("key/lock/given") or {}) do given[#given + 1] = name end
    local mine = holders:iter_many({ event.by })
    for _, h in ipairs(holders:iter_many(holders:iter_descendants(event.by))) do mine[#mine + 1] = h end
    local gave = false
    for _, need in ipairs(cfg.needs or {}) do
        if need.by == "user" and not listed(given, need.name) then
            for _, h in ipairs(mine) do
                local source = names(h)[need.name]
                if source ~= nil then
                    given[#given + 1] = need.name
                    gave = true
                    if need.consume then
                        commands:trigger("key/used", { entity = h:id(), lock = lock:id(), name = need.name, source = source })
                    end
                    break
                end
            end
        end
    end
    if gave then
        commands:entity(lock:id()):insert({ ["key/lock/given"] = given })
        return
    end
    local missing = first_missing(cfg, given, counted(holders))
    local hud = messages:iter_many_mut({ event.by })[1]
    if missing ~= nil and hud ~= nil then
        local m = hud:get_mut("hud/message")
        m.text = words(cfg, missing)
        m.n = (m.n or 0) + 1
    end
end)

-- A replicated lock (one with a `core/net/sync` table) syncs its config, what was given and whether
-- it is open, from the server. A map's node is each side's own copy of the map, and has none.
app:add_systems(First, {
    Query[{
        ["or"] = { added = { "key/lock" }, changed = { "core/net/sync" } },
        with = { "key/lock", "core/net/sync" },
    }],
    Commands,
}, function(locks, commands)
    for _, lock in ipairs(locks:iter()) do
        local sync = lock:get("core/net/sync")
        if type(sync) == "table" and (sync["key/lock"] == nil or sync["key/lock/given"] == nil or sync["key/lock/open"] == nil) then
            commands:entity(lock:id()):entry("core/net/sync"):and_modify(function(s)
                if type(s) == "table" then
                    for _, name in ipairs({ "key/lock", "key/lock/given", "key/lock/open" }) do
                        s[name] = s[name] or { authority = "server" }
                    end
                end
            end)
        end
    end
end):in_set("key/lock/sync")

-- `key/lock` taken off an entity that stays: its word in the target's `locked` and its sync entries
-- go (what was given and whether it is open go with `key/lock`, as the registry takes a mod's own
-- components with it).
app:add_systems(First, {
    Query[{ removed = { "key/lock" } }],
    Query[{ with = { "Transform" }, optional = { "interact/target", "core/net/sync" } }],
    Commands,
}, function(removed, locks, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do gone[#gone + 1] = e:id() end
    for _, lock in ipairs(locks:iter_many(gone)) do
        if lock:has("interact/target") and (lock:get("interact/target").locked or {})["key/lock"] ~= nil then
            commands:entity(lock:id()):entry("interact/target"):and_modify(function(t)
                if t.locked then t.locked["key/lock"] = nil end
            end)
        end
        if type(lock:get("core/net/sync")) == "table" then
            commands:entity(lock:id()):entry("core/net/sync"):and_modify(function(s)
                if type(s) == "table" then
                    s["key/lock"], s["key/lock/given"], s["key/lock/open"] = nil, nil, nil
                end
            end)
        end
    end
end):in_set("key/lock/removed")
