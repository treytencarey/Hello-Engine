-- --host --headless
-- `avatar/ragdoll` on the Mixamo test model (`avatar/tests/fixtures`), each body this client's own,
-- standing on a floor whose top is at 0, its model 0.9 m below its origin and facing +Z, read where
-- the bones are after Bevy's propagation and against a copy that asks for nothing.
--
--   RD1 limp from standing: within 2 s the hips are below 0.4 m and still, no bone of any body lying
--       on the floor is more than 2 cm under it, every body but the top joined by an impulse joint,
--       and no finger bone has a body: each bone of a hand lies within its forearm's capsules
--   RD2 a body walking at 3 m/s along +Z: over the first 0.1 s limp, its hips go on along +Z more
--       than 2 m/s faster than a standing body's, which move less than 1 m/s as it topples
--   RD3 the copy with no request plays its clip: no bodies, its hips standing
--   RD4 inside its own fixed capsule, the limp hips fall as a free body's do in its first 0.25 s,
--       not pushed out, and lie low; the capsule's filters leave out the ragdoll's group while limp
--   RD5 `solid = false` on a body lying on the floor: within 1 s its hips are more than 1 m below it,
--       its bodies and their extra capsules with no group
--   RD6 the request removed and the body moved to a spawn point: still off the clip 0.1 s in, every
--       bone within 1 cm of the clip after the fade, no body left, the capsule's filters whole again
--   RD7 a limp body despawned leaves none of its bodies or their extra capsules
--   RD8 a hand request out of reach (the clavicle leaned) closing the fingers, then the body limp:
--       the request loses. The right hand stays where the ragdoll's forearm puts it, far from the
--       request's point, at the clip's rotation, its fingers too; each bone with a body stands at
--       its body, the leaned clavicle held (its tuning gives it no body of its own, so the plan for
--       this body is not the others'), so the right upper arm stands within 1.2 cm of its body;
--       the hand inside the forearm's capsule
--   RD9 a knee bends about the rig's axis alone: lying, each shin's turn from its thigh is about its
--       hinge, within 2 degrees
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Net = require("modules/core/net/shared/net.lua")
local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")

local suite = helpers.create_suite("AvatarRagdollSuite")

local FIXTURES = "modules/avatar/tests/fixtures/"
-- out of the arm's reach, so `avatar/arms` leans the clavicle toward it
local RIGHT = { x = -0.55, y = 0.5, z = 0.45 }
local CAPSULE = { capsule_y = { radius = 0.3, half_height = 0.5 } }

local function model()
    return { model = FIXTURES .. "humanoid_mixamo", scene = ".gltf#Scene0", clips = { idle = ".gltf#Animation0" } }
end

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    local own = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzrag" },
        ["core/net/sync"] = false,
    }):id()
    commands:spawn({
        Transform = { translation = { x = 0, y = -0.1, z = 0 } },
        RigidBody3d = "Fixed",
        Collider3d = { cuboid = { hx = 80, hy = 0.1, hz = 80 } },
    })
    local limp = { test = {} }
    local bodies = {
        { name = "limp", ragdoll = limp },
        { name = "walk", ragdoll = limp, extra = { RigidBody3d = "KinematicVelocityBased",
            Velocity3d = { linvel = { x = 0, y = 0, z = 3 }, angvel = { x = 0, y = 0, z = 0 } } } },
        { name = "capsule", ragdoll = limp, extra = { RigidBody3d = "Fixed", Collider3d = CAPSULE } },
        { name = "getup", ragdoll = limp, extra = { RigidBody3d = "Fixed", Collider3d = CAPSULE } },
        { name = "leave", ragdoll = limp },
        -- its clavicles merged into the chest (no bone turns enough to keep a short body), so the
        -- clavicle the request leans lies between the chest's body and the upper arm's
        { name = "hands", hands = { item = { right = { p = RIGHT, r = Quat.from_rotation_x(-math.pi / 2),
            curl = { 1, 1, 1, 1, 1 } } } }, extra = { ["avatar/ragdoll/tune"] = { turn = 4 } } },
        { name = "clip" },
    }
    for k, b in ipairs(bodies) do
        local bundle = {
            ["zz/body"] = { name = b.name },
            avatar = {},
            ["avatar/ragdoll"] = b.ragdoll,
            ["avatar/hands"] = b.hands,
            animation = model(),
            ["core/net/owner"] = own,
            ["core/net/sync"] = false,
            Transform = { translation = { x = 3 * k - 12, y = 0.9, z = -20 } },
        }
        for name, v in pairs(b.extra or {}) do bundle[name] = v end
        commands:spawn(bundle)
    end
