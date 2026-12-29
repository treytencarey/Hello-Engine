-- A static trimesh collider from the carrier's own geometry: every mesh primitive at or below the
-- carrier gets a child shape built from its mesh. In Blender, give an object the custom property
-- `collider/mesh` and `gltf/mod_registry` puts this mod on its node.
--
-- collider/mesh = {}
--
-- collider/mesh/shape: marks the collider child under a primitive.
--
-- The shape has no RigidBody: a body-less collider is static and Rapier re-places it whenever its
-- GlobalTransform changes. A Fixed body would have Rapier write its pose back through the
-- parent's inverse, which drifts under a scaled, rotated node.

local Collider = require("bevy_rapier3d::geometry::Collider")
local LuaFrameBudget = require("bevy_lua_ecs::lua_frame_budget::LuaFrameBudget")
local On = require("bevy::ecs::prelude::On")
local SceneInstanceReady = require("bevy::scene::SceneInstanceReady")

-- A big map's carriers take more than a frame's slice. One left for later is written through
-- Commands, as a system does not see its own `get_mut` write, and that wakes it next frame.
app:add_systems(Update, {
    Res[LuaFrameBudget],
    Query[{
        ["or"] = {
            added = { "collider/mesh", "collider" },
            changed = { "collider/mesh", "collider" },
        },
        with = { "collider/mesh", Mut["collider"] },
        optional = { "SceneRoot", "Children" },
    }],
    -- A mesh drawn only from afar (`VisibilityRange` starting past 0, as a far level of `lod/auto` or
    -- `lod/range` is) is never what is touched: the shape is the nearest one's.
    Query[{
        with = { "Mesh3d" },
        optional = { "Children", "VisibilityRange" },
    }],
    Query[{ with = { "collider/mesh/shape" } }],
    Commands,
}, function(budget, carriers, prims, shapes, commands)
    local spent = false
    for _, e in ipairs(carriers:iter_mut()) do
        if spent then
            commands:entity(e:id()):insert({ collider = { built = false } })
        elseif e:has("SceneRoot") and not e:has("Children") then
            -- Its scene is still loading: the observer below wakes it once Bevy has spawned it.
        else
            local list = prims:iter_descendants(e:id())
            table.insert(list, 1, e:id())
            for _, prim in ipairs(prims:iter_many(list)) do
                for _, old in ipairs(shapes:iter_many(prim:get("Children") or {})) do
                    commands:entity(old:id()):despawn()
                end
                local range = prim:get("VisibilityRange")
                if range == nil or range.start_margin.start <= 0 then
                    local mesh = prim:get("Mesh3d")
                    local shape = Collider.from_bevy_mesh(mesh, "TriMesh")
                    if shape ~= nil then
                        commands:spawn({
                            Transform = {},
                            Collider3d = shape,
                            ["collider/mesh/shape"] = {},
                            ChildOf = prim:id(),
                        })
                    else
                        print(string.format("[collider/mesh] no trimesh for primitive %s: mesh not loaded or refused", prim:id()))
                    end
                end
            end
            e:get_mut("collider").built = true
            spent = budget:over_budget()
        end
    end
end):in_set("collider/mesh/build"):before("collider/status")

-- A range written on a primitive after the carrier was built (`lod/range` writing a far level's once
-- the build has run, or taking it off) builds the carrier again when it changes what has a shape: a
-- primitive drawn only from afar with one, or one drawn from up close without. Before the build, so a
-- shape the build spawns this frame is there to be seen next frame.
app:add_systems(Update, {
    Query[{
        ["or"] = {
            changed = { "VisibilityRange" },
            removed = { "VisibilityRange" },
        },
        with = { "Mesh3d" },
        optional = { "VisibilityRange", "Children" },
    }],
    Query[{ with = { "collider/mesh", "collider" } }],
    Query[{ with = { "collider/mesh/shape" } }],
    Commands,
}, function(prims, carriers, shapes, commands)
    for _, prim in ipairs(prims:iter()) do
        local range = prim:get("VisibilityRange")
        local far = range ~= nil and range.start_margin.start > 0
        if far == (#shapes:iter_many(prim:get("Children") or {}) > 0) then
            local up = carriers:iter_ancestors(prim:id())
            table.insert(up, 1, prim:id())
            for _, carrier in ipairs(carriers:iter_many(up)) do
                if carrier:get("collider").built then
                    commands:entity(carrier:id()):insert({ collider = { built = false } })
                end
            end
        end
    end
end):in_set("collider/mesh/ranged"):before("collider/mesh/build")

-- A carrier that holds a SceneRoot builds once its scene has spawned, and again after a
-- re-export respawns it.
app:add_observer(On[SceneInstanceReady], {
    Query[{ with = { "collider/mesh", "collider" } }],
    Commands,
}, function(event, carriers, commands)
    if carriers:contains(event.entity) then
        commands:entity(event.entity):insert({ collider = { built = false } })
    end
end)

return { base = "collider" }
