-- A player's stats, generically: the server holds them. Each stat is a sub-mod
-- (`stats/health`) that registers its entry here and removes it when it goes; `stats` knows no
-- stat by name. A stat moves two ways, both data: rates over time, which each sub-mod writes on
-- both sides into `stats/rates`, and instant changes, which anything writes into
-- `stats/change` and this half applies. The entries are written again (re-based) only when
-- something changed them or every `rebase` seconds, so they cross to the owner rarely; between
-- writes, each side works out the current values from the entries and the rates.
--
-- stats = {
--     rebase = <seconds between re-bases while nothing else writes>,
--     snap = <the owner's prediction snaps to the server past this difference, else eases>,
--     ease = <seconds an eased difference takes to go>,
--     of = { [<name>] = { value, min, max, initial_max } },
-- }                                                       synced to the owner
-- stats/rates = { [<name>] = { value = { [<source>] = <per second> }, max = { ... } } }
--                                                         each side's own, never synced
-- stats/change = { [<key>] = { stat, delta?, max_delta?, value_set?, max_set? } }
--                                                         server; emptied when applied
-- stats/now = { [<name>] = { value, max } }               each side's current values, never synced
-- stats/base = { at = <the server's time of the entries>, rates = <the rates in force since> }
--                                                         server

local Time = require("bevy::time::Time")
local integrate = require("modules/stats/shared/integrate.lua")

-- Only where there is no base yet: a reload of this file sees every carrier as added, and its
-- base (the time of the entries and the rates in force since) must carry on. It goes with
-- `stats` (the registry takes a mod's own parts off with it), so a new `stats` starts afresh.
app:add_systems(First, {
    Res[Time],
    Query[{ added = { "stats" }, without = { "stats/base" } }],
    Commands,
}, function(time, players, commands)
    for _, e in ipairs(players:iter()) do
        commands:entity(e:id()):insert({ ["stats/base"] = { at = time:elapsed_secs(), rates = {} } })
    end
end):in_set("stats/init")

-- The current values every frame, and a re-base when the entries or rates were written by
-- another mod, a change is waiting, or `rebase` seconds have passed. The time since the last
-- re-base runs under the rates that were in force then, so a new rate counts only from its
-- write. A change applies after them, max first, then the value, each clamped. A change naming
-- no entry is dropped.
app:add_systems(Update, {
    Res[Time],
    Query[{
        with = { Mut["stats"], Mut["stats/base"] },
        optional = { "stats/rates", Mut["stats/change"], Mut["stats/now"] },
    }],
    Query[{ ["or"] = { changed = { "stats", "stats/rates" } }, with = { "stats" } }],
    Commands,
}, function(time, players, touched, commands)
    local now = time:elapsed_secs()
    for _, e in ipairs(players:iter_mut()) do
        local s = e:get("stats")
        local entries = s.of or {}
        local rates = e:get("stats/rates") or {}
        local pending = e:has("stats/change") and e:get("stats/change") or {}
        local base = e:get("stats/base")
        local dt = now - base.at
        local current = {}
        for name, entry in pairs(entries) do
            local value, max = integrate(entry, base.rates[name], dt)
            current[name] = { value = value, max = max, min = entry.min, initial_max = entry.initial_max }
        end

        if next(pending) ~= nil or touched:contains(e:id()) or dt >= s.rebase then
            for _, c in pairs(pending) do
                local stat = current[c.stat]
                if stat ~= nil then
                    if c.max_set ~= nil then stat.max = c.max_set end
                    stat.max = math.min(math.max(stat.max + (c.max_delta or 0), stat.min), stat.initial_max)
                    if c.value_set ~= nil then stat.value = c.value_set end
                    stat.value = math.min(math.max(stat.value + (c.delta or 0), stat.min), stat.max)
                end
            end
            -- A field written with the value it holds marks nothing changed, so a still stat sends nothing.
            local of = e:get_mut("stats").of
            for name, stat in pairs(current) do
                of[name].value = stat.value
                of[name].max = stat.max
            end
            e:get_mut("stats/base"):set_if_neq({ at = now, rates = rates })
            if next(pending) ~= nil then e:get_mut("stats/change"):set_if_neq({}) end
        end

        local out = {}
        for name, stat in pairs(current) do out[name] = { value = stat.value, max = stat.max } end
        if e:has("stats/now") then
            e:get_mut("stats/now"):set_if_neq(out)
        else
            commands:entity(e:id()):insert({ ["stats/now"] = out })
        end
    end
end):in_set("stats/now")

return {
    ["core/net/sync"] = {
        authority = "server",
        target = "owner",
    },
}