end)

local function body(world, name)
    for _, e in ipairs(world:query({ with = { "zz/body" }, optional = { "avatar/rig", "avatar/rig/bones",
        "avatar/solver", "avatar/ragdoll", "avatar/ragdoll/bodies", "CollisionGroups3d", "Transform" } })) do
        if e:get("zz/body").name == name then return e end
    end
end

-- Each of a body's bones the rig knows, but its top: { name, role, world, own }.
local function bones(world, e)
    local out = {}
    for _, h in ipairs(world:query({ iter_many = e:get("avatar/rig/bones") or {}, with = { "avatar/rig/bone" } })) do
        local link = h:get("avatar/rig/bone")
        if link.role ~= "Top" then
            local node = world:get_entity(link.entity)
            out[#out + 1] = { name = link.name, role = link.role,
                world = node.GlobalTransform:compute_transform(), own = node:get("Transform") }
        end
    end
    return out
end

local function bone(world, e, role)
    for _, b in ipairs(bones(world, e)) do
        if b.role == role then return b.world end
    end
end

-- A bone found by name under a body, which needs no rig: for the copy that asks for nothing.
local function named(world, e, name)
    for _, id in ipairs(world:descendants(e:id())) do
        local ent = world:get_entity(id)
        if ent:has("Name") and ent:get("Name").name == name then
            return ent.GlobalTransform:compute_transform(), ent:get("Transform")
        end
    end
end

local function in_body(e, p)
    local t = e:get("Transform")
    return Quat.mul_vec3(Quat.inverse(t.rotation), Vec3.sub(p, t.translation))
end

-- The farthest any bone of `e` is from where the clip puts it on the copy, in each body's own space.
local function off_clip(world, e, copy)
    local worst, name = 0, "-"
    for _, b in ipairs(bones(world, e)) do
        local there = named(world, copy, b.name)
        if there then
            local d = Vec3.distance(in_body(e, b.world.translation), in_body(copy, there.translation))
            if d > worst then worst, name = d, b.name end
        end
    end
    return worst, name
end

-- The physics bodies linked to the body with this id, by rig role (by bone where it has none).
local function ragdoll_of(world, id)
    local out, n = {}, 0
    for _, b in ipairs(world:query({ with = { "avatar/ragdoll/of" }, optional = { "Transform" } })) do
        local of = b:get("avatar/ragdoll/of")
        if of.entity == id then
            out[of.role or of.bone] = { id = b:id(), of = of, t = b:get("Transform") }
            n = n + 1
        end
    end
    return out, n
end

local function joints(world)
    return #world:query({ with = { "avatar/ragdoll/of", "ImpulseJoint3d" } })
end

-- A point's distance from the segment a..b.
local function from_segment(p, a, b)
    local ab = Vec3.sub(b, a)
    local l2 = Vec3.dot(ab, ab)
    local k = l2 > 1e-12 and math.max(0, math.min(1, Vec3.dot(Vec3.sub(p, a), ab) / l2)) or 0
    return Vec3.distance(p, Vec3.add(a, Vec3.mul(ab, Vec3.splat(k))))
end

-- How far `q` turns off `axis` (radians): its swing once its twist about the axis is taken out.
local function off_axis(q, axis)
    local along = Vec3.dot({ x = q.x, y = q.y, z = q.z }, axis)
    local twist = { x = axis.x * along, y = axis.y * along, z = axis.z * along, w = q.w }
    local l = math.sqrt(twist.x ^ 2 + twist.y ^ 2 + twist.z ^ 2 + twist.w ^ 2)
    if l < 1e-9 then return math.pi end
    twist = Quat.normalize(twist)
    local swing = Quat.mul_quat(q, Quat.inverse(twist))
    return 2 * math.acos(math.min(1, math.abs(swing.w))), 2 * math.acos(math.min(1, math.abs(twist.w)))
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

