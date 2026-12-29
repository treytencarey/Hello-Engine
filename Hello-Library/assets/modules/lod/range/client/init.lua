-- Draws an object's meshes only for cameras between two distances, fading at each end. Several
-- objects at one origin, each with its own range, make a level-of-detail set. In Blender it is a
-- custom property on the object, and `gltf/mod_registry` puts it on the node.
--
-- lod/range = {
--     near = <metres from a camera where it starts to draw>,
--     far = <metres where it stops; absent, it never stops>,
--     fade = <metres it fades over, past `near` and past `far`>,
-- }
--
-- It writes Bevy's `VisibilityRange` on every mesh entity at or below the carrier whose nearest
-- `lod/range` (itself included) is that carrier, so an object inside another keeps its own. Bevy
-- tests the range per camera, with no Lua each frame, and does not pass it down to children.

-- Whether a carrier's value is no range: far under near + fade, or anything negative.
local function not_a_range(r)
    return r.near < 0 or r.fade < 0 or (r.far ~= nil and r.far < r.near + r.fade)
end

-- A carrier's edge reaches its whole subtree; a mesh landing later (a scene loading, a re-export)
-- reaches only itself. Bevy's scene spawner lands meshes after Update, so they are new here. Each
-- mesh reached takes the range of its nearest carrier, or loses it with none: a mesh is not the
-- mod's to mark, so who owns it is found again each time from the hierarchy. A despawned carrier
-- took its meshes with it.
app:add_systems(Update, {
    Query[{
        ["or"] = {
            changed = { "lod/range" },
            removed = { "lod/range" },
        },
        optional = { "lod/range", "Name" },
    }],
    Query[{ added = { "Mesh3d" } }],
    Query[{ with = { "lod/range" } }],
    Query[{
        with = { "Mesh3d" },
        optional = { "VisibilityRange" },
    }],
    Commands,
}, function(edited, landed, carriers, meshes, commands)
    local list = {}
    for _, c in ipairs(edited:iter()) do
        local r = c:get("lod/range")
        if r ~= nil and not_a_range(r) then
            local name = c:get("Name")
            print(string.format("[lod/range] %s: near %s, far %s, fade %s is not a range (far must be at least near + fade, none negative); drawn at every distance",
                name and name.name or tostring(c:id()), tostring(r.near), tostring(r.far), tostring(r.fade)))
        end
        list[#list + 1] = c:id()
        for _, id in ipairs(meshes:iter_descendants(c:id())) do
            list[#list + 1] = id
        end
    end
    -- A mesh landing with no carrier above it is not the mod's: a range another wrote stays.
    for _, m in ipairs(landed:iter()) do
        local up = carriers:iter_ancestors(m:id())
        table.insert(up, 1, m:id())
        if #carriers:iter_many(up) > 0 then list[#list + 1] = m:id() end
    end
    for _, m in ipairs(meshes:iter_many(list)) do
        local up = carriers:iter_ancestors(m:id())
        table.insert(up, 1, m:id())
        local owner = carriers:iter_many(up)[1]
        local r = owner and owner:get("lod/range")
        if r == nil or not_a_range(r) then
            if m:has("VisibilityRange") then
                commands:entity(m:id()):try_remove("VisibilityRange")
            end
        else
            local fade_in = r.near > 0 and r.fade or 0
            local stop = r.far or 1e9
            local old = m:get("VisibilityRange")
            if not m:has("VisibilityRange")
                or math.abs(old.start_margin.start - r.near) > 1e-4
                or math.abs(old.start_margin["end"] - (r.near + fade_in)) > 1e-4
                or math.abs(old.end_margin.start - stop) > 1e-4
                or math.abs(old.end_margin["end"] - (stop + r.fade)) > 1e-4
                or old.use_aabb then
                -- `use_aabb = false`: the distance is to the mesh's origin, so the levels of one set,
                -- which share it, switch at the same distance.
                commands:entity(m:id()):try_insert({
                    VisibilityRange = {
                        start_margin = { start = r.near, ["end"] = r.near + fade_in },
                        end_margin = { start = stop, ["end"] = stop + r.fade },
                        use_aabb = false,
                    },
                })
            end
        end
    end
end):in_set("lod/range/apply")

return {
    defaults = {
        ["lod/range"] = {
            near = 0,
            fade = 1,
        },
    },
}
