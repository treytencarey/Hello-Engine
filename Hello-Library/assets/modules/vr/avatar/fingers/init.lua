-- The fingers of a tracked body, curled from its pose: each hand's five curls, 0 to 1, turn each
-- segment about its own axis from its rotation as found, so a rig whose fingers rest half closed
-- curls from there. Reads the bones through the body's rig handles (`vr/avatar/rig`). Client only,
-- never synced: `vr/avatar` adds it with the rig and takes it off with itself.
--
-- vr/avatar/fingers = {
--     curl_angles = { <thumb|index|middle|ring|pinky> = { <radians a full curl turns each segment,
--         base to tip; a longer finger repeats the last> } },
--     within = <metres from this client's nearest camera (`lod`) within which another player's
--         fingers are curled; farther, or out of view, the clip's>,
-- }

local AnimationSystems = require("bevy::app::AnimationSystems")
local Quat = require("bevy::math::Quat")
local TransformSystems = require("bevy::transform::TransformSystems")

local FINGERS = { thumb = 1, index = 2, middle = 3, ring = 4, pinky = 5 }

local function mine(own, e)
    return e:has("core/net/owner") and own:contains(e:get("core/net/owner"))
end

-- Motion, so it polls: the clip rewrites every finger each frame. After `vr/avatar`'s solve has
-- faded the arms' weights this frame, before propagation.
app:add_systems(PostUpdate, {
    Query[{
        with = { "vr/avatar/fingers", "vr/avatar", "vr/avatar/rig/bones", "vr/avatar/solver" },
        without = { "vr/avatar/rig/settle" },
        optional = { "vr/avatar/pose", "vr/avatar/pose/live", "core/net/owner", "lod/view" },
    }],
    Query[{ with = { "vr/avatar/rig/bone", "vr/avatar/rig/finger" } }],
    Query[{ with = { Mut["Transform"] }, without = { "vr/avatar", "animation/model" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
}, function(bodies, handles, bones, own)
    for _, body in ipairs(bodies:iter()) do
        local pose = body:get("vr/avatar/pose/live") or body:get("vr/avatar/pose")
        local memo = body:get("vr/avatar/solver")
        if pose == nil or pose.fl == nil or pose.fr == nil then
            goto next_body
        end
        if memo.w_arm_l == nil or (memo.w_arm_l <= 0.01 and memo.w_arm_r <= 0.01) then
            goto next_body
        end
        -- another player's fingers only within `within` of a camera and seen last frame (`lod`)
        local view = body:get("lod/view")
        if view and not mine(own, body) and (view.distance > body:get("vr/avatar/fingers").within or not view.seen) then
            goto next_body
        end
        do
            local angles = body:get("vr/avatar/fingers").curl_angles
            local list = handles:iter_many(body:get("vr/avatar/rig/bones"))
            local links, ids = {}, {}
            for i, h in ipairs(list) do
                links[i] = h:get("vr/avatar/rig/bone")
                ids[i] = links[i].entity
            end
            local rows = bones:iter_many_mut(ids)
            if #rows ~= #list then
                goto next_body
            end
            for i, h in ipairs(list) do
                local part = h:get("vr/avatar/rig/finger")
                local left = part.side == "left"
                local weight = left and memo.w_arm_l or memo.w_arm_r
                if weight > 0.01 then
                    local each = angles[part.finger]
                    local curl = (left and pose.fl or pose.fr)[FINGERS[part.finger]]
                    local angle = each[math.min(part.segment, #each)] * curl * weight
                    local t = rows[i]:get_mut("Transform")
                    t.rotation = Quat.normalize(Quat.mul_quat(links[i].rest, Quat.from_axis_angle(part.curl_axis, angle)))
                end
            end
        end
        ::next_body::
    end
end):in_set("vr/avatar/fingers"):after("vr/avatar/solve"):after(AnimationSystems):before(TransformSystems.Propagate)

return {
    defaults = {
        ["vr/avatar/fingers"] = {
            curl_angles = {
                thumb = { math.rad(35), math.rad(45), math.rad(45) },
                index = { math.rad(80), math.rad(90), math.rad(70) },
                middle = { math.rad(80), math.rad(90), math.rad(70) },
                ring = { math.rad(80), math.rad(90), math.rad(70) },
                pinky = { math.rad(80), math.rad(90), math.rad(70) },
            },
            within = 6,
        },
    },
}
