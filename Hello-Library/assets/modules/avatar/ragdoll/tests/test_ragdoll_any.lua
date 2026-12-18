-- --host --headless
-- `avatar/ragdoll` on models that are no humanoid, and the bodies' shape from the mesh. Each body
-- this client's own, standing on a floor whose top is at 0. The four-legged test model
-- (`avatar/tests/fixtures/quadruped.gltf`, a box round each bone) stands on its paws at its origin,
-- facing +Z; its copy `quadruped_wide.gltf` has every box twice as wide about the same bones.
--
--   AQ1 the four-legged model with no `avatar` goes limp: more than one body, planned from its mesh,
--       each paw with its own (short, but turned off its shin), no rig on it; within 3 s its pelvis
--       lies below 0.4 m and still, and no bone is more than 2 cm under the floor
--   AQ2 the wide copy's bodies are on the same bones, each at least 1.5 times as thick
--   AQ3 the analysis of the Mixamo test model takes less than 50 ms (printed)
--   AQ4 with no mesh to read, the skeleton's plan: a body to each bone that is long enough, each
--       with a body below it a quarter as thick as it is long
--   AQ5 the request removed from a four-legged body, which has no `avatar`: it fades back over its
--       `tune.fade`, and once that is over no body is left, and every bone stands where the copy
--       that asks for nothing has it, within 1 cm (its pelvis too, which its clip does not move)
--   AQ6 the model's own joint limits: each hind shin carries a hinge in its glTF extras
--       (`avatar/ragdoll/joint`, about its x, -1.2 to 0.3 from rest). The dog's hind shins are on
--       hinges with those limits and its fore shins are not; the copy that went limp crouched (its
--       hind shins at -0.6 from rest) has them from where it crouched (-0.6 to 0.9); on the wide copy
--       a game's `tune.joints` (left) and a component a mod put on the bone (right) win over the
--       extras with a ball; settled, each of the dog's hind shins is off its axis by less than 2
--       degrees and within its limits from rest, give or take 0.05
--   AQ7 the fold from rest about an axis, plain math
--   AQ9 plain math: a bone long enough with a body below it on its line keeps a body of its own at
--       any share of the vertices (an upper arm skinned mostly to its twist bones), so the body below
--       hangs from it; a bone as light and as long with nothing below it gets none
--   AQ8 the client file reloaded while the dog and the human lie limp: the reload takes the physics
--       bodies and extra capsules it spawned, and each body gets as many new ones, none doubled; the
--       plan is not analysed again (the same `ms`), the top bone's place for the fade back is kept,
--       and each lies low still
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Net = require("modules/core/net/shared/net.lua")
local Plan = require("modules/avatar/ragdoll/shared/plan.lua")
local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")

local suite = helpers.create_suite("AvatarRagdollAnySuite")

local FIXTURES = "modules/avatar/tests/fixtures/"

local function four_legged(name)
    return { model = FIXTURES .. name, scene = ".gltf#Scene0", clips = { idle = ".gltf#Animation0" },
        offset = { x = 0, y = 0, z = 0 } }
end

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    local own = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzany" },
        ["core/net/sync"] = false,
    }):id()
    commands:spawn({
        Transform = { translation = { x = 0, y = -0.1, z = 0 } },
        RigidBody3d = "Fixed",
        Collider3d = { cuboid = { hx = 80, hy = 0.1, hz = 80 } },
    })
    local limp = { test = {} }
    local crouched = four_legged("quadruped")
    crouched.clips = { idle = ".gltf#Animation1" }
    local bodies = {
        { name = "dog", animation = four_legged("quadruped"), ragdoll = limp },
        { name = "wide", animation = four_legged("quadruped_wide"), ragdoll = limp,
            tune = { joints = { hind_shin_l = { x = { -0.2, 0.2 }, y = { -0.2, 0.2 }, z = { -0.2, 0.2 } } } } },
        { name = "getup", animation = four_legged("quadruped"), ragdoll = limp },
        { name = "still", animation = four_legged("quadruped") },
        { name = "human", animation = { model = FIXTURES .. "humanoid_mixamo", scene = ".gltf#Scene0",
            clips = { idle = ".gltf#Animation0" } }, ragdoll = limp, avatar = {}, y = 0.9 },
        { name = "crouch", animation = crouched },
    }
    for k, b in ipairs(bodies) do
        commands:spawn({
            ["zz/body"] = { name = b.name },
            avatar = b.avatar,
            ["avatar/ragdoll"] = b.ragdoll,
            ["avatar/ragdoll/tune"] = b.tune,
            animation = b.animation,
            ["core/net/owner"] = own,
            ["core/net/sync"] = false,
            Transform = { translation = { x = 3 * k - 9, y = b.y or 0.02, z = -20 } },
        })
    end
