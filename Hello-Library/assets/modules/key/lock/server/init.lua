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
-- below it, is offered. A kept key is given and stays. A key that is used up is given only by a press
-- that opens the lock, every other need met with what this press gives, and is then said used, for
-- its holder's mod to use it up; on any other press its holder keeps it. A press that gives nothing,
-- or holds a key back, puts the first missing need's words on the presser's HUD, where it has one:
-- counted as if every key offered were given, so they name what the presser lacks (the plate, not the
-- key in its hand).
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

    -- What this press offers: each user-need not given yet, from the first of the presser's holders
    -- that holds it.
    local offered = {}
    for _, need in ipairs(cfg.needs or {}) do
        if need.by == "user" and not listed(given, need.name) then
            for _, h in ipairs(mine) do
                local source = names(h)[need.name]
                if source ~= nil then
                    offered[#offered + 1] = { need = need, holder = h, source = source }
                    break
                end
            end
        end
    end

    -- Would the lock open with all of it given? The same question the open system asks.
    local all = {}
    for _, name in ipairs(given) do all[#all + 1] = name end
    for _, o in ipairs(offered) do all[#all + 1] = o.need.name end
    local missing = first_missing(cfg, all, counted(holders))

    local gave, held = false, false
    for _, o in ipairs(offered) do
        if missing == nil or not o.need.consume then
            given[#given + 1] = o.need.name
            gave = true
            if o.need.consume then
                commands:trigger("key/used", { entity = o.holder:id(), lock = lock:id(), name = o.need.name, source = o.source })
            end
        else
            held = true
        end
    end
    if gave then commands:entity(lock:id()):insert({ ["key/lock/given"] = given }) end
    local hud = messages:iter_many_mut({ event.by })[1]
    if missing ~= nil and (held or not gave) and hud ~= nil then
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

-- A map's lock reaches clients through its record. A map's node is each side's own copy and syncs
-- nothing, so what the server decides about it (open, what was given, the words in its target)
-- is kept in one record per named lock with no sync table of its own:
--
-- key/lock/node = { name, open, given = { "<name>", ... }, words = "<text>" | nil }
--
-- spawned here, synced to every client, `core/script/owner = false` so it outlives a reload of this
-- half; written when the lock's state differs from it, gone when no such lock of that name stands.
-- The client half puts it on its own copy of the node of that name. A replicated lock (one with a
-- `core/net/sync` table) syncs its own components instead and has no record.
local function node_value(lock)
    local t = lock:has("interact/target") and lock:get("interact/target") or nil
    local given = {}
    for _, name in ipairs(lock:has("key/lock/given") and lock:get("key/lock/given") or {}) do given[#given + 1] = name end
    return {
        name = lock:get("Name").name,
        open = lock:has("key/lock/open"),
        given = given,
        words = t and (t.locked or {})["key/lock"] or nil,
    }
end

local function same_node(a, b)
    if a.name ~= b.name or a.open ~= b.open or a.words ~= b.words or #(a.given or {}) ~= #b.given then return false end
    for i, name in ipairs(b.given) do
        if a.given[i] ~= name then return false end
    end
    return true
end

app:add_systems(PostUpdate, {
    Query[{ with = { "key/lock", "Name" }, optional = { "key/lock/given", "key/lock/open", "interact/target", "core/net/sync" } }],
    Query[{ with = { "key/lock/node" } }],
    Commands,
}, function(locks, records, commands)
    local held = {}
    for _, r in ipairs(records:iter()) do held[r:get("key/lock/node").name] = r end
    local standing = {}
    for _, lock in ipairs(locks:iter()) do
        if type(lock:get("core/net/sync")) ~= "table" then
            local value = node_value(lock)
            if not standing[value.name] then
                standing[value.name] = true
                local r = held[value.name]
                if r == nil then
                    commands:spawn({
                        ["key/lock/node"] = value,
                        ["core/net/sync"] = { ["key/lock/node"] = { authority = "server" } },
                        ["core/script/owner"] = false,
                    })
                elseif not same_node(r:get("key/lock/node"), value) then
                    commands:entity(r:id()):insert({ ["key/lock/node"] = value })
                end
            end
        end
    end
    for name, r in pairs(held) do
        if not standing[name] then commands:entity(r:id()):despawn() end
    end
end):in_set("key/lock/node"):run_if({
    Query[{
        ["or"] = {
            added = { "key/lock", "key/lock/open", "Name", "core/net/sync" },
            changed = { "key/lock", "key/lock/given", "interact/target", "Name", "core/net/sync" },
            removed = { "key/lock", "key/lock/open", "Name" },
        },
    }],
}, function(touched)
    return not touched:is_empty()
end)
