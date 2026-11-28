-- A third-person orbit camera: mouse motion turns the carrier's `camera` yaw and pitch, the
-- scroll wheel changes its distance, and the eye (`camera/3d`) orbits the carrier at
-- `camera.distance`, `camera.height` above it and `camera.offset` to the side, looking at
-- the carrier. `camera/3d` spawns, turns and removes the eye.
--
-- camera/third_person = {
--     sensitivity = <radians turned per unit of mouse motion>,
--     min_pitch = <radians, the lowest look>,
--     max_pitch = <radians, the highest look>,
--     zoom_step = <metres per unit of scroll>,
--     min_distance = <metres>,
--     max_distance = <metres>,
-- }

local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")

app:add_systems(First, {
    Query[{
        ["or"] = {
            added = { "camera/third_person", "core/net/owner", "input" },
            changed = { "core/net/owner" },
        },
        with = { "camera/third_person", "core/net/owner", "input" },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(carriers, own, commands)
    for _, e in ipairs(carriers:iter()) do
        if own:contains(e:get("core/net/owner")) then
            commands:entity(e:id()):patch({
                ["input/game"] = {
                    third_person = {
                        look = { motion = true },
                        zoom = { scroll = true },
                    },
                },
            })
        end
    end
end):in_set("camera/third_person/bind")

app:add_systems(First, {
    Query[{
        removed = { "camera/third_person" },
        with = { "input/game" },
        optional = { "input" },
    }],
    Commands,
}, function(carriers, commands)
    for _, e in ipairs(carriers:iter()) do
        -- `removed` also fires on despawn, and a patch to an entity that is gone fails. And if `input`
        -- went too, its bindings go with it, and a patch landing after that would bring them back.
        local carrier = commands:get_entity(e:id())
        if carrier ~= nil and e:has("input") then
            carrier:patch({ ["input/game"] = { third_person = null } })
        end
    end
end):in_set("camera/third_person/unbind")

-- Look and zoom patch different fields of `camera`, so a look and a zoom in one frame both land.
app:add_systems(Update, {
    Query[{
        changed = { "input/game/third_person/look" },
        with = { Mut["camera"], "camera/third_person" },
    }],
}, function(carriers)
    for _, e in ipairs(carriers:iter_mut()) do
        local cam = e:get("camera")
        local tp = e:get("camera/third_person")
        local look = e:get("input/game/third_person/look")
        -- `camera` arrives as `{}` and gets its defaults when its own mod loads, which can
        -- be a frame later. Filling them is a change to `camera`, which runs this again.
        if cam.pitch ~= nil then
            local pitch = cam.pitch - look.dy * tp.sensitivity
            e:patch({
                camera = {
                    yaw = cam.yaw - look.dx * tp.sensitivity,
                    pitch = math.max(tp.min_pitch, math.min(tp.max_pitch, pitch)),
                },
            })
        end
    end
end):in_set("camera/third_person"):before("camera/3d/aim")

app:add_systems(Update, {
    Query[{
        changed = { "input/game/third_person/zoom" },
        with = { Mut["camera"], "camera/third_person" },
    }],
}, function(carriers)
    for _, e in ipairs(carriers:iter_mut()) do
        local cam = e:get("camera")
        local tp = e:get("camera/third_person")
        local zoom = e:get("input/game/third_person/zoom")
        -- `camera` arrives as `{}` and gets its defaults when its own mod loads, which can
        -- be a frame later. Filling them is a change to `camera`, which runs this again.
        if cam.distance ~= nil then
            local distance = cam.distance - zoom.dy * tp.zoom_step
            e:patch({
                camera = {
                    distance = math.max(tp.min_distance, math.min(tp.max_distance, distance)),
                },
            })
        end
    end
end):in_set("camera/third_person/zoom")

-- The eye orbits the carrier: `distance` back along the pitched look, then `height` up and
-- `offset` to the side, all turned by the yaw. Written only once `camera/3d` exists: writing it earlier would put
-- the base on the entity directly, and it would not leave with this mod.
-- A switch of camera mod has both on the carrier for a frame or more, and the one leaving can
-- write `camera/3d` after this, with nothing changing once it has gone. So an offset anyone
-- changed is put back on the orbit, written only when it is elsewhere, so this write doesn't
-- run it again.
app:add_systems(Update, {
    Query[{
        ["or"] = {
            changed = { "camera", "camera/3d" },
            added = { "camera/third_person" },
        },
        with = { "camera", Mut["camera/3d"], "camera/third_person" },
    }],
}, function(carriers)
    for _, e in ipairs(carriers:iter_mut()) do
        local cam = e:get("camera")
        local c3d = e:get("camera/3d")
        local was = c3d.offset or {}
        -- `camera` arrives as `{}` and gets its defaults when its own mod loads, which can
        -- be a frame later; one written over whole (a stand-in handing its look over) gets none
        -- until its fields come. Filling them is a change to `camera`, which runs this again.
        if cam.distance ~= nil and cam.height ~= nil and cam.offset ~= nil then
            local back = Quat.mul_vec3(Quat.from_rotation_x(cam.pitch),
                { x = 0, y = 0, z = cam.distance })
            local orbit = Quat.mul_vec3(Quat.from_rotation_y(cam.yaw),
                Vec3.add(Vec3.add(back, cam.offset), { x = 0, y = cam.height, z = 0 }))
            if was.x ~= orbit.x or was.y ~= orbit.y or was.z ~= orbit.z then
                e:get_mut("camera/3d").offset = { x = orbit.x, y = orbit.y, z = orbit.z }
            end
        end
    end
end):in_set("camera/third_person/aim")
    :after("camera/third_person")
    :after("camera/third_person/zoom")
    :before("camera/3d/aim")

return {
    base = "camera/3d",
}
