-- How this world is seen, on every camera marked `camera/lens`. It sits on any entity, usually
-- a map's scene root, from the Blender scene's custom property of the same name. One per world:
-- the first is applied.
--
-- camera/look = {
--     tonemapping = <Bevy's Tonemapping variant, "AgX">,
--     exposure_ev100 = <EV100, 9.7 matches Blender's exposure 0>,
--     ambient_color = { r, g, b, a },  -- sRGB
--     ambient_brightness = <cd/m^2>,
--     bloom = <intensity; 0 is none>,
--     smaa = <true or false>,
-- }

-- The look is the world's, the same on every lens, so any edge of a look and any lens newly
-- marked writes it onto them all; lenses are few. With the last look gone, each lens gets Bevy's
-- defaults back and loses what the look added. The mod loads with the first look and stops a
-- frame after the last, so a world without one keeps its cameras as their mods made them.
app:add_systems(PostUpdate, {
    Query[{
        with = { "camera/lens" },
        optional = { "AmbientLight", "Bloom", "Smaa" },
    }],
    Query[{ with = { "camera/look" } }],
    Commands,
}, function(lenses, looks, commands)
    local first = looks:iter()[1]
    local look = first and first:get("camera/look")
    for _, lens in ipairs(lenses:iter()) do
        local cam = commands:entity(lens:id())
        if look then
            cam:insert({
                Tonemapping = look.tonemapping,
                Exposure = { ev100 = look.exposure_ev100 },
                AmbientLight = { color = look.ambient_color, brightness = look.ambient_brightness },
            })
            if look.bloom > 0 then
                cam:insert({ Bloom = { intensity = look.bloom } })
            elseif lens:has("Bloom") then
                cam:remove("Bloom")
            end
            if look.smaa then
                cam:insert({ Smaa = {} })
            elseif lens:has("Smaa") then
                cam:remove("Smaa")
            end
        else
            cam:insert({
                Tonemapping = "TonyMcMapface",
                Exposure = { ev100 = 9.7 },
            })
            if lens:has("AmbientLight") then
                cam:remove("AmbientLight")
            end
            if lens:has("Bloom") then
                cam:remove("Bloom")
            end
            if lens:has("Smaa") then
                cam:remove("Smaa")
            end
        end
    end
end):in_set("camera/look/apply"):run_if({
    Query[{
        ["or"] = {
            added = { "camera/look" },
            changed = { "camera/look" },
            removed = { "camera/look" },
        },
    }],
    Query[{ added = { "camera/lens" } }],
}, function(looks_moved, marked)
    return not (looks_moved:is_empty() and marked:is_empty())
end)

return {
    defaults = {
        ["camera/look"] = {
            tonemapping = "AgX",
            exposure_ev100 = 9.7,
            ambient_color = { r = 1, g = 1, b = 1, a = 1 },
            ambient_brightness = 0,
            bloom = 0,
            smaa = true,
        },
    },
}
