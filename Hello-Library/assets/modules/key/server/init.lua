-- key's server half: a replicated holder (one with a `core/net/sync` table: a player, an item it
-- carries) syncs its keys from the server to everyone. A map's node is each side's own copy of the
-- map, which no entity on the network names, so it has none.

app:add_systems(First, {
    Query[{
        ["or"] = { added = { "key" }, changed = { "core/net/sync" } },
        with = { "key", "core/net/sync" },
    }],
    Commands,
}, function(holders, commands)
    for _, h in ipairs(holders:iter()) do
        local sync = h:get("core/net/sync")
        if type(sync) == "table" and sync.key == nil then
            commands:entity(h:id()):entry("core/net/sync"):and_modify(function(s)
                if type(s) == "table" then s.key = { authority = "server" } end
            end)
        end
    end
end):in_set("key/sync")

app:add_systems(First, {
    Query[{ removed = { "key" } }],
    Query[{ with = { "core/net/sync" } }],
    Commands,
}, function(removed, holders, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do gone[#gone + 1] = e:id() end
    for _, h in ipairs(holders:iter_many(gone)) do
        local sync = h:get("core/net/sync")
        if type(sync) == "table" then
            commands:entity(h:id()):entry("core/net/sync"):and_modify(function(s)
                if type(s) == "table" then s.key = nil end
            end)
        end
    end
end):in_set("key/sync")
