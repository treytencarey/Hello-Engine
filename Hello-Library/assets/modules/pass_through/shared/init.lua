-- Bodies that pass through each other. A body carrying `pass_through` is a member of collision
-- group 31 alone, and its filters leave that group out, so two such bodies never meet, while each
-- still meets the map and every body without it: those keep Rapier's default, every group, so they
-- are in 31's filters and accept it. A pair is filtered only when both bodies are out of each
-- other's groups, so every copy of the body needs it: the server adds it and syncs it to every
-- client, and this half runs on both sides.
--
-- pass_through = {}
--
-- Only group 31 is touched: the body's other filters stay as another mod left them (`avatar/ragdoll`
-- leaves its own group, 32, out of a limp character's filters and puts it back).

local GROUP = 31

-- Groups read back as one string of names ("GROUP_1|GROUP_31", "ALL", "NONE"), and are written as
-- names joined by "|" (none for no group); a body with none has Rapier's default, every group.
local function with_group(value, on)
    local set = {}
    for name in string.gmatch(value or "ALL", "[%w_]+") do
        if name == "ALL" then
            for k = 1, 32 do set[k] = true end
        else
            local k = tonumber(string.match(name, "^GROUP_(%d+)$"))
            if k then set[k] = true end
        end
    end
    set[GROUP] = on or nil
    local names = {}
    for k = 1, 32 do
        if set[k] then names[#names + 1] = "GROUP_" .. k end
    end
    return table.concat(names, "|")
end

app:add_systems(Update, {
    Query[{ added = { "pass_through" }, optional = { "CollisionGroups3d" } }],
    Commands,
}, function(added, commands)
    for _, e in ipairs(added:iter()) do
        local groups = e:get("CollisionGroups3d") or {}
        commands:entity(e:id()):insert({ CollisionGroups3d = {
            memberships = "GROUP_" .. GROUP,
            filters = with_group(groups.filters, false),
        } })
    end
end):in_set("pass_through/groups")

-- Taken off an entity that stays: a member of every group again, and its filters take group 31
-- back. bevy_rapier ignores the removal of collision groups (it syncs removal only for its on/off
-- components), so the groups are written, not the component removed.
app:add_systems(First, {
    Query[{ removed = { "pass_through" }, with = { "CollisionGroups3d" } }],
    Commands,
}, function(removed, commands)
    for _, e in ipairs(removed:iter()) do
        commands:entity(e:id()):insert({ CollisionGroups3d = {
            memberships = "ALL",
            filters = with_group(e:get("CollisionGroups3d").filters, true),
        } })
    end
end):in_set("pass_through/removed")
