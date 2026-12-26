-- Stamina, a stat: the server registers its entry in `stats` and takes it out when it goes. Its
-- rates and the winded mark are the shared half's, on both sides.
--
-- stats/stamina = { base, min, max, drain, regen, crouch_factor, recover }   synced to the owner

app:add_systems(First, {
    Query[{
        ["or"] = { added = { "stats/stamina", "stats" } },
        with = { "stats/stamina", "stats" },
    }],
    Commands,
}, function(players, commands)
    for _, e in ipairs(players:iter()) do
        local cfg = e:get("stats/stamina")
        commands:entity(e:id()):entry("stats"):and_modify(function(s)
            s.of = s.of or {}
            if s.of.stamina == nil then
                s.of.stamina = { value = cfg.base, min = cfg.min, max = cfg.max, initial_max = cfg.max }
            end
        end)
    end
end):in_set("stats/stamina/init")

app:add_systems(First, {
    Query[{ removed = { "stats/stamina" } }],
    Query[{ with = { "stats" } }],
    Commands,
}, function(removed, carriers, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do gone[#gone + 1] = e:id() end
    for _, e in ipairs(carriers:iter_many(gone)) do
        commands:entity(e:id()):entry("stats"):and_modify(function(s)
            if s.of ~= nil then s.of.stamina = nil end
        end)
    end
end):in_set("stats/stamina/removed")

return {
    ["core/net/sync"] = {
        authority = "server",
        target = "owner",
    },
}
