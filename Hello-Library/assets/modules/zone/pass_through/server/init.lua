-- A zone whose players pass through each other: each player in the zone's `zone/inside` has
-- `pass_through`, and loses it once it stands in no such zone. A kind of zone: authored beside
-- `zone` on a node, which decides who is inside (`base`). Server only; `pass_through` is synced
-- from here to every client.
--
-- zone/pass_through = {}

local On = require("bevy::ecs::prelude::On")

-- Whether `id` is in the list of any zone of this kind.
local function in_one(kinds, id)
    for _, z in ipairs(kinds:iter()) do
        for _, p in ipairs(z:get("zone/inside") or {}) do
            if p == id then return true end
        end
    end
    return false
end

app:add_observer(On["zone/entered"], {
    Query[{ with = { "zone/pass_through" } }],
    Query[{ with = { "player" }, without = { "pass_through" } }],
    Commands,
}, function(event, kinds, players, commands)
    if kinds:contains(event.entity) and players:contains(event.player) then
        commands:entity(event.player):insert({ pass_through = {} })
    end
end)

-- Read after the zone's list has lost the player: any zone left, as one in no zone of this kind has
-- nothing to lose but what this mod gave.
app:add_observer(On["zone/left"], {
    Query[{ with = { "zone/pass_through" }, optional = { "zone/inside" } }],
    Query[{ with = { "pass_through" } }],
    Commands,
}, function(event, kinds, carriers, commands)
    if carriers:contains(event.player) and not in_one(kinds, event.player) then
        commands:entity(event.player):remove("pass_through")
    end
end)

-- A zone made this kind with players in it already, and every zone of this kind after a reload.
app:add_systems(First, {
    Query[{ added = { "zone/pass_through" }, with = { "zone/inside" } }],
    Query[{ with = { "player" }, without = { "pass_through" } }],
    Commands,
}, function(kinds, players, commands)
    for _, z in ipairs(kinds:iter()) do
        for _, p in ipairs(players:iter_many(z:get("zone/inside"))) do
            commands:entity(p:id()):insert({ pass_through = {} })
        end
    end
end):in_set("zone/pass_through/init")

-- A zone of this kind gone (taken off, or its map unloaded), whose players are said to leave
-- nothing: the players with `pass_through` in no zone of this kind lose it.
app:add_systems(First, {
    Query[{ with = { "zone/pass_through" }, optional = { "zone/inside" } }],
    Query[{ with = { "player", "pass_through" } }],
    Commands,
}, function(kinds, players, commands)
    for _, p in ipairs(players:iter()) do
        if not in_one(kinds, p:id()) then
            commands:entity(p:id()):remove("pass_through")
        end
    end
end):in_set("zone/pass_through/removed"):run_if({
    Query[{ removed = { "zone/pass_through" } }],
}, function(removed)
    return not removed:is_empty()
end)

return {
    base = "zone",
}
