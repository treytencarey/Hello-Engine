-- A child that follows its parent's position but keeps its own world rotation. Every
-- frame, just before Bevy computes world transforms, the child's local transform is set
-- so that it sits `offset` (in world space) from its parent with world rotation
-- `rotation`, whatever the parent's rotation and scale: the offset is turned by the
-- parent's rotation undone and divided by its scale (an axis of zero scale gives 0). The
-- parent's rotation and scale are read from its own Transform: exact when the parent is a
-- root entity, a frame late when the parent is itself a child.
--
-- transform/follow = {
--     rotation = { x = <number>, y = <number>, z = <number>, w = <number> },
--     offset = { x = <metres>, y = <metres>, z = <metres> },
-- }

local Quat = require("bevy::math::Quat")
local TransformSystems = require("bevy::transform::TransformSystems")

-- One axis of the offset in the parent's units: an axis of zero scale gives 0.
local function unscale(v, s)
    if s == 0 then return 0 end
    return v / s
end

app:add_systems(PostUpdate, {
    Query[{
        with = { "transform/follow", "ChildOf", Mut["Transform"] },
    }],
    Query[{ with = { "Transform" } }],
}, function(followers, parents)
    for _, e in ipairs(followers:iter_mut()) do
        local follow = e:get("transform/follow")
        local rotation = follow.rotation or { x = 0, y = 0, z = 0, w = 1 }
        local offset = follow.offset or { x = 0, y = 0, z = 0 }
        local parent = parents:get(e:get("ChildOf"))
        if parent ~= nil then
            local pt = parent:get("Transform")
            local undo = Quat.inverse(pt.rotation)
            local scale = pt.scale or { x = 1, y = 1, z = 1 }
            local turned = Quat.mul_vec3(undo, offset)
            e:patch({
                Transform = {
                    rotation = Quat.mul_quat(undo, rotation),
                    translation = {
                        x = unscale(turned.x, scale.x),
                        y = unscale(turned.y, scale.y),
                        z = unscale(turned.z, scale.z),
                    },
                },
            })
        end
    end
end):in_set("transform/follow"):before(TransformSystems.Propagate)
