-- A zone that gives its key to the players standing in it: a pressure plate. A kind of zone:
-- authored beside `zone` on a node, which decides who is inside (`base`). Each player in the zone's
-- `zone/inside` holds the entry `key["zone/key/<zone>"] = { name }`, and loses it on leaving, when
-- `zone/key` goes, or when the zone does. The node holds no key itself. A consumed grant
-- (`key/used` naming this zone's entry) is spent: the player loses it, and is not given it again
-- until it has left. Server only.
--
-- zone/key = { name }
-- zone/key/spent = { <player>, ... }   on the zone: players inside whose grant was used up

local On = require("bevy::ecs::prelude::On")

local PREFIX = "zone/key/"

local function source(z) return PREFIX .. tostring(z) end

local function listed(list, x)
    for _, y in ipairs(list or {}) do
        if y == x then return true end
    end
    return false
end

-- Every grant as it should stand: each plate's players inside and not spent hold its entry; every
-- other entry of this mod's goes; a spent player no longer inside leaves the spent list.
app:add_systems(Update, {
    Query[{ with = { "zone/key" }, optional = { "zone/inside", "zone/key/spent" } }],
    Query[{ with = { "key" } }],
    Query[{ with = { "player" }, optional = { "key" } }],
    Commands,
}, function(plates, holders, players, commands)
    local grants = {}
    for _, z in ipairs(plates:iter()) do
        local name = z:get("zone/key").name
        local inside = z:get("zone/inside") or {}
        local spent = z:has("zone/key/spent") and z:get("zone/key/spent") or {}
        local still, want = {}, {}
        for _, p in ipairs(spent) do
            if listed(inside, p) then still[#still + 1] = p end
        end
        if #still ~= #spent then
            commands:entity(z:id()):insert({ ["zone/key/spent"] = still })
        end
        for _, p in ipairs(inside) do
            if not listed(still, p) then want[#want + 1] = p end
        end
        local src = source(z:id())
        grants[#grants + 1] = { source = src, want = want }
        -- Written whole each time: an equal entry marks nothing changed.
        for _, p in ipairs(players:iter_many(want)) do
            commands:entity(p:id()):entry("key"):or_default():and_modify(function(k) k[src] = { name } end)
        end
    end
    for _, h in ipairs(holders:iter()) do
        for src in pairs(h:get("key")) do
            if src:sub(1, #PREFIX) == PREFIX then
                local keep = false
                for _, g in ipairs(grants) do
                    if g.source == src then
                        keep = listed(g.want, h:id())
                        break
                    end
                end
                if not keep then
                    commands:entity(h:id()):entry("key"):and_modify(function(k) k[src] = nil end)
                end
            end
        end
    end
end):in_set("zone/key"):run_if({
    Query[{
        ["or"] = {
            added = { "zone/key" },
            changed = { "zone/key", "zone/inside", "zone/key/spent" },
            removed = { "zone/key", "zone/inside" },
        },
    }],
}, function(touched)
    return not touched:is_empty()
end)

-- A grant of this zone's used up: that player is spent until it leaves, which takes its entry.
app:add_observer(On["key/used"], {
    Query[{ with = { "zone/key" } }],
    Commands,
}, function(event, plates, commands)
    for _, z in ipairs(plates:iter()) do
        if source(z:id()) == event.source then
            commands:entity(z:id()):entry("zone/key/spent"):or_default():and_modify(function(s)
                s[#s + 1] = event.entity
            end)
            return
        end
    end
end)

return {
    base = "zone",
}
