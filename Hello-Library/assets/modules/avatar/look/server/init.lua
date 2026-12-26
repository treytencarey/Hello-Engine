-- avatar/look's server half. Where a player looks (`avatar/look/aim`) is written by its owner's
-- client and declared here synced from the owner to the server and every client, which each turn
-- that player's neck and head toward it. A game adds and removes `avatar/look` on the server; its
-- value crosses whole, with the defaults `shared/` declares.

app:add_systems(First, {
    Query[{
        ["or"] = { added = { "avatar/look" }, changed = { "core/net/sync" } },
        with = { "avatar/look", "core/net/sync" },
    }],
    Commands,
}, function(players, commands)
    for _, e in ipairs(players:iter()) do
        local sync = e:get("core/net/sync")
        if type(sync) == "table" and sync["avatar/look/aim"] == nil then
            commands:entity(e:id()):entry("core/net/sync"):and_modify(function(s)
                if type(s) == "table" then s["avatar/look/aim"] = { authority = "client" } end
            end)
        end
    end
end):in_set("avatar/look/sync")

-- `avatar/look` taken off a player that stays: its sync entry goes. `avatar/look/aim` goes with
-- `avatar/look`.
app:add_systems(First, {
    Query[{ removed = { "avatar/look" } }],
    Query[{ with = { "core/net/sync" } }],
    Commands,
}, function(removed, carriers, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do gone[#gone + 1] = e:id() end
    for _, e in ipairs(carriers:iter_many(gone)) do
        commands:entity(e:id()):entry("core/net/sync"):and_modify(function(s)
            if type(s) == "table" then s["avatar/look/aim"] = nil end
        end)
    end
end):in_set("avatar/look/unsync")

return {
    ["core/net/sync"] = {
        authority = "server",
    },
}
