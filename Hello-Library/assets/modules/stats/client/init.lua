-- The owner's prediction of its own stats. `stats` reaches only its owner, so every player here
-- with `stats` is this client's own. Its current values (`stats/now`) are worked out every frame
-- from a base and this client's own rates (`stats/rates`, written by each stat's shared half from
-- what this client knows first), so a sprint drains at once with no round trip.
--
-- The base moves two ways. New entries from the server replace it: a difference from what this
-- client showed, under `snap`, eases away over `ease` seconds; a larger one snaps. A change of
-- this client's own rates re-bases on what it shows now, so a new rate counts only from then.
--
-- stats/predicted = {
--     at = <this client's time of the base>,
--     base = { [<name>] = { value, min, max, initial_max } },
--     rates = <the rates in force since `at`>,
--     offset = { [<name>] = { value, max } },
--     entries = <the server's entries last taken>,
-- }                                                        this client only
-- stats/now = { [<name>] = { value, max } }                this client only

local Time = require("bevy::time::Time")
local integrate = require("modules/stats/shared/integrate.lua")

--- Whether two sets of entries hold the same stats with the same numbers.
local function same_entries(a, b)
    for name, x in pairs(a) do
        local y = b[name]
        if y == nil or x.value ~= y.value or x.max ~= y.max or x.min ~= y.min or x.initial_max ~= y.initial_max then
            return false
        end
    end
    for name in pairs(b) do
        if a[name] == nil then return false end
    end
    return true
end

app:add_systems(Update, {
    Res[Time],
    Query[{
        with = { "stats" },
        optional = { "stats/rates", Mut["stats/predicted"], Mut["stats/now"] },
    }],
    Query[{ changed = { "stats" } }],
    Query[{ changed = { "stats/rates" } }],
    Commands,
}, function(time, players, arrived, retimed, commands)
    local now = time:elapsed_secs()
    for _, e in ipairs(players:iter_mut()) do
        local s = e:get("stats")
        local rates = e:get("stats/rates") or {}
        local had = e:has("stats/predicted") and e:get("stats/predicted") or nil

        -- What this client shows now, from the base it had.
        local shown = {}
        if had ~= nil then
            local dt = now - had.at
            local left = math.max(0, 1 - dt / s.ease)
            for name, entry in pairs(had.base) do
                local value, max = integrate(entry, had.rates[name], dt)
                local o = had.offset[name]
                if o ~= nil then
                    max = math.min(math.max(max + o.max * left, entry.min), entry.initial_max)
                    value = math.min(math.max(value + o.value * left, entry.min), max)
                end
                shown[name] = { value = value, max = max, min = entry.min, initial_max = entry.initial_max }
            end
        end

        -- New entries are ones that differ from those last taken: a reload of this file sees every
        -- `stats` as changed, and re-basing on the same old entries would throw the prediction away.
        local predicted = had
        if had == nil or (arrived:contains(e:id()) and not same_entries(s.of or {}, had.entries or {})) then
            local offset = {}
            for name, entry in pairs(s.of or {}) do
                local old = shown[name]
                if old ~= nil then
                    local dv, dm = old.value - entry.value, old.max - entry.max
                    if math.abs(dv) < s.snap and math.abs(dm) < s.snap then
                        offset[name] = { value = dv, max = dm }
                    end
                end
            end
            predicted = { at = now, base = s.of or {}, rates = rates, offset = offset, entries = s.of or {} }
        elseif retimed:contains(e:id()) then
            predicted = { at = now, base = shown, rates = rates, offset = {}, entries = had.entries }
        end

        if had == nil then
            commands:entity(e:id()):insert({ ["stats/predicted"] = predicted })
        elseif predicted ~= had then
            e:get_mut("stats/predicted"):set_if_neq(predicted)
        end

        local out = {}
        if predicted == had then
            for name, stat in pairs(shown) do out[name] = { value = stat.value, max = stat.max } end
        else
            for name, entry in pairs(predicted.base) do
                local o = predicted.offset[name]
                out[name] = {
                    value = entry.value + (o and o.value or 0),
                    max = entry.max + (o and o.max or 0),
                }
            end
        end
        if e:has("stats/now") then
            e:get_mut("stats/now"):set_if_neq(out)
        else
            commands:entity(e:id()):insert({ ["stats/now"] = out })
        end
    end
end):in_set("stats/now")