end)

local function body(world, name)
    for _, e in ipairs(world:query({ with = { "zz/body" }, optional = { "avatar", "avatar/rig", "avatar/ragdoll", "avatar/ragdoll/tune",
        "avatar/ragdoll/bodies", "avatar/ragdoll/held", "avatar/ragdoll/fade", "Transform" } })) do
        if e:get("zz/body").name == name then return e end
    end
end

-- Each named node under a body: { name, world, own, id }.
local function nodes(world, e)
    local out = {}
    for _, id in ipairs(world:descendants(e:id())) do
        local ent = world:get_entity(id)
        if ent:has("Name") and ent:has("GlobalTransform") then
            out[#out + 1] = { name = ent:get("Name").name, id = id,
                world = ent.GlobalTransform:compute_transform(), own = ent:get("Transform") }
        end
    end
    return out
end

local function named(world, e, name)
    for _, n in ipairs(nodes(world, e)) do
        if n.name == name then return n end
    end
end

-- The physics bodies of the body with this id, by bone.
local function ragdoll_of(world, id)
    local out, n = {}, 0
    for _, b in ipairs(world:query({ with = { "avatar/ragdoll/of" }, optional = { "Transform" } })) do
        local of = b:get("avatar/ragdoll/of")
        if of.entity == id then
            out[of.bone] = { id = b:id(), of = of, t = b:get("Transform") }
            n = n + 1
        end
    end
    return out, n
end

local function in_body(e, p)
    local t = e:get("Transform")
    return Quat.mul_vec3(Quat.inverse(t.rotation), Vec3.sub(p, t.translation))
end

-- A mod's own limits on the wide copy's right hind shin, put there as its scene lands (after
-- Update), so before the ragdoll's start reads them.
local marked = false
app:add_systems(First, { World, Commands }, function(world, commands)
    if marked then return end
    local wide = body(world, "wide")
    local shin = wide and named(world, wide, "hind_shin_r")
    if shin then
        commands:entity(shin.id):insert({ ["avatar/ragdoll/joint"] = { x = { -0.2, 0.2 }, y = { -0.2, 0.2 }, z = { -0.2, 0.2 } } })
        marked = true
    end
end)

-- How far a body turns about `axis` (in the space of the body above) and off it.
local function off_axis(q, axis)
    local along = Vec3.dot({ x = q.x, y = q.y, z = q.z }, axis)
    local twist = { x = axis.x * along, y = axis.y * along, z = axis.z * along, w = q.w }
    local l = math.sqrt(twist.x ^ 2 + twist.y ^ 2 + twist.z ^ 2 + twist.w ^ 2)
    if l < 1e-9 then return math.pi end
    twist = Quat.normalize(twist)
    local swing = Quat.mul_quat(q, Quat.inverse(twist))
    return 2 * math.acos(math.min(1, math.abs(swing.w)))
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

local was = {}

