-- Stamina's rates and its winded mark, on both sides: the server for the authority, the owner's
-- client for its prediction, each from its own copy of the player's gait (`gait/active`, which
-- the owner writes). Sprinting drains it; crouched, it regenerates at `crouch_factor` of the rate;
-- otherwise, standing or walking, at the full rate. With no gait, it regenerates.
--
-- stats/stamina = {
--     base = <starting value>, min, max,
--     drain = <per second while sprinting>,
--     regen = <per second otherwise>,
--     crouch_factor = <share of `regen` while crouched>,
--     recover = <how far above `min` it must come back before the player is no longer winded>,
-- }
-- stats/stamina/winded = {}: on the player from `min` until `min + recover`, on each side

app:add_systems(Update, {
    Query[{
        ["or"] = {
            added = { "stats/stamina" },
            changed = { "stats/stamina", "gait/active" },
            removed = { "gait/active" },
        },
        with = { "stats/stamina" },
    }],
    -- The gait read from its own query: on core-v3 a query answering a `removed` edge still says
    -- it has the removed component, so a gait taken off mid-sprint kept draining.
    Query[{ with = { "stats/stamina", "gait/active" } }],
    Commands,
}, function(players, gaits, commands)
    for _, e in ipairs(players:iter()) do
        local cfg = e:get("stats/stamina")
        local g = gaits:iter_many({ e:id() })[1]
        local gait = g and g:get("gait/active") or {}
        local value
        if gait.name == "sprint" then
            value = { sprint = -cfg.drain }
        elseif gait.name == "crouch" then
            value = { rest = cfg.regen * cfg.crouch_factor }
        else
            value = { rest = cfg.regen }
        end
        commands:entity(e:id()):entry("stats/rates"):or_default():and_modify(function(r)
            r.stamina = { value = value }
        end)
    end
end):in_set("stats/stamina/rates")

app:add_systems(Update, {
    Query[{
        changed = { "stats/now" },
        with = { "stats/stamina", "stats" },
        optional = { "stats/stamina/winded" },
    }],
    Commands,
}, function(players, commands)
    for _, e in ipairs(players:iter()) do
        local cfg = e:get("stats/stamina")
        local entry = (e:get("stats").of or {}).stamina
        local now = e:get("stats/now").stamina
        if entry ~= nil and now ~= nil then
            if not e:has("stats/stamina/winded") and now.value <= entry.min then
                commands:entity(e:id()):insert({ ["stats/stamina/winded"] = {} })
            elseif e:has("stats/stamina/winded") and now.value >= entry.min + cfg.recover then
                commands:entity(e:id()):remove("stats/stamina/winded")
            end
        end
    end
end):in_set("stats/stamina/winded"):after("stats/now")

-- Taken off a player that stays: its rates go.
app:add_systems(First, {
    Query[{ removed = { "stats/stamina" } }],
    Query[{ with = { "stats/rates" } }],
    Commands,
}, function(removed, carriers, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do gone[#gone + 1] = e:id() end
    for _, e in ipairs(carriers:iter_many(gone)) do
        commands:entity(e:id()):entry("stats/rates"):and_modify(function(r) r.stamina = nil end)
    end
end):in_set("stats/stamina/removed")

return {
    defaults = {
        ["stats/stamina"] = { base = 100, min = 1, max = 100, drain = 10, regen = 0.5, crouch_factor = 0.5, recover = 10 },
    },
}
