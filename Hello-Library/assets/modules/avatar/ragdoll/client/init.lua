-- A limp body on this client: while any asker holds an entry, the body's limbs follow jointed
-- physics bodies spawned where the bones stood, over the clip and every other avatar part; when the
-- last entry goes, the bones fade back and the bodies are despawned. Never synced: each client
-- writes its own request from synced state, as `avatar/hands` works.
--
-- avatar/ragdoll = {
--     [<asker>] = {
--         solid = <false lets the bodies fall through the world; any entry's false wins>,
--     },
-- }: standing requests, each asker writing and removing its own key
--
-- avatar/ragdoll/tune: see `shared/init.lua`
--
-- avatar/ragdoll/of = {
--     entity = <the limp body>,
--     role = <the rig role whose bone follows this body>,
--     offset = <the bone's rotation in this body's space>,
--     tip = <the next joint in this body's space, the far end of its capsule; its near end is the
--         body's origin, the bone's head>,
--     group = <the collision group it was spawned for>,
-- }: on each physics body, a relationship to the limp body (`avatar/ragdoll/bodies`) with
--     `linked_spawn`, so a despawned body takes its ragdoll
--
-- avatar/ragdoll/palm = { entity = <the limp body> }: a collider over the hand (a box round its
--     fingers, or a ball on a hand with none), a child of its forearm's physics body (so it goes
--     with it), keeping the hand, which has no body of its own, on the floor rather than through it
--
-- avatar/ragdoll/held = {
--     revision = <the rig this was read for>,
--     rot = { [<bone name>] = <its local rotation as the body went limp> },
-- }: the bones between two physics bodies (a clavicle, the chest, the neck), held as they stood so
--     the bodies' joints meet where the bones do
--
-- avatar/ragdoll/clip = {
--     revision = <the rig this was read for>,
--     rot = { [<bone name>] = <its local rotation as the clip left it this frame> },
-- }: the other bones with no physics body (hands, feet, fingers, twist bones), put back where the
--     clip had them under their parent
--
-- avatar/ragdoll/fade = {
--     left = <seconds of the fade back still to go>,
--     revision = <the rig this was kept for>,
--     from = { [<bone name>] = { rotation, translation } } = <each bone's local pose as the body
--         went limp for the last time; translation on the hips alone>,
-- }

local AnimationSystems = require("bevy::app::AnimationSystems")
local Collider3d = require("bevy_rapier3d::geometry::Collider")
local ImpulseJoint3d = require("bevy_rapier3d::dynamics::ImpulseJoint")
local Quat = require("bevy::math::Quat")
local RevoluteJointBuilder3d = require("bevy_rapier3d::dynamics::RevoluteJointBuilder")
local Skeleton = require("modules/avatar/shared/skeleton.lua")
local SphericalJointBuilder = require("bevy_rapier3d::dynamics::SphericalJointBuilder")
local Time = require("bevy::time::Time")
local TransformHelper = require("bevy::transform::helper::TransformHelper")
local TransformSystems = require("bevy::transform::TransformSystems")
local Vec3 = require("bevy::math::Vec3")

-- Groups read back as one string of names ("GROUP_1|GROUP_31", "ALL", "NONE"); a body with none
-- has Rapier's default, every group.
local function group_set(value)
    local set = {}
    for name in string.gmatch(value or "ALL", "[%w_]+") do
        if name == "ALL" then
            for k = 1, 32 do set[k] = true end
        else
            local k = tonumber(string.match(name, "^GROUP_(%d+)$"))
            if k then set[k] = true end
        end
    end
    return set
end

