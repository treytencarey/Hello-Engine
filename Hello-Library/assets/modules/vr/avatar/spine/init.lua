-- The hips, spine, neck and head of a tracked body, from the tracked head alone. Reads its bones
-- through the body's rig handles (`avatar/rig`), and the body's size and floor from `avatar/solver`.
-- Client only, never synced: `vr/avatar` adds it with the first tracked pose and takes it off with
-- itself.
--
-- Turning the whole body with the headset makes it spin at every glance; turning only the head
-- makes an owl; putting the hips under the headset slides them forward at every lean. So the head's
-- turn from the body is split into yaw and the rest, each shared down the spine within limits, and
-- the hips hang below the head along the world's up.
--
-- A model faces its own way (glTF's +Z) and a headset looks down its -Z. The rig carries the model's
-- front in the hips' space and the head's rest rotation from a headset looking along it, so both
-- conventions meet there; the spine is turned from what the clip sampled this frame.
--
-- vr/avatar/spine = {
--     yaw_share, pitch_share = { <role> = <how much of the head's turn from the body each joint
--         takes>, for Spine, Chest, UpperChest, Neck and Head, shared out over the joints a rig has },
--     neck_yaw = <radians the head may turn from the body before the body turns with it>,
--     neck_pitch = <radians the head may nod or tilt from the body>,
-- }

local AnimationSystems = require("bevy::app::AnimationSystems")
local Quat = require("bevy::math::Quat")
local Skeleton = require("modules/avatar/shared/skeleton.lua")
local TransformHelper = require("bevy::transform::helper::TransformHelper")
local TransformSystems = require("bevy::transform::TransformSystems")
local Vec3 = require("bevy::math::Vec3")

local IDENTITY = { x = 0, y = 0, z = 0, w = 1 }

local function mine(own, e)
    return e:has("core/net/owner") and own:contains(e:get("core/net/owner"))
end

-- How high hips over `at` may stand: no higher than at rest, so a head above the model's eyes leaves
-- the feet on the floor rather than floating the body, and within each planted foot's reach
-- (`vr/avatar/legs/hold`), so a sway lowers the hips rather than lifting a foot.
local function highest(at, high, hold)
    local top = math.huge
    for _, r in ipairs(hold and hold.reach or {}) do
        local across = math.sqrt((at.x + r.from.x - r.foot.x) ^ 2 + (at.z + r.from.z - r.foot.z) ^ 2)
        if across < r.length then
            top = math.min(top, r.base + math.sqrt(r.length * r.length - across * across))
        end
    end
    if top == math.huge then
        return high
    end
    return math.min(high, hold.weight * top + (1 - hold.weight) * math.max(top, high))
end

local function solve(s, at, tune, head, body, weight, ctx)
    local hips = at.Hips
    local hb = s.bones[hips]
    local hips_world = Skeleton.world(s, hips)
    local hold = ctx.hold

    -- Down from the head by the rig's own hips-to-head length, along the world's up: a headset turns
    -- about the neck, far more than a spine bends, so its own up would swing the hips out at every
    -- nod. The lean is held to a third of that length, so a big lean bends rather than drags.
    local length = ctx.spine_len * ctx.size
    local place = Vec3.add(head.p, { x = 0, y = -length, z = 0 })
    local from = hold and hold.anchor or hips_world.translation
    local lean = Vec3.with_y(Vec3.sub(place, from), 0)
    if Vec3.length(lean) > length * 0.35 then
        lean = Vec3.mul(Vec3.normalize(lean), Vec3.splat(length * 0.35))
        place = Vec3.with_y(Vec3.add(from, lean), place.y)
    end
    local high = ctx.floor + hb.height * ctx.size
    local low = hold and hold.low or -math.huge
    place = Vec3.with_y(place, math.max(low, math.min(highest(place, high, hold), place.y)))
    if not ctx.keep then
        Skeleton.set_world_pos(s, hips, Vec3.lerp(hips_world.translation, place, weight))
    end

    -- The head's turn from where the body faces: yaw about the up, then the rest.
    local rel = Quat.mul_quat(Quat.inverse(body), head.r)
    local yaw = Quat.to_euler(rel, "YXZ")[1]
    local twist = Skeleton.clamp_angle(Quat.from_rotation_y(yaw), tune.neck_yaw)
    local swing = Skeleton.clamp_angle(Quat.mul_quat(Quat.inverse(Quat.from_rotation_y(yaw)), rel), tune.neck_pitch)

    -- The hips turn about the up until the model's front faces where the body does, keeping the
    -- clip's lean and sway.
    local sampled = Skeleton.world(s, hips).rotation
    local front = Quat.mul_vec3(sampled, hb.front)
    local want = Quat.mul_vec3(body, { x = 0, y = 0, z = -1 })
    local gap = Skeleton.wrap(math.atan(want.x, want.z) - math.atan(front.x, front.z))
    local turned = Quat.mul_quat(Quat.from_rotation_y(gap), sampled)
    Skeleton.set_world_rot(s, hips, Quat.slerp(sampled, turned, weight))

    local yaw_total, pitch_total = 0, 0
    for role, share in pairs(tune.yaw_share) do
        if at[role] then
            yaw_total = yaw_total + share
            pitch_total = pitch_total + tune.pitch_share[role]
        end
    end
    for _, role in ipairs({ "Spine", "Chest", "UpperChest", "Neck" }) do
        local i = at[role]
        if i then
            local current = Skeleton.world(s, i).rotation
            local part = Quat.mul_quat(
                Quat.slerp(IDENTITY, twist, tune.yaw_share[role] / yaw_total),
                Quat.slerp(IDENTITY, swing, tune.pitch_share[role] / pitch_total))
            -- `part` is in the body's frame: brought into the world's, then put on the left
            local in_world = Quat.mul_quat(body, Quat.mul_quat(part, Quat.inverse(body)))
            Skeleton.set_world_rot(s, i, Quat.slerp(current, Quat.normalize(Quat.mul_quat(in_world, current)), weight))
        end
    end

    -- The head follows the headset outright, through its rest rotation from a headset looking the
    -- model's way: a head bone's axes are the rig author's, and assigned the headset's rotation it
    -- would stand sideways.
    local current = Skeleton.world(s, at.Head).rotation
    Skeleton.set_world_rot(s, at.Head, Quat.slerp(current, Quat.normalize(Quat.mul_quat(head.r, s.bones[at.Head].from_look)), weight))
end

-- Motion, so it polls: the clip rewrites every bone each frame. After the clip and the legs' plan,
-- before the legs and arms, which hang from what this writes, and before propagation.
app:add_systems(PostUpdate, {
    Query[{
        with = { "vr/avatar/spine", "vr/avatar", "avatar/rig", "avatar/rig/bones", "avatar/solver", "vr/avatar/solver", "Transform" },
        without = { "avatar/rig/settle" },
        optional = { "vr/avatar/pose", "vr/avatar/pose/live", "vr/avatar/legs/hold", "animation/playing", "core/net/owner" },
    }],
    Query[{ with = { "avatar/rig/bone", "avatar/rig/spine" } }],
    Query[{ with = { Mut["Transform"] }, optional = { "ChildOf" }, without = { "vr/avatar", "animation/model" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    TransformHelper,
}, function(bodies, handles, nodes, own, helper)
    local function start(entity)
        return Skeleton.global(helper:compute_global_transform(entity)[1])
    end
    for _, body in ipairs(bodies:iter()) do
        local shared = body:get("avatar/solver")
        local memo = body:get("vr/avatar/solver")
        local pose = body:get("vr/avatar/pose/live") or body:get("vr/avatar/pose")
        if not shared.posed or pose == nil or pose.h == nil or memo.w_head == nil then
            goto next_body
        end
        do
            local list = handles:iter_many(body:get("avatar/rig/bones"))
            local ids, links = {}, {}
            for i, h in ipairs(list) do
                links[i] = h:get("avatar/rig/bone")
                ids[i] = links[i].entity
            end
            local rows = nodes:iter_many_mut(ids)
            if #rows ~= #list then
                goto next_body
            end
            local at, bones = {}, {}
            for i, link in ipairs(links) do
                at[link.role] = i
            end
            if at.Hips == nil or at.Head == nil then
                goto next_body
            end
            for i, row in ipairs(rows) do
                local t, part = row:get("Transform"), list[i]:get("avatar/rig/spine")
                bones[i] = {
                    entity = row:id(),
                    parent = row:get("ChildOf"),
                    up = links[i].up and at[links[i].up],
                    own = { translation = t.translation, rotation = t.rotation, scale = t.scale },
                    dir = links[i].dir,
                    front = part.front,
                    height = part.height,
                    from_look = part.from_look,
                }
            end
            local s = Skeleton.new(bones, start)
            local root = body:get("Transform")
            local tune = body:get("vr/avatar/spine")
            local avatar = body:get("vr/avatar")
            local playing = body:get("animation/playing")
            if memo.w_head > 0.001 then
                solve(s, at, tune, Skeleton.placed(root, pose.h), Skeleton.facing(root, pose.by).rotation,
                    memo.w_head * avatar.weights.torso, {
                        size = shared.size,
                        floor = shared.floor,
                        spine_len = body:get("avatar/rig").measure.spine_len,
                        hold = body:get("vr/avatar/legs/hold"),
                        -- crouching, the clip holds the hips; the spine, head and arms still follow
                        keep = playing ~= nil and playing.state == "crouch",
                    })
            end
            -- This client's own head collapses once it is tracked, after it has turned and every
            -- frame, as the clip writes its scale back. The body is one skinned mesh, so hiding by
            -- layer would take the arms too. A desktop player keeps its head.
            local hide = avatar.hide_head and mine(own, body) and memo.w_head > 0.5
            Skeleton.set_scale(s, at.Head, hide and 0.0001 or 1)
            for i in pairs(s.changed) do
                local own_t = bones[i].own
                local t = rows[i]:get_mut("Transform")
                t.translation, t.rotation, t.scale = own_t.translation, own_t.rotation, own_t.scale
            end
        end
        ::next_body::
    end
end):in_set("avatar/torso"):after("vr/avatar/legs/plan"):after("vr/avatar/solve"):after(AnimationSystems)
    :before(TransformSystems.Propagate)

return {
    defaults = {
        ["vr/avatar/spine"] = {
            yaw_share = { Spine = 0.10, Chest = 0.15, UpperChest = 0.15, Neck = 0.25, Head = 0.35 },
            pitch_share = { Spine = 0.05, Chest = 0.08, UpperChest = 0.12, Neck = 0.25, Head = 0.50 },
            neck_yaw = math.rad(55),
            neck_pitch = math.rad(45),
        },
    },
}
