-- The avatar's solve drawn with Bevy's gizmos, on this client only: each posed bone as a line from
-- the bone above it, the pose's head and hand targets as spheres turned as they are, and each
-- elbow's pole (`vr/avatar/arms/poles`) as a sphere with a line from its upper arm. Drawn each frame
-- from the body's rig handles (`vr/avatar/rig`), not spawned, so there is nothing to clean up.
--
-- vr/avatar/debug = {
--     skeleton, targets, poles = <each part drawn unless false>,
--     others = <true: every other body this client draws too, with the same parts>,
-- }: on a body, on this client only, never synced. The Avatar panel (`vr/avatar/panel`) puts it on
--     this client's own player from its switches.

local Gizmos = require("bevy::gizmos::gizmos::Gizmos")
local Quat = require("bevy::math::Quat")
local TransformSystems = require("bevy::transform::TransformSystems")
local Vec3 = require("bevy::math::Vec3")

local function color(red, green, blue)
    return { Srgba = { red = red, green = green, blue = blue, alpha = 1 } }
end

local BONE = color(1, 0.85, 0.2)
local FINGER = color(1, 0.55, 0.15)
local TARGET = color(0.25, 1, 0.4)
local POLE = color(1, 0.25, 0.85)
local IDENTITY = { x = 0, y = 0, z = 0, w = 1 }

local function draw(gizmos, body, debug, handles, bones)
    local list = handles:iter_many(body:get("vr/avatar/rig/bones"))
    local links = {}
    for i, h in ipairs(list) do
        links[i] = h:get("vr/avatar/rig/bone")
    end
    local ids = {}
    for i, link in ipairs(links) do
        ids[i] = link.entity
    end
    local rows = bones:iter_many(ids)
    if #rows ~= #list then
        return
    end
    local upper = {}
    for i, link in ipairs(links) do
        if link.role == "LeftUpperArm" or link.role == "RightUpperArm" then
            upper[link.role] = rows[i].GlobalTransform:translation()
        end
    end
    if debug.skeleton ~= false then
        -- the handles come a parent before its children, so the bone above is looked for backward
        for i, row in ipairs(rows) do
            local up = row:get("ChildOf")
            for j = i - 1, 1, -1 do
                if up ~= nil and rows[j]:id() == up then
                    if links[j].role ~= "Top" then
                        gizmos:line(rows[j].GlobalTransform:translation(), row.GlobalTransform:translation(),
                            list[i]:has("vr/avatar/rig/finger") and FINGER or BONE)
                    end
                    break
                end
            end
        end
    end
    local root = body:get("Transform")
    local pose = body:get("vr/avatar/pose/live") or body:get("vr/avatar/pose")
    if debug.targets ~= false and pose and pose.h then
        for _, key in ipairs({ "h", "cl", "cr" }) do
            local t = pose[key]
            gizmos:sphere({
                translation = Vec3.add(root.translation, Quat.mul_vec3(root.rotation, Vec3.mul(root.scale, t.p))),
                rotation = Quat.normalize(Quat.mul_quat(root.rotation, t.r)),
            }, 0.03, TARGET)
        end
    end
    local poles = body:get("vr/avatar/arms/poles")
    if debug.poles ~= false and poles then
        for _, side in ipairs({ "Left", "Right" }) do
            local pole = poles[side == "Left" and "left" or "right"]
            if pole then
                gizmos:sphere({ translation = pole, rotation = IDENTITY }, 0.02, POLE)
                local from = upper[side .. "UpperArm"]
                if from then
                    gizmos:line(from, pole, POLE)
                end
            end
        end
    end
end

-- Motion, so it polls: drawn each frame after propagation, so the lines are where the bones ended
-- the frame. A body another client sees as the clip alone is drawn too.
app:add_systems(PostUpdate, {
    Gizmos,
    Query[{ with = { "vr/avatar/debug" } }],
    Query[{
        with = { "vr/avatar", "vr/avatar/rig/bones", "Transform" },
        optional = { "vr/avatar/pose", "vr/avatar/pose/live", "vr/avatar/arms/poles" },
    }],
    Query[{ with = { "vr/avatar/rig/bone" }, optional = { "vr/avatar/rig/finger" } }],
    Query[{ with = { "GlobalTransform" }, optional = { "ChildOf" } }],
}, function(gizmos, carriers, bodies, handles, bones)
    for _, carrier in ipairs(carriers:iter()) do
        local debug = carrier:get("vr/avatar/debug")
        for _, body in ipairs(bodies:iter()) do
            if body:id() == carrier:id() or (debug.others == true and not body:has("vr/avatar/debug")) then
                draw(gizmos, body, debug, handles, bones)
            end
        end
    end
end):in_set("vr/avatar/debug/draw"):after(TransformSystems.Propagate)
