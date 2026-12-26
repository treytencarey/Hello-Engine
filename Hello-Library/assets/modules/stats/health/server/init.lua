-- Health, a stat: registers its entry in `stats` and takes it out when it goes, and marks the
-- player while health is at its floor. It has no rates: health moves only by changes others write
-- (a medkit heals, a respawn refills). Server only: nothing about health needs predicting.
--
-- stats/health = { base = <starting value>, min, max }
-- stats/health/empty = {}: on the player while health is at `min`

app:add_systems(First, {
    Query[{
        ["or"] = { added = { "stats/health", "stats" } },
        with = { "stats/health", "stats" },
    }],
    Commands,
}, function(players, commands)
    for _, e in ipairs(players:iter()) do
        local cfg = e:get("stats/health")
        commands:entity(e:id()):entry("stats"):and_modify(function(s)
            s.of = s.of or {}
            if s.of.health == nil then
                s.of.health = { value = cfg.base, min = cfg.min, max = cfg.max, initial_max = cfg.max }
            end
        end)
    end
end):in_set("stats/health/init")

-- Taken off a player that stays: its entry goes. `stats/health/empty` goes with the mod.
app:add_systems(First, {
    Query[{ removed = { "stats/health" } }],
    Query[{ with = { "stats" } }],
    Commands,
}, function(removed, carriers, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do gone[#gone + 1] = e:id() end
    for _, e in ipairs(carriers:iter_many(gone)) do
        commands:entity(e:id()):entry("stats"):and_modify(function(s)
            if s.of ~= nil then s.of.health = nil end
        end)
    end
end):in_set("stats/health/removed")

app:add_systems(Update, {
    Query[{
        changed = { "stats/now" },
        with = { "stats/health", "stats" },
        optional = { "stats/health/empty" },
    }],
    Commands,
}, function(players, commands)
    for _, e in ipairs(players:iter()) do
        local entry = (e:get("stats").of or {}).health
        local now = e:get("stats/now").health
        if entry ~= nil and now ~= nil then
            local empty = now.value <= entry.min
            if empty and not e:has("stats/health/empty") then
                commands:entity(e:id()):insert({ ["stats/health/empty"] = {} })
            elseif not empty and e:has("stats/health/empty") then
                commands:entity(e:id()):remove("stats/health/empty")
            end
        end
    end
end):in_set("stats/health/empty"):after("stats/now")

return {
    defaults = {
        ["stats/health"] = { base = 100, min = 0, max = 100 },
    },
}
