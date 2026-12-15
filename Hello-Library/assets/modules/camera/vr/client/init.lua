-- The camera of this client's player in VR. The headset's two eyes belong to the engine, and it
-- places them from `VmXrRig` on the player, the rig being where this player's tracking space is.
-- This mod writes it from the player's position and the right stick's turn. The window gets its
-- own camera at the headset's pose, as the eyes never draw there. `camera.yaw` is where the player
-- walks: where the head looks, or only the stick's turn.
--
-- camera/vr = {
--     height = <metres the tracking space sits above the player's origin: the body's floor, so the
--               real floor is the virtual one; the default is where `animation`'s default offset
--               puts an unscaled model's feet>,
--     turn_speed = <radians per second at full stick>,
--     movement_direction = "head" or "body",
-- }
--
-- camera/vr/lift = {
--     y = <metres more the tracking space is raised, on this client only: a seated player stands>,
-- }
--
-- camera/vr/mirror = {}

local Quat = require("bevy::math::Quat")
local Time = require("bevy::time::Time")
local Vec3 = require("bevy::math::Vec3")

app:add_systems(First, {
    Query[{
        ["or"] = {
            added = { "camera/vr", "core/net/owner", "input" },
            changed = { "core/net/owner" },
        },
        with = { "camera/vr", "core/net/owner", "input" },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(carriers, own, commands)
    for _, e in ipairs(carriers:iter()) do
        if own:contains(e:get("core/net/owner")) then
            commands:entity(e:id()):patch({
                ["input/game"] = {
                    camera_vr = {
                        turn_left = { key = "ArrowLeft" },
                        turn_right = { key = "ArrowRight" },
                    },
                },
            })
        end
    end
end):in_set("camera/vr/bind")

-- One mirror for each player, on again when the player is this client's again.
app:add_systems(First, {
    Query[{
        ["or"] = {
            added = { "camera/vr", "core/net/owner" },
            changed = { "core/net/owner" },
        },
        with = { "camera/vr", "core/net/owner" },
        optional = { "Children" },
    }],
    Query[{
        with = { "camera/vr/mirror", Mut["Camera"] },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(carriers, all_mirrors, own, commands)
    for _, e in ipairs(carriers:iter()) do
        if not own:contains(e:get("core/net/owner")) then goto next_carrier end
        local mirrors = all_mirrors:iter_many_mut(e:get("Children") or {})
        for _, mirror in ipairs(mirrors) do
            mirror:patch({ Camera = { is_active = true } })
        end
        if #mirrors == 0 then
            local mirror = commands:spawn({
                Camera3d = {},
                Camera = { order = 0, is_active = true },
                Transform = {},
                IsDefaultUiCamera = true,
                ["transform/follow"] = {},
                ["camera/vr/mirror"] = {},
                ["camera/lens"] = { entity = e:id() },
            }):id()
            commands:entity(e:id()):add_child(mirror)
        end
        ::next_carrier::
    end
end):in_set("camera/vr/spawn")

-- The player left for another world: its window camera stops, and the eyes have no rig to draw from.
-- A carrier still this client's keeps them.
app:add_systems(First, {
    Query[{
        ["or"] = { removed = { "core/net/owner" }, changed = { "core/net/owner" } },
        with = { "camera/vr" },
        optional = { "Children", "VmXrRig", "core/net/owner" },
    }],
    Query[{
        with = { "camera/vr/mirror", Mut["Camera"] },
    }],
    Query[{ with = { "camera/vr" }, optional = { "core/net/owner" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(carriers, all_mirrors, live, own, commands)
    for _, e in ipairs(carriers:iter()) do
        local now = live:get(e:id())
        local owner = now and now:get("core/net/owner")
        if owner == nil or not own:contains(owner) then
            for _, mirror in ipairs(all_mirrors:iter_many_mut(e:get("Children") or {})) do
                mirror:patch({ Camera = { is_active = false } })
            end
            if e:has("VmXrRig") then
                commands:entity(e:id()):remove("VmXrRig")
            end
        end
    end
end):in_set("camera/vr/teardown")

-- The headset's eyes are this client's player's lenses, so they take its `camera/view`, the world's
-- `camera/look` and any open-lens effect, as the window does. The engine spawns them (`VmXrEyeCamera`),
-- as roots, and spawns them again on a resolution change; `camera` going from its last carrier takes
-- `camera/lens` off them. So it polls for an eye with no lens, which is none at all on a frame with
-- nothing to mark.
app:add_systems(First, {
    Query[{ with = { "VmXrEyeCamera" }, without = { "camera/lens" } }],
    Query[{ with = { "camera/vr", "core/net/owner" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(eyes, carriers, own, commands)
    if eyes:is_empty() then return end
    local player
    for _, e in ipairs(carriers:iter()) do
        if own:contains(e:get("core/net/owner")) then
            player = e:id()
            break
        end
    end
    if player == nil then return end
    for _, eye in ipairs(eyes:iter()) do
        commands:entity(eye:id()):insert({ ["camera/lens"] = { entity = player } })
    end
end):in_set("camera/vr/eyes")

-- Follows, so it polls. It runs before walking, which reads `camera.yaw` in this frame. The rig's
-- own yaw holds the stick's turn so far. A player with no rig yet (new, crossed in, or back here)
-- starts it from `camera.yaw`, which a crossing hands over with the door's turn: as is for "body";
-- for "head", less the head's own turn, which the pose is before there is a rig, so it waits for
-- the first pose.
app:add_systems(Update, {
    Res[Time],
    Query[{
        with = { "camera/vr", "Transform", Mut["camera"] },
        optional = {
            "VmXrRig",
            "vr/input/pose",
            "camera/vr/lift",
            "input/game/camera_vr/turn_left",
            "input/game/camera_vr/turn_right",
        },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(time, carriers, own, commands)
    local dt = time:delta_secs()
    for _, n in ipairs(own:iter()) do
        for _, e in ipairs(carriers:iter_many_mut(n:get("core/net/owns"))) do
            local vr = e:get("camera/vr")
            local rig = e:get("VmXrRig")
            local left = e:get("input/game/camera_vr/turn_left")
            local right = e:get("input/game/camera_vr/turn_right")
            local stick = (right and right.value or 0) - (left and left.value or 0)
            local pose = e:get("vr/input/pose")
            local start = rig and rig.yaw
            if start == nil then
                start = e:get("camera").yaw or 0
                if vr.movement_direction == "head" then
                    if pose == nil then goto next_carrier end
                    start = start - Quat.to_euler(pose.hmd_rotation, "YXZ")[1]
                end
            end
            local yaw = start - stick * vr.turn_speed * dt
            local lift = e:get("camera/vr/lift")
            local at = Vec3.add(e:get("Transform").translation, { x = 0, y = vr.height + (lift and lift.y or 0), z = 0 })
            if rig == nil or rig.yaw ~= yaw or rig.translation.x ~= at.x or rig.translation.y ~= at.y or rig.translation.z ~= at.z then
                commands:entity(e:id()):patch({ VmXrRig = { translation = at, yaw = yaw } })
            end

            local look = yaw
            if vr.movement_direction == "head" and pose ~= nil then
                look = Quat.to_euler(pose.hmd_rotation, "YXZ")[1]
            end
            if e:get("camera").yaw ~= look then
                e:patch({ camera = { yaw = look } })
            end
            ::next_carrier::
        end
    end
end):in_set("camera/vr/rig"):before("movement/walk")

-- The window sees what the headset sees, from where the pose says it is.
app:add_systems(Update, {
    Query[{
        changed = { "vr/input/pose" },
        with = { "camera/vr", "core/net/owner", "Transform" },
        optional = { "Children" },
    }],
    Query[{
        with = { "camera/vr/mirror", Mut["transform/follow"] },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
}, function(carriers, all_mirrors, own)
    for _, e in ipairs(carriers:iter()) do
        if not own:contains(e:get("core/net/owner")) then goto next_carrier end
        local pose = e:get("vr/input/pose")
        local at = e:get("Transform").translation
        for _, mirror in ipairs(all_mirrors:iter_many_mut(e:get("Children") or {})) do
            mirror:patch({
                ["transform/follow"] = {
                    rotation = pose.hmd_rotation,
                    offset = Vec3.sub(pose.hmd_position, at),
                },
            })
        end
        ::next_carrier::
    end
end):in_set("camera/vr/mirror")

-- `camera/vr` was taken off an entity that stays: unbind unless `input` went too, as its bindings
-- go with it and a patch landing after that would bring them back. `removed` also fires on despawn.
-- The mirror goes by `mod_registry`. The headset's eyes it marked for the carrier lose `camera/lens`.
app:add_systems(First, {
    Query[{
        removed = { "camera/vr" },
        optional = { "input", "input/game", "VmXrRig" },
    }],
    Query[{ with = { "VmXrEyeCamera", "camera/lens" } }],
    Commands,
}, function(carriers, eyes, commands)
    for _, e in ipairs(carriers:iter()) do
        for _, eye in ipairs(eyes:iter()) do
            if eye:get("camera/lens").entity == e:id() then
                commands:entity(eye:id()):remove("camera/lens")
            end
        end
        local carrier = commands:get_entity(e:id())
        if carrier ~= nil then
            if e:has("VmXrRig") then
                carrier:remove("VmXrRig")
            end
            if e:has("input") and e:has("input/game") then
                carrier:patch({ ["input/game"] = { camera_vr = null } })
            end
        end
    end
end):in_set("camera/vr/removed")

return {
    base = "camera",
    relationships = {
        ["camera/lens"] = { target = "camera/lenses" },
    },
}
