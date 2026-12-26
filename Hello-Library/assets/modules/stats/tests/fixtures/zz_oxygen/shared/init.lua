-- The oxygen stat's rate, on both sides: the server for the authority, the owner's client for its
-- prediction.

app:add_systems(Update, {
    Query[{ ["or"] = { added = { "stats/tests/fixtures/zz_oxygen" }, changed = { "stats/tests/fixtures/zz_oxygen" } } }],
    Commands,
}, function(players, commands)
    for _, e in ipairs(players:iter()) do
        local breath = e:get("stats/tests/fixtures/zz_oxygen").breath
        commands:entity(e:id()):entry("stats/rates"):or_default():and_modify(function(r)
            r.oxygen = { value = { breath = -breath } }
        end)
    end
end):in_set("zz_oxygen/rates")

return {
    defaults = {
        ["stats/tests/fixtures/zz_oxygen"] = { base = 50, breath = 5 },
    },
}