local function group_names(set)
    local names = {}
    for k = 1, 32 do
        if set[k] then names[#names + 1] = "GROUP_" .. k end
    end
    if #names == 32 then return "ALL" end
    if #names == 0 then return "NONE" end
    return table.concat(names, "|")
end

-- The body's own filters with the ragdoll's group put back, or nil when it is there already. Only
-- the ragdoll's bodies are members of that group, so putting it back into filters another mod has
-- since narrowed (a fall's NONE) lets nothing else through.
local function let_back(groups, group)
    local k = tonumber(string.match(group, "^GROUP_(%d+)$"))
    local filters = group_set(groups.filters)
    if k == nil or filters[k] then return nil end
    filters[k] = true
    return { memberships = groups.memberships, filters = group_names(filters) }
end

local function asked(requests)
    local any, solid = false, true
    for _, entry in pairs(requests) do
        if type(entry) == "table" then
            any = true
            if entry.solid == false then solid = false end
        end
    end
    return any, solid
end

-- The ragdoll's tuning comes with the first request; a game's own stays.
app:add_systems(First, {
    Query[{ added = { "avatar/ragdoll" } }],
    Commands,
}, function(added, commands)
    for _, e in ipairs(added:iter()) do
        commands:entity(e:id()):insert_if_new({ ["avatar/ragdoll/tune"] = {} })
    end
end):in_set("avatar/ragdoll/init")

-- `avatar/ragdoll` taken off a body that stays (`avatar` going takes it): its physics bodies go at
-- once, with no fade, and the body's own filters let the ragdoll's group back. A despawned body
-- takes its physics bodies by `linked_spawn`.
app:add_systems(First, {
    Query[{ removed = { "avatar/ragdoll" }, optional = { "avatar/ragdoll/bodies", "CollisionGroups3d" } }],
    Query[{ with = { "avatar/ragdoll/of" } }],
    Commands,
}, function(removed, bodies, commands)
    for _, e in ipairs(removed:iter()) do
        local carrier = commands:get_entity(e:id())
        if carrier ~= nil then
            local group
            for _, b in ipairs(bodies:iter_many(e:get("avatar/ragdoll/bodies") or {})) do
                group = group or b:get("avatar/ragdoll/of").group
                commands:entity(b:id()):try_despawn()
            end
            local groups = e:get("CollisionGroups3d")
            local back = group and groups and let_back(groups, group)
            if back then
                carrier:insert({ CollisionGroups3d = back })
            end
            carrier:try_remove("avatar/ragdoll/clip")
        end
    end
end):in_set("avatar/ragdoll/removed")

-- The start: on a request, once the rig is found, a body per limb where its bone stood last frame
-- (as drawn, so a body going limp again mid-fade starts where it is seen), moving as the body
-- moves, joined to the body above it by an impulse joint. Every body starts with the limp body's
-- rotation and its capsule turned inside it, so each joint's frames meet unturned and its limits
-- are about the pose it went limp in. While limp, `solid` sets the groups.
app:add_systems(Update, {
    Query[{
        ["or"] = {
            changed = { "avatar/ragdoll", "avatar/rig", "avatar/ragdoll/tune" },
            added = { "avatar/ragdoll/clip" },
        },
        with = { "avatar/ragdoll", "avatar/ragdoll/tune", "avatar/rig", "GlobalTransform" },
        optional = { "avatar/rig/bones", "avatar/ragdoll/bodies", "avatar/ragdoll/fade", "avatar/solver",
            "avatar/ragdoll/clip", "Velocity3d", "Collider3d", "CollisionGroups3d" },
    }],
    Query[{ with = { "avatar/rig/bone" }, optional = { "avatar/rig/arm", "avatar/rig/leg", "avatar/rig/finger" } }],
    Query[{ with = { "GlobalTransform", "Transform" }, without = { "avatar/ragdoll" } }],
    Query[{ with = { "avatar/ragdoll/of" }, optional = { "CollisionGroups3d" } }],
    Query[{ with = { "avatar/ragdoll/palm" }, optional = { "CollisionGroups3d" } }],
    Commands,
}, function(characters, handles, nodes, bodies, palms, commands)
    for _, e in ipairs(characters:iter()) do
        local tune = e:get("avatar/ragdoll/tune")
        local any, solid = asked(e:get("avatar/ragdoll"))
        local groups = solid and { memberships = tune.group, filters = "ALL" } or { memberships = "NONE", filters = "NONE" }
        if not any then
            goto next_body
        end
        if e:has("avatar/ragdoll/bodies") then
            for _, b in ipairs(bodies:iter_many(e:get("avatar/ragdoll/bodies"))) do
                local now = b:get("CollisionGroups3d")
                if now == nil or now.memberships ~= groups.memberships or now.filters ~= groups.filters then
                    commands:entity(b:id()):insert({ CollisionGroups3d = groups })
                end
            end
            for _, p in ipairs(palms:iter()) do
                local now = p:get("CollisionGroups3d")
                if p:get("avatar/ragdoll/palm").entity == e:id() and (now == nil
                    or now.memberships ~= groups.memberships or now.filters ~= groups.filters) then
                    commands:entity(p:id()):insert({ CollisionGroups3d = groups })
                end
            end
            goto next_body
        end
        local clip = e:get("avatar/ragdoll/clip")
        if not e:get("avatar/rig").ready or clip == nil or clip.revision ~= e:get("avatar/rig").revision then
            goto next_body
        end
        do
            local at, fingers = {}, { left = {}, right = {} }
            for _, h in ipairs(handles:iter_many(e:get("avatar/rig/bones") or {})) do
                local link = h:get("avatar/rig/bone")
                local node = nodes:iter_many({ link.entity })[1]
                local finger = h:get("avatar/rig/finger")
                if node and finger and fingers[finger.side] then
                    local list = fingers[finger.side]
                    list[#list + 1] = link.role
                end
                if node then
                    local world = node.GlobalTransform:compute_transform()
                    local own = node:get("Transform")
                    at[link.role] = { link = link, part = h:get("avatar/rig/arm") or h:get("avatar/rig/leg"),
                        p = world.translation, r = world.rotation, scale = world.scale, own = own.rotation,
                        t = own.translation, s = own.scale }
                end
            end
            local torso = at.Spine and "Spine" or "Chest"
            local neck = at.Neck or at.Head
            if not (at.Hips and at[torso] and at.Head and neck) then
                goto next_body
            end
            local solver = e:get("avatar/solver")
            local size = solver and solver.size or 1
            local function along(b)
                return Vec3.add(b.p, Vec3.mul(Quat.mul_vec3(b.r, b.link.dir or { x = 0, y = 1, z = 0 }), Vec3.splat((b.link.len or 0) * size)))
            end
            -- each body runs from its bone's head to the next joint: the torso (`Spine`, or `Chest` on
            -- a rig with no spine) to the neck, the head along its own length
            local plan = {
                { role = "Hips", kind = "Hips", tip = at[torso].p },
                { role = torso, kind = "Spine", tip = neck.p },
                { role = "Head", kind = "Head", tip = (at.Head.link.len or 0) > 0.01 and along(at.Head)
                    or Vec3.add(at.Head.p, Vec3.mul(Vec3.normalize_or(Vec3.sub(at.Head.p, neck.p), { x = 0, y = 1, z = 0 }), Vec3.splat(0.2 * size))) },
            }
            local next_joint = { UpperArm = "LowerArm", LowerArm = "Hand", UpperLeg = "LowerLeg", LowerLeg = "Foot" }
            -- the limbs, a parent's before its children's
            for _, role in ipairs({ "LeftUpperArm", "LeftLowerArm", "RightUpperArm", "RightLowerArm",
                "LeftUpperLeg", "LeftLowerLeg", "RightUpperLeg", "RightLowerLeg" }) do
                local side, kind = string.match(role, "^(%u%l+)(%u.*)$")
                local b = at[role]
                if b and b.link.dir then
                    local below = at[side .. next_joint[kind]]
                    local tip = below and below.p or along(b)
                    -- a forearm carries the hand's collider, laid as the hand will lie: at the
                    -- clip's rotation under the forearm. A box round the wrist and the finger bones
                    -- (as they stand, in the hand's space), padded by a finger's thickness; a hand
                    -- with no fingers found, a ball halfway along it.
                    local palm
                    local hand = kind == "LowerArm" and below
                    if hand then
                        local lie = Quat.mul_quat(b.r, clip.rot[hand.link.name] or hand.own)
                        -- each finger bone where the clip puts it, in the hand's space and metres:
                        -- down its chain from the hand, each bone's own offset turned by the
                        -- clip's rotations above it
                        local placed = { [hand.link.role] = { p = { x = 0, y = 0, z = 0 }, r = { x = 0, y = 0, z = 0, w = 1 }, s = hand.scale } }
                        local function place(role)
                            if placed[role] ~= nil then return placed[role] end
                            local bone = at[role]
                            local up = bone and bone.link.up and place(bone.link.up)
                            if not up then
                                placed[role] = false
                                return false
                            end
                            placed[role] = {
                                p = Vec3.add(up.p, Quat.mul_vec3(up.r, Vec3.mul(up.s, bone.t))),
                                r = Quat.mul_quat(up.r, clip.rot[bone.link.name] or bone.own),
                                s = Vec3.mul(up.s, bone.s),
                            }
                            return placed[role]
                        end
                        local lo, hi, found = { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 0 }, false
                        for _, role in ipairs(fingers[string.lower(side)] or {}) do
                            local q = place(role)
                            if q then
                                lo, hi, found = Vec3.min(lo, q.p), Vec3.max(hi, q.p), true
                            end
                        end
                        if found then
                            local pad = 0.015 * size
                            local half = Vec3.add(Vec3.mul(Vec3.sub(hi, lo), Vec3.splat(0.5)), Vec3.splat(pad))
                            local middle = Vec3.mul(Vec3.add(hi, lo), Vec3.splat(0.5))
                            palm = { at = Vec3.add(tip, Quat.mul_vec3(lie, middle)), rotation = lie, half = half }
                        else
                            local len = ((hand.link.len or 0) > 0.01 and hand.link.len or 0.18) * size
                            local way = Quat.mul_vec3(lie, hand.link.dir or { x = 0, y = 1, z = 0 })
                            palm = { at = Vec3.add(tip, Vec3.mul(Vec3.normalize_or(way, { x = 0, y = 1, z = 0 }), Vec3.splat(len / 2))),
                                rotation = lie }
                        end
                    end
                    plan[#plan + 1] = { role = role, kind = kind, tip = tip, palm = palm }
                end
            end
            local planned = {}
            for _, item in ipairs(plan) do planned[item.role] = item end
            -- the body above a body's bone, and the bones between them held as they stand; a limb
            -- whose upper bone found no body has none below it either
            local held = {}
            local function above(role)
                local r = at[role].link.up
                while r and not planned[r] do
                    if at[r] then held[at[r].link.name] = at[r].own end
                    r = at[r] and at[r].link.up
                end
                return r
            end

            local look = e.GlobalTransform:compute_transform().rotation
            local unlook = Quat.inverse(look)
            local velocity = e:get("Velocity3d")
            local linvel = velocity and velocity.linvel or { x = 0, y = 0, z = 0 }
            local spawned = {}
            for _, item in ipairs(plan) do
                local b = at[item.role]
                local parent = item.role ~= "Hips" and above(item.role)
                if item.role == "Hips" or (parent and spawned[parent]) then
                    local tip = Quat.mul_vec3(unlook, Vec3.sub(item.tip, b.p))
                    local radius = tune.radius[item.kind]
                    -- the near cap ends at the joint rather than reaching past it into the bodies
                    -- around it that it is not joined to (a thigh's top and the torso's bottom)
                    local near = Vec3.mul(Vec3.normalize_or(tip, { x = 0, y = 1, z = 0 }), Vec3.splat(math.min(radius, Vec3.length(tip) / 2)))
                    local id = commands:spawn({
                        ["avatar/ragdoll/of"] = {
                            entity = e:id(),
                            role = item.role,
                            offset = Quat.normalize(Quat.mul_quat(unlook, b.r)),
                            tip = tip,
                            group = tune.group,
                        },
                        ["core/net/sync"] = false,
                        Transform = { translation = b.p, rotation = look },
                        RigidBody3d = "Dynamic",
                        Collider3d = Collider3d.capsule(near, tip, radius),
                        ColliderMassProperties3d = { Density = tune.density },
                        Damping3d = { linear_damping = tune.damping.linear, angular_damping = tune.damping.angular },
                        CollisionGroups3d = groups,
                        Velocity3d = { linvel = linvel, angvel = { x = 0, y = 0, z = 0 } },
                    }):id()
                    spawned[item.role] = id
                    if item.palm then
                        commands:spawn({
                            ["avatar/ragdoll/palm"] = { entity = e:id() },
                            ["core/net/sync"] = false,
                            ChildOf = id,
                            Transform = {
                                translation = Quat.mul_vec3(unlook, Vec3.sub(item.palm.at, b.p)),
                                rotation = Quat.normalize(Quat.mul_quat(unlook, item.palm.rotation)),
                            },
                            Collider3d = item.palm.half
                                and Collider3d.cuboid(item.palm.half.x, item.palm.half.y, item.palm.half.z)
                                or Collider3d.ball(tune.radius.Hand),
                            ColliderMassProperties3d = { Density = tune.density },
                            CollisionGroups3d = groups,
                        })
                    end
                    if parent then
                        local p = at[parent]
                        local anchor = Quat.mul_vec3(unlook, Vec3.sub(b.p, p.p))
                        local limits = tune.limits[item.kind]
                        local bend = p.part and p.part.bend
                        local joint
                        if (item.kind == "LowerArm" or item.kind == "LowerLeg") and bend and p.link.dir then
                            -- the hinge folds the way the rig says this limb bends; its rest is the
                            -- fold it went limp with, so the limits are taken from there
                            local hinge = Vec3.normalize(Quat.mul_vec3(p.r, Vec3.cross(p.link.dir, bend)))
                            local upper = Vec3.normalize(Vec3.sub(b.p, p.p))
                            local lower = Vec3.normalize_or(Vec3.sub(item.tip, b.p), upper)
                            local fold = math.atan(Vec3.dot(Vec3.cross(upper, lower), hinge), Vec3.dot(upper, lower))
                            fold = math.max(limits[1], math.min(limits[2], fold))
                            joint = RevoluteJointBuilder3d.new(Quat.mul_vec3(unlook, hinge))
                                :local_anchor1(anchor)
                                :local_anchor2({ x = 0, y = 0, z = 0 })
                                :limits({ limits[1] - fold, limits[2] - fold })
                                :build()
                            joint:set_contacts_enabled(false)
                            joint = { RevoluteJoint = joint }
                        else
                            local ball = tune.limits[item.kind] or tune.limits.Head
                            joint = SphericalJointBuilder.new()
                                :local_anchor1(anchor)
                                :local_anchor2({ x = 0, y = 0, z = 0 })
                                :limits("AngX", ball.x or tune.limits.Head.x)
                                :limits("AngY", ball.y or tune.limits.Head.y)
                                :limits("AngZ", ball.z or tune.limits.Head.z)
                                :build()
                            joint:set_contacts_enabled(false)
                            joint = { SphericalJoint = joint }
                        end
                        commands:entity(id):insert({ ImpulseJoint3d = ImpulseJoint3d.new(spawned[parent], joint) })
                    end
                end
            end
            -- the body's own colliders leave the ragdoll's group out while it is limp
            if e:has("Collider3d") then
                local own = e:get("CollisionGroups3d")
                local filters = group_set(own and own.filters)
                local k = tonumber(string.match(tune.group, "^GROUP_(%d+)$"))
                if k and filters[k] then
                    filters[k] = nil
                    commands:entity(e:id()):insert({ CollisionGroups3d = {
                        memberships = own and own.memberships or "ALL",
                        filters = group_names(filters),
                    } })
                end
            end
            if e:has("avatar/ragdoll/fade") then
                commands:entity(e:id()):remove("avatar/ragdoll/fade")
            end
            commands:entity(e:id()):insert({ ["avatar/ragdoll/held"] = { revision = e:get("avatar/rig").revision, rot = held } })
        end
        ::next_body::
    end
end):in_set("avatar/ragdoll/start")

-- Motion, so it polls: the clip rewrites every bone each frame. While a request stands, before any
-- part, the local rotation the clip gave each bone, so the start can lay each hand's ball where the
-- hand will lie and the writer can put the bones with no physics body back over the parts.
app:add_systems(PostUpdate, {
    Query[{
        with = { "avatar/ragdoll", "avatar/rig", "avatar/rig/bones" },
        optional = { Mut["avatar/ragdoll/clip"] },
    }],
    Query[{ with = { "avatar/rig/bone" } }],
    Query[{ with = { "Transform" }, without = { "avatar", "avatar/ragdoll/of" } }],
    Commands,
}, function(characters, handles, nodes, commands)
    for _, e in ipairs(characters:iter_mut()) do
        if not asked(e:get("avatar/ragdoll")) then
            goto next_body
        end
        do
            local rot = {}
            for _, h in ipairs(handles:iter_many(e:get("avatar/rig/bones"))) do
                local link = h:get("avatar/rig/bone")
                local node = link.role ~= "Top" and nodes:iter_many({ link.entity })[1]
                if node then
                    rot[link.name] = node:get("Transform").rotation
                end
            end
            local revision = e:get("avatar/rig").revision
            local clip = e:get_mut("avatar/ragdoll/clip")
            if clip then
                clip.rot, clip.revision = rot, revision
            else
                commands:entity(e:id()):insert({ ["avatar/ragdoll/clip"] = { rot = rot, revision = revision } })
            end
        end
        ::next_body::
    end
end):in_set("avatar/ragdoll/clip"):after(AnimationSystems)
    :before("avatar/solve"):before("vr/avatar/pose/write"):before("vr/avatar/hands"):before("vr/avatar/grow")

-- Motion, so it polls. Last of the avatar's parts, before propagation: each limb bone from its
-- physics body, the hips placed there too, the bones between bodies held as they stood, and every
-- other bone the rig knows put back at the clip's rotation under its parent. The last entry gone:
-- the pose kept, the bodies despawned, and
-- each bone faded from that pose to what the clip and the parts give it.
app:add_systems(PostUpdate, {
    Res[Time],
    Query[{
        with = { "avatar/ragdoll", "avatar/ragdoll/tune", "avatar", "avatar/rig", "Transform" },
        optional = { "avatar/ragdoll/bodies", "avatar/rig/bones", "avatar/rig/settle", "avatar/solver",
            Mut["avatar/ragdoll/fade"], "avatar/ragdoll/clip", "avatar/ragdoll/held", "CollisionGroups3d" },
    }],
    Query[{ with = { "avatar/rig/bone" } }],
    Query[{ with = { Mut["Transform"] }, optional = { "ChildOf" }, without = { "avatar", "animation/model", "avatar/ragdoll/of" } }],
    Query[{ with = { "avatar/ragdoll/of", "Transform" } }],
    TransformHelper,
    Commands,
}, function(time, characters, handles, nodes, bodies, helper, commands)
    local dt = time:delta_secs()
    local function start(entity)
        return Skeleton.global(helper:compute_global_transform(entity)[1])
    end
    for _, e in ipairs(characters:iter_mut()) do
        local live = e:has("avatar/ragdoll/bodies")
        local fade = e:get("avatar/ragdoll/fade")
        if not live and fade == nil then
            goto next_body
        end
        do
            local any = asked(e:get("avatar/ragdoll"))
            local ending = live and not any
            local rig = e:get("avatar/rig")
            local solver = e:get("avatar/solver")
            local out_time = e:get("avatar").fade.out_time
            local list = handles:iter_many(e:get("avatar/rig/bones") or {})
            local links, ids = {}, {}
            for i, h in ipairs(list) do
                links[i] = h:get("avatar/rig/bone")
                ids[i] = links[i].entity
            end
            local rows = nodes:iter_many_mut(ids)
            -- a far or unseen body's bones are left to the clip; its bodies still fall
            local posed = solver and solver.posed and not e:has("avatar/rig/settle") and #rows == #list and #list > 0
            if live and posed then
                local at, bones = {}, {}
                for i, link in ipairs(links) do at[link.role] = i end
                for i, row in ipairs(rows) do
                    local t = row:get("Transform")
                    bones[i] = {
                        entity = row:id(),
                        parent = row:get("ChildOf"),
                        up = links[i].up and at[links[i].up],
                        own = { translation = t.translation, rotation = t.rotation, scale = t.scale },
                    }
                end
                local s = Skeleton.new(bones, start)
                local placed = {}
                for _, b in ipairs(bodies:iter_many(e:get("avatar/ragdoll/bodies"))) do
                    local of = b:get("avatar/ragdoll/of")
                    placed[of.role] = { t = b:get("Transform"), offset = of.offset }
                end
                local clip = e:get("avatar/ragdoll/clip")
                local rot = clip and clip.revision == rig.revision and clip.rot or {}
                local kept = e:get("avatar/ragdoll/held")
                local held = kept and kept.revision == rig.revision and kept.rot or {}
                for i, link in ipairs(links) do
                    local p = placed[link.role]
                    if p then
                        if link.role == "Hips" then
                            Skeleton.set_world_pos(s, i, p.t.translation)
                        end
                        Skeleton.set_world_rot(s, i, Quat.mul_quat(p.t.rotation, p.offset))
                    elseif link.role ~= "Top" and (held[link.name] or rot[link.name]) then
                        Skeleton.set_local_rot(s, i, held[link.name] or rot[link.name])
                    end
                end
                for i in pairs(s.changed) do
                    local own = bones[i].own
                    local t = rows[i]:get_mut("Transform")
                    t.translation, t.rotation, t.scale = own.translation, own.rotation, own.scale
                end
                if ending then
                    local from = {}
                    for i, link in ipairs(links) do
                        if link.role ~= "Top" then
                            local own = bones[i].own
                            from[link.name] = { rotation = own.rotation, translation = link.role == "Hips" and own.translation or nil }
                        end
                    end
                    commands:entity(e:id()):insert({ ["avatar/ragdoll/fade"] = {
                        left = out_time, revision = rig.revision, from = from,
                    } })
                end
            elseif fade and not live then
                local left = fade.left - dt
                if posed and fade.revision == rig.revision then
                    local k = math.max(0, math.min(1, 1 - left / out_time))
                    for i, link in ipairs(links) do
                        local from = fade.from[link.name]
                        if from then
                            local t = rows[i]:get_mut("Transform")
                            t.rotation = Quat.slerp(from.rotation, t.rotation, k)
                            if from.translation then
                                t.translation = Vec3.lerp(from.translation, t.translation, k)
                            end
                        end
                    end
                end
                if left <= 0 or fade.revision ~= rig.revision then
                    commands:entity(e:id()):remove("avatar/ragdoll/fade")
                else
                    e:get_mut("avatar/ragdoll/fade").left = left
                end
            end
            if ending then
                for _, b in ipairs(e:get("avatar/ragdoll/bodies")) do
                    commands:entity(b):try_despawn()
                end
                commands:entity(e:id()):try_remove("avatar/ragdoll/clip")
                local groups = e:get("CollisionGroups3d")
                local back = groups and let_back(groups, e:get("avatar/ragdoll/tune").group)
                if back then
                    commands:entity(e:id()):insert({ CollisionGroups3d = back })
                end
            end
        end
        ::next_body::
    end
end):in_set("avatar/ragdoll"):after("avatar/solve"):after("avatar/torso"):after("avatar/arms")
    :after("avatar/fingers"):after("vr/avatar/legs"):after(AnimationSystems):before(TransformSystems.Propagate)

return {
    relationships = {
        ["avatar/ragdoll/of"] = { target = "avatar/ragdoll/bodies", linked_spawn = true },
    },
}
