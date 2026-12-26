-- A zone that holds a key while enough players stand in it: a pressure plate. A kind of zone:
-- authored beside `zone` on a node, which decides who is inside (`base`). Its key is the node's own
-- `key`, which locks count (`key/lock`), and is this mod's alone. Server only.
--
-- zone/key = { name, min = 1 }   key = { names = { name } } while at least `min` players are in its
--                                `zone/inside`, and no `key` otherwise

app:add_systems(Update, {
    Query[{
        ["or"] = { added = { "zone/key" }, changed = { "zone/key", "zone/inside" } },
        with = { "zone/key" },
        optional = { "zone/inside", "key" },
    }],
    Commands,
}, function(plates, commands)
    for _, z in ipairs(plates:iter()) do
        local cfg = z:get("zone/key")
        local enough = cfg.name ~= nil and #(z:get("zone/inside") or {}) >= cfg.min
        if enough then
            commands:entity(z:id()):insert({ key = { names = { cfg.name } } })
        elseif z:has("key") then
            commands:entity(z:id()):remove("key")
        end
    end
end):in_set("zone/key")

-- `zone/key` taken off a node that stays: its key goes.
app:add_systems(First, {
    Query[{ removed = { "zone/key" } }],
    Query[{ with = { "key" } }],
    Commands,
}, function(removed, holders, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do gone[#gone + 1] = e:id() end
    for _, h in ipairs(holders:iter_many(gone)) do
        commands:entity(h:id()):remove("key")
    end
end):in_set("zone/key/removed")

return {
    base = "zone",
    defaults = {
        ["zone/key"] = { min = 1 },
    },
}
