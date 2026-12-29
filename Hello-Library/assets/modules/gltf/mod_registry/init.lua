-- A scene's glTF custom properties become components. Put it on an entity that carries a
-- SceneRoot: each key of a node's extras (`GltfExtras`) or of the scene's own (`GltfSceneExtras`)
-- is inserted on that node as a component, with the value as its config, so a key that names a
-- mod loads that mod. Taking it off takes those components off the scene's nodes.
--
-- gltf/mod_registry = {}
--
-- gltf/mod_registry/waiting = {
--     nodes = { <node>, ... },   -- those still to get their components
--     rest = <frames it has stood with none left>,
-- }: on the carrier, from the frame its scene lands until every node has what it names
--
-- A value that is a table is the config; a string holding a JSON object is decoded; any other
-- value is not a component and is skipped. A re-export respawns the scene's nodes, so a property
-- deleted in Blender never reaches the new ones.

local json = require("modules/core/dkjson.lua")
local LuaFrameBudget = require("bevy_lua_ecs::lua_frame_budget::LuaFrameBudget")

-- The components a node's extras name. The explicit nil metatables keep dkjson's tables plain.
local function components(node)
    local comps = {}
    local node_extras = node:get("GltfExtras")
    local scene_extras = node:get("GltfSceneExtras")
    for _, extras in ipairs({ node_extras or {}, scene_extras or {} }) do
        local decoded = json.decode(extras.value or "", 1, nil, nil, nil)
        if type(decoded) == "table" then
            for key, value in pairs(decoded) do
                if type(value) == "string" then
                    value = json.decode(value, 1, nil, nil, nil)
                end
                if type(key) == "string" and key ~= "" and type(value) == "table" and comps[key] == nil then
                    comps[key] = value
                end
            end
        end
    end
    return comps
end

-- Bevy's scene spawner lands a scene's nodes after Update, so their extras are new here. Which wait
-- is kept on the carrier and never marked on a node: the registry despawns what is marked with a
-- mod's part when that mod is taken off.
app:add_systems(First, {
    Query[{
        ["or"] = {
            added = { "GltfExtras", "GltfSceneExtras" },
            changed = { "GltfExtras", "GltfSceneExtras" },
        },
    }],
    Query[{ added = { "gltf/mod_registry" } }],
    Query[{
        any_of = { "GltfExtras", "GltfSceneExtras" },
        optional = { "ChildOf" },
    }],
    Query[{
        with = { "gltf/mod_registry" },
        optional = { "gltf/mod_registry/waiting" },
    }],
    Commands,
}, function(edited, added, nodes, carriers, commands)
    local list = {}
    for _, node in ipairs(edited:iter()) do
        list[#list + 1] = node:id()
    end
    for _, carrier in ipairs(added:iter()) do
        for _, id in ipairs(nodes:iter_descendants(carrier:id())) do
            list[#list + 1] = id
        end
    end
    -- Most nodes of a scene are siblings, so the carrier above is looked up only for another parent.
    local found, parent, mine = {}, nil, nil
    for _, node in ipairs(nodes:iter_many(list)) do
        if node:get("ChildOf") ~= parent then
            parent, mine = node:get("ChildOf"), nil
            local carrier = carriers:iter_many(carriers:iter_ancestors(node:id()))[1]
            for _, f in ipairs(found) do
                if carrier ~= nil and f.carrier:id() == carrier:id() then mine = f end
            end
            if carrier ~= nil and mine == nil then
                mine = { carrier = carrier, nodes = {} }
                found[#found + 1] = mine
            end
        end
        if mine ~= nil then mine.nodes[#mine.nodes + 1] = node:id() end
    end
    for _, f in ipairs(found) do
        local waiting = f.nodes
        if f.carrier:has("gltf/mod_registry/waiting") then
            -- Those that waited already stay ahead, and one that is new again is still done once.
            local all = {}
            for _, id in ipairs(f.carrier:get("gltf/mod_registry/waiting").nodes) do all[#all + 1] = id end
            for _, id in ipairs(f.nodes) do all[#all + 1] = id end
            waiting = {}
            for _, node in ipairs(nodes:iter_many(all)) do waiting[#waiting + 1] = node:id() end
        end
        commands:entity(f.carrier:id()):insert({ ["gltf/mod_registry/waiting"] = { nodes = waiting, rest = 0 } })
    end
end):in_set("gltf/mod_registry/found")

-- Ten nodes in every frame, or whoever joins a busy world watches its map come. Twenty at most: most
-- of what a node costs is spent after this system, by its inserts and the mods they load, where the
-- budget cannot see it.
app:add_systems(First, {
    Res[LuaFrameBudget],
    Query[{ with = { "gltf/mod_registry", Mut["gltf/mod_registry/waiting"] } }],
    Query[{ any_of = { "GltfExtras", "GltfSceneExtras" } }],
    Commands,
}, function(budget, carriers, nodes, commands)
    local done = 0
    for _, carrier in ipairs(carriers:iter_mut()) do
        local waiting = carrier:get_mut("gltf/mod_registry/waiting")
        local list, i = waiting.nodes, 0
        while i < #list and (done < 10 or done < 20 and not budget:over_budget()) do
            i = i + 1
            local node = nodes:get(list[i])
            -- One despawned since is passed over.
            if node ~= nil then
                local comps = components(node)
                -- The names come from the file: that is this mod's job, so a map can load any mod.
                if next(comps) ~= nil then
                    commands:entity(node:id()):try_insert(comps)
                end
                done = done + 1
            end
        end
        if i > 0 then
            waiting.nodes = table.move(list, i + 1, #list, 1, {})
        elseif #list == 0 then
            -- What the last nodes' mods add in turn (a collider's `collider`) comes up to two frames
            -- after them, and whoever reads that nothing waits counts on it.
            waiting.rest = waiting.rest + 1
            if waiting.rest == 2 then commands:entity(carrier:id()):remove("gltf/mod_registry/waiting") end
        end
    end
end):in_set("gltf/mod_registry/apply"):after("gltf/mod_registry/found"):run_if({
    Query[{ with = { "gltf/mod_registry", "gltf/mod_registry/waiting" } }],
}, function(waiting)
    return not waiting:is_empty()
end)

-- The carrier stays and its scene with it: the components the extras gave go.
app:add_systems(First, {
    Query[{ removed = { "gltf/mod_registry" } }],
    Query[{ any_of = { "GltfExtras", "GltfSceneExtras" } }],
    Commands,
}, function(removed, nodes, commands)
    for _, carrier in ipairs(removed:iter()) do
        for _, node in ipairs(nodes:iter_many(nodes:iter_descendants(carrier:id()))) do
            for key in pairs(components(node)) do
                commands:entity(node:id()):try_remove(key)
            end
        end
    end
end):in_set("gltf/mod_registry/removed")

return {}
