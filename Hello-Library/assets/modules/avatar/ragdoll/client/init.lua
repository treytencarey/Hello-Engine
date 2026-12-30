-- A limp body on this client: while any asker holds an entry, the body's bones follow jointed
-- physics bodies spawned where they stood, over the clip and every other part; when the last entry
-- goes, the bones fade back and the bodies are despawned. Any skinned model: the bodies are chosen
-- and shaped from its mesh (`shared/plan.lua`), with a humanoid's joints when `avatar/rig` has read
-- it. Never synced: each client writes its own request from synced state, as `avatar/hands` works.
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
--     bone = <the name of the bone that follows this body>,
--     role = <that bone's rig role, when the rig has read it>,
--     top = <true on a body with none above it: its bone is placed there too>,
--     above = <the bone of the body it is joined to, none on a top>,
--     offset = <the bone's rotation in this body's space>,
--     tip = <the far end of the bone's span in this body's space; its head is the body's origin>,
--     radius = <its capsule's, in metres>,
--     hinge = <on a body joined by a hinge, its axis in the space of the body above>,
--     limits = <on a hinge, { min, max }: radians it turns each way from where it went limp>,
--     group = <the collision group it was spawned for>,
-- }: on each physics body, a relationship to the limp body (`avatar/ragdoll/bodies`) with
--     `linked_spawn`, so a despawned body takes its ragdoll
--
-- avatar/ragdoll/shape = {
--     entity = <the limp body>,
--     tip = <the far end of its span in its own space, from its origin>,
--     radius = <in metres>,
-- }: a capsule more on a physics body, a child of it (so it moves and goes with it): a merged branch
--     of bones lying outside the body's own capsule (a thumb on a forearm's body)
--
-- avatar/ragdoll/held = {
--     bones = { { entity, name, up = <the place in `bones` of the nearest bone above, nil at a
--         top> } } = <the skin's joints, parents first>,
--     rot = { [<bone name>] = <its local rotation as the body went limp> } = <the bones between two
--         physics bodies (a clavicle, the chest, the neck), held as they stood so the bodies' joints
--         meet where the bones do>,
--     rest = { [<bone name>] = <a top bone's local translation as the body first went limp> } = <where
--         the fade back takes it, as a clip that turns the bones alone never puts it back>,
--     plan = { source = "mesh" | "skeleton", ms = <the analysis's time>, bodies = <how many> },
-- }: kept from the start until the fade back ends
--
-- avatar/ragdoll/clip = {
--     rot = { [<bone name>] = <its local rotation as the clip left it this frame> },
-- }: the other bones with no physics body (hands, feet, fingers, twist bones), put back where the
--     clip had them under their parent
--
-- avatar/ragdoll/fade = {
--     left = <seconds of the fade back still to go>, time = <all of it>,
--     from = { [<bone name>] = { rotation, translation } } = <each bone's local pose as the body
--         went limp for the last time; translation on a top bone alone>,
-- }
--
-- avatar/ragdoll/plans = { [<the model's meshes and the tuning that shapes its bodies>] = <its plan,
--     `shared/plan.lua`'s> }: a Lua resource, each model analysed once, kept through a reload
--
-- avatar/ragdoll/joint = { axis, limits } | { x, y, z }: on a bone, the model's own limits for the
--     joint to the body above, as `tune.joints` takes them. Read from the component (a mod's, or
--     `gltf/mod_registry`'s from the bone's custom property) or else straight from the bone's glTF
--     extras under that key; `tune.joints` wins over it, and it wins over a rig role's preset.

local AnimationSystems = require("bevy::app::AnimationSystems")
local Assets = require("bevy::asset::Assets")
local Collider3d = require("bevy_rapier3d::geometry::Collider")
local ImpulseJoint3d = require("bevy_rapier3d::dynamics::ImpulseJoint")
local Mesh = require("bevy::mesh::Mesh")
local json = require("modules/core/dkjson.lua")
local Option = require("std::option::Option")
local Plan = require("modules/avatar/ragdoll/shared/plan.lua")
local Quat = require("bevy::math::Quat")
local RevoluteJointBuilder3d = require("bevy_rapier3d::dynamics::RevoluteJointBuilder")
local Skeleton = require("modules/avatar/shared/skeleton.lua")
local SkinnedMeshInverseBindposes = require("bevy::mesh::skinning::SkinnedMeshInverseBindposes")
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

local function groups_for(tune, solid)
    return solid and { memberships = tune.group, filters = "ALL" } or { memberships = "NONE", filters = "NONE" }
end

-- A capsule filling the span from `head` to `tip`, its rounded ends there (a ball on a short one).
local function capsule(head, tip, radius)
    local d = Vec3.sub(tip, head)
    local long = Vec3.length(d)
    if long < 1e-4 then
        return Collider3d.ball(radius)
    end
    local way = Vec3.mul(d, Vec3.splat(1 / long))
    local inset = Vec3.mul(way, Vec3.splat(math.min(radius, long / 2)))
    return Collider3d.capsule(Vec3.add(head, inset), Vec3.sub(tip, inset), radius)
end

-- A bone's own joint limits from its model: the component, else its glTF extras' key (a value that
-- is a string holding JSON is decoded, as `gltf/mod_registry` does). Nil when it has none or they
-- are not limits.
local function authored(node)
    if node:has("avatar/ragdoll/joint") then
        return Plan.joint(node:get("avatar/ragdoll/joint"))
    end
    local extras = node:has("GltfExtras") and node:get("GltfExtras").value
    if type(extras) ~= "string" or not string.find(extras, "avatar/ragdoll/joint", 1, true) then return nil end
    local decoded = json.decode(extras, 1, nil, nil, nil)
    local value = type(decoded) == "table" and decoded["avatar/ragdoll/joint"] or nil
    if type(value) == "string" then value = json.decode(value, 1, nil, nil, nil) end
    return Plan.joint(value)
end

-- A rig role's joint preset: its side left off, a chest as the spine, a neck as the head.
local KIND = { Chest = "Spine", UpperChest = "Spine", Neck = "Head" }
local function kind_of(role)
    if role == nil then return nil end
    local k = string.gsub(role, "^Left", "")
    k = string.gsub(k, "^Right", "")
    return KIND[k] or k
end

-- The ragdoll's tuning comes with the first request; a game's own stays. The plans' resource comes
-- with the first request too, and outlives a reload.
app:add_systems(First, {
    Query[{ added = { "avatar/ragdoll" } }],
    Commands,
}, function(added, commands)
    for _, e in ipairs(added:iter()) do
        commands:entity(e:id()):insert_if_new({ ["avatar/ragdoll/tune"] = {} })
    end
    if not added:is_empty() then
        commands:init_resource("avatar/ragdoll/plans", {})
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
            carrier:try_remove("avatar/ragdoll/held")
            carrier:try_remove("avatar/ragdoll/fade")
        end
    end
end):in_set("avatar/ragdoll/removed")

-- While limp, `solid` sets every physics body's groups.
app:add_systems(Update, {
    Query[{ changed = { "avatar/ragdoll" }, with = { "avatar/ragdoll", "avatar/ragdoll/tune", "avatar/ragdoll/bodies" } }],
    Query[{ with = { "avatar/ragdoll/of" }, optional = { "CollisionGroups3d" } }],
    Query[{ with = { "avatar/ragdoll/shape" }, optional = { "CollisionGroups3d" } }],
    Commands,
}, function(characters, bodies, shapes, commands)
    local function set(row, groups)
        local now = row:get("CollisionGroups3d")
        if now == nil or now.memberships ~= groups.memberships or now.filters ~= groups.filters then
            commands:entity(row:id()):insert({ CollisionGroups3d = groups })
        end
    end
    for _, e in ipairs(characters:iter()) do
        local any, solid = asked(e:get("avatar/ragdoll"))
        if any then
            local groups = groups_for(e:get("avatar/ragdoll/tune"), solid)
            for _, b in ipairs(bodies:iter_many(e:get("avatar/ragdoll/bodies"))) do set(b, groups) end
            for _, p in ipairs(shapes:iter()) do
                if p:get("avatar/ragdoll/shape").entity == e:id() then set(p, groups) end
            end
        end
    end
end):in_set("avatar/ragdoll/solid")

-- The skin's joints under a body, parents first, each { entity, name, up, node }, known by name as
-- every part of the ragdoll knows a bone; and for each mesh, its skin's k-th joint's place in that
-- list. Nil while any joint is missing. A joint with no name is no bone.
local function skeleton_of(meshes, nodes)
    local list, index, names = {}, {}, {}
    for mi, m in ipairs(meshes) do
        names[mi] = {}
        for k, j in ipairs(m:get("SkinnedMesh").joints) do
            local node = nodes:iter_many({ j })[1]
            if node == nil then return nil end
            local name = node:has("Name") and node:get("Name").name or nil
            names[mi][k] = name
            if name and index[name] == nil then
                list[#list + 1] = { entity = j, node = node, name = name }
                index[name] = #list
            end
        end
    end
    -- the nearest joint above each, through any node between
    for _, b in ipairs(list) do
        for _, above in ipairs(nodes:iter_many(nodes:iter_ancestors(b.entity))) do
            local i = above:has("Name") and index[above:get("Name").name]
            if i then
                b.up = i
                break
            end
        end
    end
    -- parents first
    local children, order = {}, {}
    for i = 1, #list do children[i] = {} end
    for i, b in ipairs(list) do
        if b.up then table.insert(children[b.up], i) end
    end
    local function walk(i)
        order[#order + 1] = i
        for _, c in ipairs(children[i]) do walk(c) end
    end
    for i, b in ipairs(list) do
        if b.up == nil then walk(i) end
    end
    local sorted, at = {}, {}
    for k, i in ipairs(order) do sorted[k], at[i] = list[i], k end
    for _, b in ipairs(sorted) do b.up = b.up and at[b.up] end
    local maps = {}
    for mi, skin in ipairs(names) do
        maps[mi] = {}
        for k, name in pairs(skin) do maps[mi][k] = at[index[name]] end
    end
    return sorted, maps
end

-- The plan's key: the model's meshes and the tuning that chooses and shapes the bodies, so the same
-- model tuned otherwise is planned again.
local function plan_key(meshes, tune)
    local keys = {}
    for _, m in ipairs(meshes) do keys[#keys + 1] = tostring(m:get("Mesh3d")) end
    table.sort(keys)
    keys[#keys + 1] = string.format("%s %s %s %s %s", tune.share, tune.min_length, tune.turn, tune.max_bodies, tune.percentile)
    return table.concat(keys, "|")
end

-- A packed attribute, as the engine answers it (`{ Float32x3 = s }`, the numbers little-endian), as
-- a table of numbers for each vertex, the form the planner takes. Nil for a format it doesn't read.
local function per_vertex(packed)
    local format, str = next(packed)
    local layout = ({ Float32x3 = { "<fff", 12 }, Float32x4 = { "<ffff", 16 }, Uint16x4 = { "<I2I2I2I2", 8 } })[format]
    if layout == nil then return nil end
    local out = {}
    for pos = 1, #str - layout[2] + 1, layout[2] do
        local v = { string.unpack(layout[1], str, pos) }
        v[#v] = nil
        out[#out + 1] = v
    end
    return out
end

-- A body's model planned: from its meshes, or from its skeleton where the meshes carry no vertex
-- data in the main world. Nil while a skin's bind poses are not loaded. A mesh is read in place,
-- through `get`, which marks nothing changed.
local function plan_for(meshes, bones, maps, mesh_assets, bindposes, tune)
    local started = os.clock()
    local model = { joints = {}, meshes = {} }
    for j, b in ipairs(bones) do
        model.joints[j] = { name = b.name, parent = b.up, world = b.node.GlobalTransform:compute_transform() }
    end
    local readable = true
    for mi, m in ipairs(meshes) do
        local skinned = m:get("SkinnedMesh")
        local poses = bindposes:get(skinned.inverse_bindposes)
        if poses == nil then return nil end
        local mesh = mesh_assets:get(m:get("Mesh3d"))
        local positions = mesh and mesh:attribute(Mesh.ATTRIBUTE_POSITION)
        local indices = mesh and mesh:attribute(Mesh.ATTRIBUTE_JOINT_INDEX)
        local weights = mesh and mesh:attribute(Mesh.ATTRIBUTE_JOINT_WEIGHT)
        positions = positions and per_vertex(positions)
        indices = indices and per_vertex(indices)
        weights = weights and per_vertex(weights)
        if positions and indices and weights then
            local map = maps[mi]
            model.meshes[#model.meshes + 1] = {
                positions = positions,
                indices = indices,
                weights = weights,
                joints = map,
                poses = poses,
            }
        else
            readable = false
        end
    end
    local plan = readable and #model.meshes > 0 and Plan.from_mesh(model, tune) or nil
    if plan == nil then
        plan = Plan.from_skeleton(model.joints, tune)
    end
    if plan == nil then return nil end
    plan.ms = (os.clock() - started) * 1000
    return plan
end

-- The start: on a request, once the body's model is there (and its rig has looked, where it has
-- one), a body per planned bone where it stood last frame (as drawn, so a body going limp again
-- mid-fade starts where it is seen), moving as the body moves, joined to the body above it by an
-- impulse joint. Every body starts with the limp body's rotation and its capsule turned inside it,
-- so each joint's frames meet unturned and its limits are about the pose it went limp in.
app:add_systems(Update, {
    Query[{
        with = { "avatar/ragdoll", "avatar/ragdoll/tune", "GlobalTransform" },
        without = { "avatar/ragdoll/bodies" },
        optional = { "avatar/rig", "avatar/rig/bones", "avatar/ragdoll/fade", "avatar/ragdoll/held", "Velocity3d",
            "Collider3d", "CollisionGroups3d" },
    }],
    Query[{ with = { "SkinnedMesh", "Mesh3d" } }],
    Query[{ with = { "GlobalTransform", "Transform" }, optional = { "Name", "GltfExtras", "avatar/ragdoll/joint" },
        without = { "avatar/ragdoll" } }],
    Query[{ with = { "avatar/rig/bone" }, optional = { "avatar/rig/arm", "avatar/rig/leg" } }],
    Res[Assets[Mesh]],
    Res[Assets[SkinnedMeshInverseBindposes]],
    Option[Res["avatar/ragdoll/plans"]],
    Commands,
}, function(characters, skinned, nodes, handles, mesh_assets, bindposes, plans, commands)
    if plans == nil then return end
    -- each model's plan, read once: the analysis goes over every vertex
    local known, learned = nil, false
    for _, e in ipairs(characters:iter()) do
        local tune = e:get("avatar/ragdoll/tune")
        local any, solid = asked(e:get("avatar/ragdoll"))
        local rig = e:get("avatar/rig")
        -- the rig looking: its joints are worth the wait
        if not any or (rig ~= nil and rig.ready == nil) then
            goto next_body
        end
        do
            local meshes = skinned:iter_many(skinned:iter_descendants(e:id()))
            if #meshes == 0 then goto next_body end
            local bones, maps = skeleton_of(meshes, nodes)
            if bones == nil or #bones == 0 then goto next_body end
            known = known or plans:get()
            local key = plan_key(meshes, tune)
            local plan = known[key]
            if plan == nil then
                plan = plan_for(meshes, bones, maps, mesh_assets, bindposes, tune)
                if plan == nil then goto next_body end
                known[key], learned = plan, true
            end

            -- each bone where it stands, and what the rig knows of it
            local by_name = {}
            for i, b in ipairs(bones) do
                local world = b.node.GlobalTransform:compute_transform()
                by_name[b.name] = { i = i, p = world.translation, r = world.rotation,
                    s = (world.scale.x + world.scale.y + world.scale.z) / 3, own = b.node:get("Transform").rotation }
            end
            if rig and rig.ready then
                for _, h in ipairs(handles:iter_many(e:get("avatar/rig/bones") or {})) do
                    local link = h:get("avatar/rig/bone")
                    local b = by_name[link.name]
                    if b then b.link, b.part = link, h:get("avatar/rig/arm") or h:get("avatar/rig/leg") end
                end
            end

            local look = e.GlobalTransform:compute_transform().rotation
            local unlook = Quat.inverse(look)
            local velocity = e:get("Velocity3d")
            local linvel = velocity and velocity.linvel or { x = 0, y = 0, z = 0 }
            local groups = groups_for(tune, solid)
            local spawned, ends = {}, {}
            for k, body in ipairs(plan.bodies) do
                local b = by_name[body.name]
                local up = body.up and plan.bodies[body.up]
                local parent = up and by_name[up.name]
                if b == nil or (up and not spawned[body.up]) then
                    goto next_part
                end
                do
                    local tip_world = Vec3.add(b.p, Quat.mul_vec3(b.r, Vec3.mul(body.tip, Vec3.splat(b.s))))
                    ends[k] = tip_world
                    local tip = Quat.mul_vec3(unlook, Vec3.sub(tip_world, b.p))
                    local radius = body.radius * b.s
                    local long = Vec3.length(tip)
                    -- the capsule fills the bone's span, its rounded ends at the head and the tip,
                    -- so it reaches no body it is not joined to past either joint
                    local collider = capsule({ x = 0, y = 0, z = 0 }, tip, radius)
                    local role = b.link and b.link.role
                    local of = {
                        entity = e:id(),
                        bone = body.name,
                        role = role,
                        top = up == nil,
                        above = up and up.name,
                        offset = Quat.normalize(Quat.mul_quat(unlook, b.r)),
                        tip = tip,
                        radius = radius,
                        group = tune.group,
                    }

                    local joint
                    if parent then
                        local anchor = Quat.mul_vec3(unlook, Vec3.sub(b.p, parent.p))
                        -- the game's limits for this bone, else the model's own
                        local own = Plan.joint(tune.joints and tune.joints[body.name])
                            or authored(bones[b.i].node)
                        local kind = kind_of(role)
                        local limits = kind and tune.limits[kind]
                        local up_kind = kind_of(parent.link and parent.link.role)
                        local hinge, folds
                        if own and own.axis then
                            hinge = Vec3.normalize(Quat.mul_vec3(b.r, own.axis))
                            -- the limits are about the bone's rest, as Blender's are: its fold from
                            -- there as it went limp, taken inside them, is where the joint starts
                            local fold = 0
                            if body.rest and up.rest then
                                fold = Plan.fold(up.rest, body.rest, parent.r, b.r, own.axis)
                                fold = math.max(own.limits[1], math.min(own.limits[2], fold))
                            end
                            folds = { own.limits[1] - fold, own.limits[2] - fold }
                        elseif own == nil and (kind == "LowerArm" or kind == "LowerLeg") and limits
                            and (up_kind == "UpperArm" or up_kind == "UpperLeg") and parent.part and parent.part.bend and parent.link.dir then
                            -- the hinge folds the way the rig says this limb bends; its rest is the
                            -- fold it went limp with, so the limits are taken from there
                            hinge = Vec3.normalize(Quat.mul_vec3(parent.r, Vec3.cross(parent.link.dir, parent.part.bend)))
                            local upper = Vec3.normalize(Vec3.sub(b.p, parent.p))
                            local lower = Vec3.normalize_or(Vec3.sub(tip_world, b.p), upper)
                            local fold = math.atan(Vec3.dot(Vec3.cross(upper, lower), hinge), Vec3.dot(upper, lower))
                            fold = math.max(limits[1], math.min(limits[2], fold))
                            folds = { limits[1] - fold, limits[2] - fold }
                        end
                        if hinge then
                            local axis = Quat.mul_vec3(unlook, hinge)
                            of.hinge = axis
                            of.limits = folds
                            joint = RevoluteJointBuilder3d.new(axis)
                                :local_anchor1(anchor)
                                :local_anchor2({ x = 0, y = 0, z = 0 })
                                :limits(folds)
                                :build()
                            joint:set_contacts_enabled(false)
                            joint = { RevoluteJoint = joint }
                        else
                            local cone = { -tune.cone, tune.cone }
                            local ball = own or (limits and limits.x and limits) or { x = cone, y = cone, z = cone }
                            joint = SphericalJointBuilder.new()
                                :local_anchor1(anchor)
                                :local_anchor2({ x = 0, y = 0, z = 0 })
                                :limits("AngX", ball.x or cone)
                                :limits("AngY", ball.y or cone)
                                :limits("AngZ", ball.z or cone)
                                :build()
                            joint:set_contacts_enabled(false)
                            joint = { SphericalJoint = joint }
                        end
                    end

                    local id = commands:spawn({
                        ["avatar/ragdoll/of"] = of,
                        ["core/net/sync"] = false,
                        Transform = { translation = b.p, rotation = look },
                        RigidBody3d = "Dynamic",
                        Collider3d = collider,
                        ColliderMassProperties3d = { Density = tune.density },
                        Damping3d = { linear_damping = tune.damping.linear, angular_damping = tune.damping.angular },
                        CollisionGroups3d = groups,
                        Velocity3d = { linvel = linvel, angvel = { x = 0, y = 0, z = 0 } },
                    }):id()
                    spawned[k] = id
                    for _, extra in ipairs(body.shapes or {}) do
                        local head = Quat.mul_vec3(unlook, Quat.mul_vec3(b.r, Vec3.mul(extra.head, Vec3.splat(b.s))))
                        local far = Quat.mul_vec3(unlook, Quat.mul_vec3(b.r, Vec3.mul(extra.tip, Vec3.splat(b.s))))
                        commands:spawn({
                            ["avatar/ragdoll/shape"] = { entity = e:id(), tip = Vec3.sub(far, head), radius = extra.radius * b.s },
                            ["core/net/sync"] = false,
                            ChildOf = id,
                            Transform = { translation = head },
                            Collider3d = capsule({ x = 0, y = 0, z = 0 }, Vec3.sub(far, head), extra.radius * b.s),
                            ColliderMassProperties3d = { Density = tune.density },
                            CollisionGroups3d = groups,
                        })
                    end
                    if joint then
                        commands:entity(id):insert({ ImpulseJoint3d = ImpulseJoint3d.new(spawned[body.up], joint) })
                    end
                end
                ::next_part::
            end

            -- the bones between a body and the one above it, held as they stand
            local has_body, held = {}, {}
            for k in pairs(spawned) do has_body[plan.bodies[k].name] = true end
            for k in pairs(spawned) do
                local body = plan.bodies[k]
                if body.up then
                    local i = bones[by_name[body.name].i].up
                    while i and not has_body[bones[i].name] do
                        held[bones[i].name] = by_name[bones[i].name].own
                        i = bones[i].up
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
            -- each top bone's place, or where an earlier start put it: the bodies of a limp a reload
            -- took, or an unfinished fade back (`held` stays until the fade ends)
            local before = e:get("avatar/ragdoll/held")
            local rest = {}
            for k in pairs(spawned) do
                local body = plan.bodies[k]
                if body.up == nil then
                    local name = body.name
                    rest[name] = before and before.rest and before.rest[name] or bones[by_name[name].i].node:get("Transform").translation
                end
            end
            if e:has("avatar/ragdoll/fade") then
                commands:entity(e:id()):remove("avatar/ragdoll/fade")
            end
            local list = {}
            for i, b in ipairs(bones) do list[i] = { entity = b.entity, name = b.name, up = b.up } end
            local count = 0
            for _ in pairs(spawned) do count = count + 1 end
            commands:entity(e:id()):insert({ ["avatar/ragdoll/held"] = {
                bones = list,
                rot = held,
                rest = rest,
                plan = { source = plan.source, ms = plan.ms, bodies = count },
            } })
        end
        ::next_body::
    end
    if learned then
        commands:insert_resource("avatar/ragdoll/plans", known)
    end
end):in_set("avatar/ragdoll/start")

-- Motion, so it polls: the clip rewrites every bone each frame. While a request stands, before any
-- part, the local rotation the clip gave each bone, so the writer can put the bones with no physics
-- body back over the parts.
app:add_systems(PostUpdate, {
    Query[{
        with = { "avatar/ragdoll", "avatar/ragdoll/held" },
        optional = { Mut["avatar/ragdoll/clip"] },
    }],
    Query[{ with = { "Transform" }, without = { "avatar/ragdoll", "avatar/ragdoll/of" } }],
    Commands,
}, function(characters, nodes, commands)
    for _, e in ipairs(characters:iter_mut()) do
        if not asked(e:get("avatar/ragdoll")) then
            goto next_body
        end
        do
            local bones = e:get("avatar/ragdoll/held").bones
            local ids = {}
            for i, b in ipairs(bones) do ids[i] = b.entity end
            local rot = {}
            local rows = nodes:iter_many(ids)
            if #rows == #bones then
                for i, row in ipairs(rows) do rot[bones[i].name] = row:get("Transform").rotation end
            end
            local clip = e:get_mut("avatar/ragdoll/clip")
            if clip then
                clip.rot = rot
            else
                commands:entity(e:id()):insert({ ["avatar/ragdoll/clip"] = { rot = rot } })
            end
        end
        ::next_body::
    end
end):in_set("avatar/ragdoll/clip"):after(AnimationSystems)
    :before("avatar/solve"):before("vr/avatar/pose/write"):before("vr/avatar/hands"):before("vr/avatar/grow")

-- Motion, so it polls. Last of every part, before propagation: each bone with a physics body turned
-- as that body is (a top bone placed there too), the bones between bodies held as they stood, and
-- every other bone put back at the clip's rotation under its parent. The last entry gone: the pose
-- kept, the bodies despawned, and each bone faded from that pose to what the clip and the parts give
-- it, a top bone to where it stood.
app:add_systems(PostUpdate, {
    Res[Time],
    Query[{
        with = { "avatar/ragdoll", "avatar/ragdoll/tune", "avatar/ragdoll/held", "Transform" },
        optional = { "avatar", "avatar/ragdoll/bodies", "avatar/rig/settle", "avatar/solver",
            Mut["avatar/ragdoll/fade"], "avatar/ragdoll/clip", "CollisionGroups3d" },
    }],
    Query[{ with = { Mut["Transform"] }, optional = { "ChildOf" }, without = { "avatar/ragdoll", "animation/model", "avatar/ragdoll/of" } }],
    Query[{ with = { "avatar/ragdoll/of", "Transform" } }],
    TransformHelper,
    Commands,
}, function(time, characters, nodes, bodies, helper, commands)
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
            local kept = e:get("avatar/ragdoll/held")
            local list = kept.bones
            local avatar = e:get("avatar")
            local out_time = avatar and avatar.fade and avatar.fade.out_time or e:get("avatar/ragdoll/tune").fade
            local ids = {}
            for i, b in ipairs(list) do ids[i] = b.entity end
            local rows = nodes:iter_many_mut(ids)
            -- a far or unseen body's bones are left to the clip; its bodies still fall
            local solver = e:get("avatar/solver")
            local whole = #rows == #list and #list > 0
            local posed = whole and (solver == nil or solver.posed) and not e:has("avatar/rig/settle")
            if live and posed then
                local bones = {}
                for i, row in ipairs(rows) do
                    local t = row:get("Transform")
                    bones[i] = {
                        entity = row:id(),
                        parent = row:get("ChildOf"),
                        up = list[i].up,
                        own = { translation = t.translation, rotation = t.rotation, scale = t.scale },
                    }
                end
                local s = Skeleton.new(bones, start)
                local placed = {}
                for _, b in ipairs(bodies:iter_many(e:get("avatar/ragdoll/bodies"))) do
                    local of = b:get("avatar/ragdoll/of")
                    placed[of.bone] = { t = b:get("Transform"), offset = of.offset, top = of.top }
                end
                local clip = e:get("avatar/ragdoll/clip")
                local rot = clip and clip.rot or {}
                local held = kept.rot
                for i, b in ipairs(list) do
                    local p = placed[b.name]
                    if p then
                        if p.top then
                            Skeleton.set_world_pos(s, i, p.t.translation)
                        end
                        Skeleton.set_world_rot(s, i, Quat.mul_quat(p.t.rotation, p.offset))
                    elseif held[b.name] or rot[b.name] then
                        Skeleton.set_local_rot(s, i, held[b.name] or rot[b.name])
                    end
                end
                for i in pairs(s.changed) do
                    local own = bones[i].own
                    local t = rows[i]:get_mut("Transform")
                    t.translation, t.rotation, t.scale = own.translation, own.rotation, own.scale
                end
                if ending then
                    local from = {}
                    for i, b in ipairs(list) do
                        local own = bones[i].own
                        from[b.name] = { rotation = own.rotation, translation = placed[b.name] and placed[b.name].top and own.translation or nil }
                    end
                    commands:entity(e:id()):insert({ ["avatar/ragdoll/fade"] = { left = out_time, time = out_time, from = from } })
                end
            elseif fade and not live then
                local left = fade.left - dt
                if posed then
                    local k = math.max(0, math.min(1, 1 - left / math.max(fade.time, 1e-6)))
                    for i, b in ipairs(list) do
                        local from = fade.from[b.name]
                        if from then
                            local t = rows[i]:get_mut("Transform")
                            t.rotation = Quat.slerp(from.rotation, t.rotation, k)
                            if from.translation then
                                t.translation = Vec3.lerp(from.translation, kept.rest[b.name] or t.translation, k)
                            end
                        end
                    end
                end
                -- done, or its model spawned again under it
                if left <= 0 or not whole then
                    commands:entity(e:id()):remove("avatar/ragdoll/fade")
                    commands:entity(e:id()):try_remove("avatar/ragdoll/held")
                else
                    e:get_mut("avatar/ragdoll/fade").left = left
                end
            end
            if ending then
                for _, b in ipairs(e:get("avatar/ragdoll/bodies")) do
                    commands:entity(b):try_despawn()
                end
                commands:entity(e:id()):try_remove("avatar/ragdoll/clip")
                if not posed then
                    commands:entity(e:id()):try_remove("avatar/ragdoll/held")
                end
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
