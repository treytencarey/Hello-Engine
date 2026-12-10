-- A camera's view state. Camera mods (first_person, third_person, 2d, vr) extend it
-- and drive it; movement reads the yaw. Fields missing when it is added get defaults,
-- and state carried from another world is kept.
--
-- A carrier's view is keyed requests from other mods, applied to the cameras its camera
-- mod marks as its lenses.
--
-- camera = {
--     yaw = <radians>,
--     pitch = <radians>,
--     distance = <metres from the target>,
--     height = <metres above the target>,
--     offset = { x = <metres>, y = <metres>, z = <metres> },
-- }
--
-- camera/view = {
--     [<asker>] = {
--         saturation = <multiplier, 1 leaves the colour>,
--         exposure_offset = <EV added>,
--     },
-- }
--
-- camera/lens = { entity = <the carrier whose view this camera shows> }: on a camera, put there
-- by the camera mod that spawns it.
--
-- camera/lenses = { <entity>, ... }: on the carrier, kept by the engine

-- A lens's grading is its carrier's entries combined, or neutral when it has none, so a lens
-- moved to another carrier, and every lens of a carrier whose view went, is graded afresh.
app:add_systems(PostUpdate, {
    Query[{
        ["or"] = {
            added = { "camera/view" },
            changed = { "camera/view" },
            removed = { "camera/view" },
        },
        optional = { "camera/lenses" },
    }],
    Query[{
        ["or"] = {
            added = { "camera/lens" },
            changed = { "camera/lens" },
        },
        with = { "camera/lens" },
    }],
    Query[{ with = { "camera/lens" } }],
    Query[{ with = { "camera/view" } }],
    Commands,
}, function(asking, marked, lenses, carriers, commands)
    local list = {}
    for _, carrier in ipairs(asking:iter()) do
        for _, lens in ipairs(carrier:get("camera/lenses") or {}) do
            list[#list + 1] = lens
        end
    end
    for _, lens in ipairs(marked:iter()) do
        list[#list + 1] = lens:id()
    end
    for _, lens in ipairs(lenses:iter_many(list)) do
        local carrier = carriers:get(lens:get("camera/lens").entity)
        local entries = carrier and carrier:get("camera/view") or {}
        local saturation, exposure = 1, 0
        for _, entry in pairs(entries) do
            saturation = saturation * (entry.saturation or 1)
            exposure = exposure + (entry.exposure_offset or 0)
        end
        commands:entity(lens:id()):insert({
            ColorGrading = { global = { post_saturation = saturation, exposure = exposure } },
        })
    end
end):in_set("camera/view")

return {
    defaults = {
        camera = {
            yaw = 0,
            pitch = -0.3,
            distance = 8.0,
            height = 1.5,
            offset = { x = 1.0, y = 0, z = 0 },
        },
    },
    relationships = {
        ["camera/lens"] = { target = "camera/lenses" },
    },
}