-- Each body's hips from the frame its ragdoll appears, apart from the steps: where they were then,
-- 0.1 s and 0.25 s later, at least three frames apart (a long frame would read the pose before
-- the writer moved it).
local early = {}
app:add_systems(Update, { World, Commands }, function(world, commands)
    for _, name in ipairs({ "limp", "walk", "capsule", "hands" }) do
        local e = body(world, name)
        local hips = e and e:has("avatar/ragdoll/bodies") and bone(world, e, "Hips")
        if hips then
            local h = early[name]
            if h == nil then
                early[name] = { t0 = t, frames = 0, p0 = hips.translation }
            else
                h.frames = h.frames + 1
                if h.p1 == nil and t - h.t0 >= 0.1 and h.frames >= 3 then
                    h.p1, h.t1, h.frames = hips.translation, t, 0
                elseif h.p1 ~= nil and h.p2 == nil and t - h.t0 >= 0.25 and h.frames >= 3 then
                    h.p2 = hips.translation
                end
            end
        end
    end
    -- the hands body goes limp once its hand request holds the hand and closes the fingers outright
    local hands = body(world, "hands")
    local solver = hands and hands:get("avatar/solver")
    if solver and (solver.w_hand_r or 0) >= 1 and (solver.w_fingers_r or 0) >= 1 and not hands:has("avatar/ragdoll") then
        commands:entity(hands:id()):insert({ ["avatar/ragdoll"] = { test = {} } })
    end
end):in_set("zz/ragdoll_early")

local was, gone, mid = {}, {}, nil

