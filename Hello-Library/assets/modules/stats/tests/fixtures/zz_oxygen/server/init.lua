-- A game's own stat, in the shape a project writes one: oxygen, which a player breathes away. The
-- server registers its entry in `stats` and takes it out when it goes; its rate is the shared
-- half's. `stats` is not changed for it.

app:add_systems(First, {
    Query[{
        ["or"] = { added = { "stats/tests/fixtures/zz_oxygen", "stats" } },
        with = { "stats/tests/fixtures/zz_oxygen", "stats" },
    }],
    Commands,
}, function(players, commands)
    for _, e in ipairs(players:iter()) do
        local cfg = e:get("stats/tests/fixtures/zz_oxygen")
        commands:entity(e:id()):entry("stats"):and_modify(function(s)
            s.of = s.of or {}
            if s.of.oxygen == nil then
                s.of.oxygen = { value = cfg.base, min = 0, max = cfg.base, initial_max = cfg.base }
            end
        end)
    end
end):in_set("zz_oxygen/init")

return {
    ["core/net/sync"] = {
        authority = "server",
        target = "owner",
    },
}