step(function(world)
    for _, name in ipairs({ "dog", "wide", "getup", "human" }) do
        local e = body(world, name)
        if not (e and e:has("avatar/ragdoll/bodies")) then return false end
    end
    return true
end, function(world, commands)
    -- crouched by its clip by now, it goes limp
    commands:entity(body(world, "crouch"):id()):insert({ ["avatar/ragdoll"] = { test = {} } })
end)
step(after(3), function(world)
    was.pelvis = named(world, body(world, "dog"), "pelvis").world.translation
end)
step(after(0.2), function(world, commands)
    local dog = body(world, "dog")
    local pelvis = named(world, dog, "pelvis").world.translation
    local still = Vec3.distance(pelvis, was.pelvis)
    local lowest, low_name = math.huge, "-"
    for _, name in ipairs({ "dog", "wide" }) do
        for _, n in ipairs(nodes(world, body(world, name))) do
            if n.world.translation.y < lowest then lowest, low_name = n.world.translation.y, name .. " " .. n.name end
        end
    end
    local parts, count = ragdoll_of(world, dog:id())
    local paws = 0
    for bone in pairs(parts) do
        if string.find(bone, "_paw_") then paws = paws + 1 end
    end
    local held = dog:get("avatar/ragdoll/held")
    suite.assert_test("AQ1_a_four_legged_model_with_no_avatar_goes_limp",
        count > 1 and paws == 4 and held.plan.source == "mesh" and not dog:has("avatar") and not dog:has("avatar/rig")
            and pelvis.y < 0.4 and still < 0.02 and lowest > -0.02,
        string.format("%d bodies from its %s, %d paws with one, avatar %s, rig %s; the pelvis at %.3f, moved %.4f in 0.2 s; lowest %s at %.3f",
            count, held.plan.source, paws, tostring(dog:has("avatar")), tostring(dog:has("avatar/rig")), pelvis.y, still, low_name, lowest))

    local narrow, wide = ragdoll_of(world, dog:id()), ragdoll_of(world, body(world, "wide"):id())
    local same, thinnest, thin_bone, n = true, math.huge, "-", 0
    for bone, b in pairs(narrow) do
        local w = wide[bone]
        if w == nil then
            same = false
        else
            n = n + 1
            local k = w.of.radius / b.of.radius
            if k < thinnest then thinnest, thin_bone = k, bone end
        end
    end
    for bone in pairs(wide) do
        if narrow[bone] == nil then same = false end
    end
    suite.assert_test("AQ2_the_wide_copy_has_thicker_bodies_bone_for_bone",
        same and n > 1 and thinnest >= 1.5,
        string.format("%d bones in both, the same set %s; the least thickened %s at %.2f times",
            n, tostring(same), thin_bone, thinnest))

    local human = body(world, "human"):get("avatar/ragdoll/held")
    print(string.format("[avatar/ragdoll] the Mixamo test model's analysis: %.1f ms, %d bodies, from its %s",
        human.plan.ms, human.plan.bodies, human.plan.source))
    suite.assert_test("AQ3_the_humanoid_analysis_takes_under_50_ms",
        human.plan.source == "mesh" and human.plan.ms < 50,
        string.format("%.1f ms from its %s", human.plan.ms, human.plan.source))

    -- the skeleton's plan, from the bones as they stand
    local joints, index = {}, {}
    local list = nodes(world, dog)
    for _, n in ipairs(list) do index[n.id] = n end
    for _, n in ipairs(list) do
        if n.name ~= "Body" and n.name ~= "Quadruped" then
            joints[#joints + 1] = n
            index[n.id].j = #joints
        end
    end
    local plain = {}
    for j, n in ipairs(joints) do
        local parent = world:get_entity(n.id):get("ChildOf")
        plain[j] = { name = n.name, parent = index[parent] and index[parent].j, world = n.world }
    end
    local plan = Plan.from_skeleton(plain, dog:get("avatar/ragdoll/tune"))
    local quarter, worst = true, "-"
    for _, b in ipairs(plan and plan.bodies or {}) do
        local below = false
        for _, c in ipairs(plan.bodies) do
            if c.up and plan.bodies[c.up] == b then below = true end
        end
        local long = Vec3.length(b.tip)
        if below and math.abs(b.radius - 0.25 * long) > 1e-4 then quarter, worst = false, b.name end
    end
    suite.assert_test("AQ4_with_no_mesh_the_skeleton_shapes_the_bodies",
        plan ~= nil and plan.source == "skeleton" and #plan.bodies > 1 and quarter,
        string.format("%d bodies from the %s; %s not a quarter as thick as long", plan and #plan.bodies or 0,
            plan and plan.source or "-", worst))

    -- the model's own limits
    local X = { x = 1, y = 0, z = 0 }
    local I = { x = 0, y = 0, z = 0, w = 1 }
    local function near(limits, lo, hi)
        return limits ~= nil and math.abs(limits[1] - lo) < 0.02 and math.abs(limits[2] - hi) < 0.02
    end
    local function show(b)
        if b == nil then return "none" end
        if b.of.hinge == nil then return "ball" end
        return string.format("hinge %.2f..%.2f", b.of.limits[1], b.of.limits[2])
    end
    local crouch = body(world, "crouch")
    local bent = ragdoll_of(world, crouch:id())
    local wides = ragdoll_of(world, body(world, "wide"):id())
    local ok = parts.fore_shin_l and parts.fore_shin_r and parts.fore_shin_l.of.hinge == nil and parts.fore_shin_r.of.hinge == nil
        and wides.hind_shin_l and wides.hind_shin_l.of.hinge == nil and wides.hind_shin_r and wides.hind_shin_r.of.hinge == nil
    local worst_off, worst_fold, report = 0, 0, {}
    for _, side in ipairs({ "l", "r" }) do
        local shin, thigh = parts["hind_shin_" .. side], parts["hind_thigh_" .. side]
        local bent_shin = bent["hind_shin_" .. side]
        ok = ok and shin and thigh and shin.of.hinge and near(shin.of.limits, -1.2, 0.3)
            and bent_shin and bent_shin.of.hinge and near(bent_shin.of.limits, -0.6, 0.9)
        if shin and thigh and shin.of.hinge then
            local q = Quat.mul_quat(Quat.inverse(thigh.t.rotation), shin.t.rotation)
            worst_off = math.max(worst_off, off_axis(q, shin.of.hinge))
            local fold = Plan.fold(I, I, named(world, dog, "hind_thigh_" .. side).world.rotation,
                named(world, dog, "hind_shin_" .. side).world.rotation, X)
            local past = math.max(-1.2 - fold, fold - 0.3, 0)
            if past > worst_fold then worst_fold = past end
            report[#report + 1] = string.format("%s folded %.2f", side, fold)
        end
    end
    suite.assert_test("AQ6_the_models_own_joint_limits",
        ok and worst_off < math.rad(2) and worst_fold < 0.05,
        string.format("dog hind %s / %s, fore %s / %s; crouched hind %s / %s; wide hind %s / %s; off its axis %.2f deg, %s, past its limits %.3f",
            show(parts.hind_shin_l), show(parts.hind_shin_r), show(parts.fore_shin_l), show(parts.fore_shin_r),
            show(bent.hind_shin_l), show(bent.hind_shin_r), show(wides.hind_shin_l), show(wides.hind_shin_r),
            math.deg(worst_off), table.concat(report, ", "), worst_fold))

    local turned = Quat.from_axis_angle(Vec3.normalize({ x = 0, y = 1, z = 1 }), 0.7)
    local up = Quat.from_axis_angle({ x = 0, y = 0, z = 1 }, 0.4)
    local folds = {
        Plan.fold(I, I, I, Quat.from_axis_angle(X, -0.6), X),
        -- the same turn from a rest that was turned already, in a space turned again
        Plan.fold(up, Quat.mul_quat(up, turned), Quat.mul_quat(up, up),
            Quat.mul_quat(Quat.mul_quat(up, up), Quat.mul_quat(turned, Quat.from_axis_angle(X, 0.5))), X),
    }
    suite.assert_test("AQ7_the_fold_from_rest",
        math.abs(folds[1] + 0.6) < 1e-4 and math.abs(folds[2] - 0.5) < 1e-4,
        string.format("%.4f (-0.6), %.4f (0.5)", folds[1], folds[2]))

    -- a bone in a straight line up y: `base` and `tip` heavy, `link` between them long but with
    -- a vertex in three hundred, `tag` off the base as light and as far, with nothing below it
    local heads = { base = 0, link = 0.5, tip = 1.0, tag = 0.2 }
    local spec = { { "base", nil, 300, 0.5 }, { "link", 1, 2, 0.5 }, { "tip", 2, 300, 0.5 }, { "tag", 1, 2, 0.3 } }
    local model = { joints = {}, meshes = { { positions = {}, indices = {}, weights = {}, joints = {}, poses = {} } } }
    local mesh = model.meshes[1]
    for k, b in ipairs(spec) do
        local y = heads[b[1]]
        model.joints[k] = { name = b[1], parent = b[2] }
        mesh.joints[k] = k
        mesh.poses[k] = { x_axis = { x = 1, y = 0, z = 0 }, y_axis = { x = 0, y = 1, z = 0 },
            z_axis = { x = 0, y = 0, z = 1 }, w_axis = { x = 0, y = -y, z = 0 } }
        for v = 1, b[3] do
            local a = v / b[3] * 2 * math.pi
            mesh.positions[#mesh.positions + 1] = { 0.05 * math.cos(a), y + b[4] * v / b[3], 0.05 * math.sin(a) }
            mesh.indices[#mesh.indices + 1] = { k - 1, 0, 0, 0 }
            mesh.weights[#mesh.weights + 1] = { 1, 0, 0, 0 }
        end
    end
    local chosen = Plan.from_mesh(model, { share = 0.01, min_length = 0.08, turn = 0.8, max_bodies = 24, percentile = 0.9 })
    local by, names = {}, {}
    for i, b in ipairs(chosen.bodies) do by[b.name], names[#names + 1] = i, b.name end
    local tip = by.tip and chosen.bodies[by.tip]
    suite.assert_test("AQ9_a_light_bone_between_bodies_keeps_one",
        by.link ~= nil and tip ~= nil and tip.up == by.link and by.tag == nil,
        string.format("bodies %s; the tip hangs from %s", table.concat(names, " "),
            tostring(tip and tip.up and chosen.bodies[tip.up].name)))

    local getup = body(world, "getup")
    commands:entity(getup:id()):entry("avatar/ragdoll"):and_modify(function(r) r.test = nil end)
    was.fade = getup:get("avatar/ragdoll/tune").fade
end)
-- Bevy's clock takes a long frame as a quarter second at most, so the fade is waited for rather
-- than timed here
step(function(world)
    local getup = body(world, "getup")
    if getup:has("avatar/ragdoll/fade") then was.fade_time = getup:get("avatar/ragdoll/fade").time end
    return t - mark > was.fade and not getup:has("avatar/ragdoll/fade")
end, function(world)
    local getup, still = body(world, "getup"), body(world, "still")
    local worst, name = 0, "-"
    for _, n in ipairs(nodes(world, getup)) do
        local there = named(world, still, n.name)
        if there then
            local d = Vec3.distance(in_body(getup, n.world.translation), in_body(still, there.world.translation))
            if d > worst then worst, name = d, n.name end
        end
    end
    local _, left = ragdoll_of(world, getup:id())
    suite.assert_test("AQ5_released_it_stands_as_its_clip_has_it",
        was.fade_time == was.fade and left == 0 and not getup:has("avatar/ragdoll/bodies")
            and not getup:has("avatar/ragdoll/held") and worst < 0.01,
        string.format("faded over %s s of its %s; %d bodies left, held %s; %s %.4f from the still copy's",
            tostring(was.fade_time), tostring(was.fade), left, tostring(getup:has("avatar/ragdoll/held")), name, worst))
end)

-- The physics bodies and extra capsules of a body, as a list of ids.
local function parts_of(world, e)
    local ids = {}
    for _, b in pairs((ragdoll_of(world, e:id()))) do ids[#ids + 1] = b.id end
    for _, s in ipairs(world:query({ with = { "avatar/ragdoll/shape" } })) do
        if s:get("avatar/ragdoll/shape").entity == e:id() then ids[#ids + 1] = s:id() end
    end
    return ids
end

local CLIENT_FILE = "assets/modules/avatar/ragdoll/client/init.lua"
step(after(0.2), function(world)
    was.reload = {}
    for _, name in ipairs({ "dog", "human" }) do
        local e = body(world, name)
        local held = e:get("avatar/ragdoll/held")
        local top = name == "dog" and "pelvis" or "mixamorig:Hips"
        was.reload[name] = { parts = parts_of(world, e), ms = held.plan.ms, top = top, rest = held.rest[top] }
    end
    -- a real reload: the mod's own file written again with the same bytes
    write_file_bytes(CLIENT_FILE, read_file_bytes(CLIENT_FILE))
end)
step(function(world)
    if t - mark < 1.5 then return false end
    for _, name in ipairs({ "dog", "human" }) do
        if #parts_of(world, body(world, name)) == 0 then return false end
    end
    return true
end, function(world)
    local ok, report = true, {}
    for _, name in ipairs({ "dog", "human" }) do
        local e, before = body(world, name), was.reload[name]
        local now = parts_of(world, e)
        local kept = 0
        for _, id in ipairs(now) do
            for _, old in ipairs(before.parts) do
                if id == old then kept = kept + 1 end
            end
        end
        local held = e:get("avatar/ragdoll/held")
        local rest = held and held.rest[before.top]
        local top = named(world, e, before.top).world.translation
        local same_rest = rest ~= nil and before.rest ~= nil and Vec3.distance(rest, before.rest) < 1e-4
        local this = #now == #before.parts and kept == 0 and held ~= nil and held.plan.ms == before.ms
            and same_rest and top.y < 0.4
        ok = ok and this
        report[#report + 1] = string.format("%s: %d parts (were %d, %d the same), analysis %s ms (was %s), rest %s, %s at %.3f",
            name, #now, #before.parts, kept, held and tostring(held.plan.ms) or "-", tostring(before.ms),
            tostring(same_rest), before.top, top.y)
    end
    suite.assert_test("AQ8_a_reload_while_limp_spawns_the_bodies_once_and_keeps_the_plan_and_rest", ok,
        table.concat(report, "; "))
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("AvatarRagdollAnySuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("AQ0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("AvatarRagdollAnySuite")
    end
end):in_set("zz/ragdoll_any_drive")
