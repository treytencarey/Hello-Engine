-- How near and how seen an entity is from this client, for mods that do less work on what is far
-- or out of view: the distance to the nearest active 3D camera, and whether a camera saw any of its
-- meshes last frame. Each mod compares the distance with its own limit. Client only, never synced.
--
-- lod = {
--     step = <metres the distance is rounded to>,
-- }: on an entity, added by any mod that wants it when there is none, and left when that mod goes
--
-- lod/view = {
--     distance = <metres to the nearest active camera, rounded to `step`; 0 with no camera>,
--     seen = <whether a camera saw any of its meshes last frame; true with no camera, and on
--         meshes with no visibility to read (a run with no renderer)>,
-- }: written by this mod, only when either changes; it goes with `lod`

local Vec3 = require("bevy::math::Vec3")

-- Motion, so it polls: cameras and entities move every frame. In Update, from last frame's
-- propagation and culling; the view lands before PostUpdate.
app:add_systems(Update, {
    Query[{ with = { "lod", "GlobalTransform" }, optional = { "lod/view" } }],
    Query[{ with = { "Camera3d", "Camera", "GlobalTransform" } }],
    Query[{ with = { "Mesh3d", "ViewVisibility" } }],
    Commands,
}, function(carriers, cameras, shown, commands)
    local eyes = {}
    for _, c in ipairs(cameras:iter()) do
        if c:get("Camera").is_active then
            eyes[#eyes + 1] = c.GlobalTransform:translation()
        end
    end
    for _, e in ipairs(carriers:iter()) do
        local distance, seen = 0, true
        if #eyes > 0 then
            local at = e.GlobalTransform:translation()
            local near = math.huge
            for _, p in ipairs(eyes) do
                near = math.min(near, Vec3.distance(p, at))
            end
            local step = e:get("lod").step
            distance = math.floor(near / step + 0.5) * step
            local meshes = shown:iter_many(shown:iter_descendants(e:id()))
            if #meshes > 0 then
                seen = false
                for _, m in ipairs(meshes) do
                    if m:get("ViewVisibility") then
                        seen = true
                        break
                    end
                end
            end
        end
        local was = e:get("lod/view")
        if was == nil or was.distance ~= distance or was.seen ~= seen then
            commands:entity(e:id()):try_insert({ ["lod/view"] = { distance = distance, seen = seen } })
        end
    end
end):in_set("lod/view")

return {
    defaults = {
        lod = { step = 1 },
    },
}