step(function(world)
    for _, name in ipairs({ "limp", "walk", "capsule", "getup", "leave" }) do
        local e = body(world, name)
        if not (e and e:has("avatar/ragdoll/bodies")) then return false end
    end
    return true
end, function() end)
-- the hands body goes limp later, once its request holds the hand, and falls from its reach; 3 s
-- after, it lies still
step(function() return early.hands ~= nil and t - early.hands.t0 > 3 end, function(world)
    local hands = body(world, "hands")
    local hand = bone(world, hands, "RightHand").translation
    local forearm = ragdoll_of(world, hands:id()).RightLowerArm
    if forearm == nil then
        suite.assert_test("RD8_a_hand_request_on_a_limp_body_loses", false, "no body on the right forearm")
        return
    end
    local tip = Vec3.add(forearm.t.translation, Quat.mul_vec3(forearm.t.rotation, forearm.of.tip))
    -- the forearm's capsule carries the hand and its fingers
    local in_forearm = from_segment(hand, forearm.t.translation, tip) - forearm.of.radius
    local ht = hands:get("Transform")
    local asked = Vec3.add(ht.translation, Quat.mul_vec3(ht.rotation, RIGHT))
    -- the bones between bodies (the clavicle the request leaned) are held, so each bone with a body
    -- stands at its body's origin, where the joints meet (impulse joints give a few cm)
    local apart_most, apart_role = 0, "-"
    for role, b in pairs(ragdoll_of(world, hands:id())) do
        local d = Vec3.distance(bone(world, hands, role).translation, b.t.translation)
        if d > apart_most then apart_most, apart_role = d, role end
    end
    -- the leaned shoulder above all: let go of, the clip's clavicle moves it about 2 cm off its body
    local shoulder = Vec3.distance(bone(world, hands, "RightUpperArm").translation,
        ragdoll_of(world, hands:id()).RightUpperArm.t.translation)
    -- the hand keeps the clip's rotation under the forearm, not the request's, and the fingers the
    -- request closed are back at the clip's
    local turned = 0
    for _, b in ipairs(bones(world, hands)) do
        if b.role == "RightHand" or string.find(b.name, "RightHand%u") then
            local _, clip_own = named(world, body(world, "clip"), b.name)
            turned = math.max(turned, Quat.angle_between(b.own.rotation, clip_own.rotation))
        end
    end
    suite.assert_test("RD8_a_hand_request_on_a_limp_body_loses",
        in_forearm < 0 and Vec3.distance(hand, asked) > 0.1 and apart_most < 0.1 and shoulder < 0.012
            and turned < math.rad(1) and ragdoll_of(world, hands:id()).RightShoulder == nil,
        string.format("the hand %.4f inside the forearm's capsule's skin, %.3f from the request's point, %.2f deg off the clip's; %s %.4f from its body, the right upper arm %.4f; the clavicle's body %s",
            -in_forearm, Vec3.distance(hand, asked), math.deg(turned), apart_role, apart_most, shoulder,
            tostring(ragdoll_of(world, hands:id()).RightShoulder ~= nil)))
end)
step(after(2), function(world)
    was.limp = bone(world, body(world, "limp"), "Hips").translation
end)
step(after(0.2), function(world, commands)
    local limp = body(world, "limp")
    local hips = bone(world, limp, "Hips").translation
    local still = Vec3.distance(hips, was.limp)
    -- no bone under the floor on any body lying on it (a hand has no body of its own)
    local lowest, low_name = math.huge, "-"
    for _, name in ipairs({ "limp", "walk", "capsule", "hands" }) do
        for _, b in ipairs(bones(world, body(world, name))) do
            if b.world.translation.y < lowest then lowest, low_name = b.world.translation.y, name .. " " .. b.name end
        end
    end
    local parts, count = ragdoll_of(world, limp:id())
    -- a joint on every body but each ragdoll's top
    local joined = 0
    for _, name in ipairs({ "limp", "walk", "capsule", "getup", "leave", "hands" }) do
        local _, n = ragdoll_of(world, body(world, name):id())
        joined = joined + n - 1
    end
    local fingered = "-"
    for _, b in pairs(parts) do
        if string.find(b.of.bone, "Hand%u") then fingered = b.of.bone end
    end
    -- each bone of a hand within its forearm's capsule or one of the capsules more on it
    local outside, out_name = -math.huge, "-"
    for _, side in ipairs({ "Left", "Right" }) do
        local forearm = parts[side .. "LowerArm"]
        local spans = {}
        if forearm then
            local ft = forearm.t
            spans[1] = { a = ft.translation, b = Vec3.add(ft.translation, Quat.mul_vec3(ft.rotation, forearm.of.tip)), r = forearm.of.radius }
            for _, p in ipairs(world:query({ with = { "avatar/ragdoll/shape", "GlobalTransform", "ChildOf" } })) do
                if p:get("ChildOf") == forearm.id then
                    local g = p.GlobalTransform:compute_transform()
                    local shape = p:get("avatar/ragdoll/shape")
                    spans[#spans + 1] = { a = g.translation, b = Vec3.add(g.translation, Quat.mul_vec3(g.rotation, shape.tip)), r = shape.radius }
                end
            end
        end
        for _, b in ipairs(bones(world, limp)) do
            if string.find(b.name, side .. "Hand") then
                local near = math.huge
                for _, s in ipairs(spans) do near = math.min(near, from_segment(b.world.translation, s.a, s.b) - s.r) end
                if near > outside then outside, out_name = near, b.name end
            end
        end
    end
    suite.assert_test("RD1_limp_from_standing_the_hips_lie_low_and_still_and_no_bone_is_under_the_floor",
        hips.y < 0.4 and still < 0.02 and lowest > -0.02 and count > 1 and joints(world) == joined
            and fingered == "-" and outside < 0.015,
        string.format("hips at %.3f, moved %.4f in 0.2 s, lowest %s at %.3f, %d bodies, %d joints of %d, a finger's body %s; %s %.4f outside its forearm's capsules",
            hips.y, still, low_name, lowest, count, joints(world), joined, fingered, out_name, outside))

    -- each knee turns about its hinge alone
    local worst_off, worst_knee, folded = 0, "-", 0
    local knees = 0
    for _, name in ipairs({ "limp", "walk", "capsule", "hands" }) do
        local mine = ragdoll_of(world, body(world, name):id())
        for _, b in pairs(mine) do
            if b.of.hinge and (b.of.role == "LeftLowerLeg" or b.of.role == "RightLowerLeg") then
                local up
                for _, a in pairs(mine) do
                    if a.of.bone == b.of.above then up = a end
                end
                local q = Quat.mul_quat(Quat.inverse(up.t.rotation), b.t.rotation)
                local off, fold = off_axis(q, b.of.hinge)
                knees = knees + 1
                folded = math.max(folded, fold)
                if off > worst_off then worst_off, worst_knee = off, name .. " " .. b.of.role end
            end
        end
    end
    suite.assert_test("RD9_a_knee_bends_about_the_rigs_axis_alone",
        knees == 8 and worst_off < math.rad(2),
        string.format("%d knees on hinges, the most off its axis %s %.2f deg, the most folded %.1f deg",
            knees, worst_knee, math.deg(worst_off), math.deg(folded)))

    -- speeds over the first 0.1 s or more, as the frames fell
    local walk, still_one = early.walk, early.limp
    local walked = walk.p1 and (walk.p1.z - walk.p0.z) / (walk.t1 - walk.t0) or -1
    local stood = still_one.p1 and (still_one.p1.z - still_one.p0.z) / (still_one.t1 - still_one.t0) or 1
    suite.assert_test("RD2_a_walking_body_falls_forward",
        walked - stood > 2 and math.abs(stood) < 1,
        string.format("the hips went %.2f m/s along +Z over %.2f s; a standing body's %.2f m/s", walked,
            walk.t1 and walk.t1 - walk.t0 or -1, stood))

    local clip = body(world, "clip")
    local standing = named(world, clip, "mixamorig:Hips")
    suite.assert_test("RD3_the_copy_with_no_request_plays_its_clip",
        not clip:has("avatar/ragdoll/bodies") and standing ~= nil and standing.translation.y > 0.8,
        string.format("its hips at %.3f", standing and standing.translation.y or -1))

    -- pushed out of a capsule it starts inside, a body leaves at once; falling freely, it drops as
    -- the body with no capsule does
    local capsule = body(world, "capsule")
    local in_capsule = bone(world, capsule, "Hips").translation
    local c, l = early.capsule, early.limp
    local apart = Vec3.distance(Vec3.sub(c.p2, c.p0), Vec3.sub(l.p2, l.p0))
    local groups = capsule:get("CollisionGroups3d")
    suite.assert_test("RD4_inside_its_own_capsule_the_limp_body_is_not_pushed",
        in_capsule.y < 0.4 and apart < 0.02 and groups ~= nil and groups.filters ~= "ALL"
            and not string.find(groups.filters, "GROUP_32", 1, true),
        string.format("hips at %.3f; its first 0.25 s %.4f from the free body's; the capsule's filters %s",
            in_capsule.y, apart, groups and groups.filters or "none"))


    commands:entity(limp:id()):entry("avatar/ragdoll"):and_modify(function(r) r.test = { solid = false } end)
    local leave = body(world, "leave")
    for role, b in pairs(ragdoll_of(world, leave:id())) do gone[role] = b.id end
    for k, p in ipairs(world:query({ with = { "avatar/ragdoll/shape" } })) do
        if p:get("avatar/ragdoll/shape").entity == leave:id() then gone["shape" .. k] = p:id() end
    end
    commands:entity(leave:id()):despawn()
    local getup = body(world, "getup")
    commands:entity(getup:id()):entry("avatar/ragdoll"):and_modify(function(r) r.test = nil end)
    commands:entity(getup:id()):insert({ Transform = { translation = { x = 20, y = 0.9, z = 10 } } })
end)
step(after(0.1), function(world)
    mid = off_clip(world, body(world, "getup"), body(world, "clip"))
    local left = 0
    for _, id in pairs(gone) do
        if world:get_entity(id) ~= nil then left = left + 1 end
    end
    local n = 0
    for _ in pairs(gone) do n = n + 1 end
    suite.assert_test("RD7_a_limp_body_despawned_leaves_none_of_its_bodies", n > 1 and left == 0,
        string.format("%d of its %d bodies left", left, n))
end)
step(after(0.6), function(world)
    local getup = body(world, "getup")
    local worst, name = off_clip(world, getup, body(world, "clip"))
    local _, left = ragdoll_of(world, getup:id())
    local groups = getup:get("CollisionGroups3d")
    suite.assert_test("RD6_removed_the_body_fades_back_to_the_clip_and_leaves_no_body",
        mid > 0.01 and worst < 0.01 and left == 0 and not getup:has("avatar/ragdoll/bodies")
            and groups ~= nil and groups.filters == "ALL",
        string.format("0.1 s in %.4f off the clip; after the fade %s %.4f off, %d bodies, filters %s",
            mid, name, worst, left, groups and groups.filters or "none"))
end)
step(after(0.25), function(world)
    local limp = body(world, "limp")
    local hips = bone(world, limp, "Hips").translation
    local open = 0
    for _, name in ipairs({ "avatar/ragdoll/of", "avatar/ragdoll/shape" }) do
        for _, b in ipairs(world:query({ with = { name }, optional = { "CollisionGroups3d" } })) do
            local groups = b:get("CollisionGroups3d")
            if b:get(name).entity == limp:id() and (groups == nil or groups.memberships ~= "NONE") then
                open = open + 1
            end
        end
    end
    suite.assert_test("RD5_not_solid_the_body_falls_through_the_floor", hips.y < -1 and open == 0,
        string.format("hips at %.3f, %d bodies still solid", hips.y, open))
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("AvatarRagdollSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("RD0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("AvatarRagdollSuite")
    end
end):in_set("zz/ragdoll_drive")
