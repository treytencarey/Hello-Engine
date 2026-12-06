-- --host
-- A skinned model's boxes, which Bevy culls it by, grown to hold its skeleton in any pose: the test
-- model (`fixtures/humanoid.gltf`, a Mixamo skeleton under a 0.01 armature, two skinned meshes).
--
--   AB1 each skinned mesh's box holds the box the loader gave it
--   AB2 bent over at the spine with an arm raised, the head and the raised hand leave the loader's box
--       and stay inside the grown one
--   AB3 the armature scaled (a calibration) grows the box in the world with it, the meshes being under it
--   AB4 a model spawned again has its new meshes grown
--   AB5 `animation/bounds` taken off the model gives its meshes back the loader's boxes
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Net = require("modules/core/net/shared/net.lua")
local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")

local suite = helpers.create_suite("AnimationBoundsSuite")

local MODEL = "modules/animation/bounds/tests/fixtures/humanoid"
local AGAIN = "modules/animation/bounds/tests/fixtures/zz_humanoid_again"
write_file_bytes("assets/" .. AGAIN .. ".gltf", read_file_bytes("assets/" .. MODEL .. ".gltf"))

local body
app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzbounds" },
        ["core/net/sync"] = false,
    })
    body = commands:spawn({
        ["zz/body"] = {},
        animation = { model = MODEL, scene = ".gltf#Scene0", clips = {}, offset = { x = 0, y = 0, z = 0 } },
        ["core/net/sync"] = false,
        Transform = {},
    }):id()
end)

local function meshes(world)
    return world:query({
        iter_many = world:descendants(body),
        with = { "SkinnedMesh", "Aabb", "GlobalTransform" },
        optional = { "animation/bounds/rest" },
    })
end

local function node(world, name)
    for _, n in ipairs(world:query({ iter_many = world:descendants(body), with = { "Name", "Transform", "GlobalTransform" } })) do
        if n:get("Name").name == name then return n end
    end
end

-- A world point in a mesh's own space.
local function local_to(mesh, p)
    local g = mesh.GlobalTransform:compute_transform()
    local d = Quat.mul_vec3(Quat.inverse(g.rotation), Vec3.sub(p, g.translation))
    return { x = d.x / g.scale.x, y = d.y / g.scale.y, z = d.z / g.scale.z }
end

-- A mesh box's half size in the world.
local function world_half(mesh)
    local s = mesh.GlobalTransform:compute_transform().scale
    local h = mesh:get("Aabb").half_extents
    return { x = h.x * math.abs(s.x), y = h.y * math.abs(s.y), z = h.z * math.abs(s.z) }
end

local function inside(box, p)
    return math.abs(p.x - box.center.x) <= box.half_extents.x + 1e-4
        and math.abs(p.y - box.center.y) <= box.half_extents.y + 1e-4
        and math.abs(p.z - box.center.z) <= box.half_extents.z + 1e-4
end

local function holds(outer, inner)
    for _, axis in ipairs({ "x", "y", "z" }) do
        if outer.center[axis] - outer.half_extents[axis] > inner.center[axis] - inner.half_extents[axis] + 1e-4
            or outer.center[axis] + outer.half_extents[axis] < inner.center[axis] + inner.half_extents[axis] - 1e-4 then
            return false
        end
    end
    return true
end

local before, rests
local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(function(world)
    local list = meshes(world)
    if #list == 0 then return false end
    for _, m in ipairs(list) do
        if not m:has("animation/bounds/rest") then return false end
    end
    return node(world, "mixamorig:Spine") ~= nil
end, function(world, commands)
    local bad = {}
    for _, m in ipairs(meshes(world)) do
        if not holds(m:get("Aabb"), m:get("animation/bounds/rest")) then bad[#bad + 1] = tostring(m:id()) end
    end
    suite.assert_test("AB1_the_box_holds_the_loader_s", #meshes(world) == 2 and #bad == 0,
        #meshes(world) .. " meshes; not holding: " .. table.concat(bad, ","))
    -- bent over at the spine, the left arm turned a half circle at the shoulder
    local spine = node(world, "mixamorig:Spine")
    commands:entity(spine:id()):insert({ Transform = {
        translation = spine:get("Transform").translation,
        rotation = Quat.mul_quat(spine:get("Transform").rotation, Quat.from_rotation_x(math.pi / 2)),
        scale = spine:get("Transform").scale,
    } })
    local arm = node(world, "mixamorig:LeftArm")
    commands:entity(arm:id()):insert({ Transform = {
        translation = arm:get("Transform").translation,
        rotation = Quat.mul_quat(arm:get("Transform").rotation, Quat.from_rotation_z(math.pi)),
        scale = arm:get("Transform").scale,
    } })
end)
step(after(0.3), function(world, commands)
    local out = {}
    for _, name in ipairs({ "mixamorig:Head", "mixamorig:LeftHand" }) do
        local p = node(world, name).GlobalTransform:translation()
        for _, m in ipairs(meshes(world)) do
            local q = local_to(m, p)
            local rest = m:get("animation/bounds/rest")
            out[#out + 1] = string.format("%s %s rest %s grown %s", name, tostring(m:id()), tostring(inside(rest, q)),
                tostring(inside(m:get("Aabb"), q)))
        end
    end
    local left, held = 0, 0
    for _, line in ipairs(out) do
        if line:find("rest false", 1, true) then left = left + 1 end
        if line:find("grown true", 1, true) then held = held + 1 end
    end
    suite.assert_test("AB2_a_pose_out_of_the_loader_s_box_stays_inside_the_grown_one", left == #out and held == #out,
        table.concat(out, "; "))
    before = world_half(meshes(world)[1])
    local top = node(world, "Armature")
    local tr = top:get("Transform")
    commands:entity(top:id()):insert({ Transform = {
        translation = tr.translation, rotation = tr.rotation,
        scale = { x = tr.scale.x * 1.5, y = tr.scale.y * 1.5, z = tr.scale.z * 1.5 },
    } })
end)
step(after(0.3), function(world, commands)
    local now = world_half(meshes(world)[1])
    suite.assert_test("AB3_scaled_the_box_grows_with_it", now.x > before.x * 1.3 and now.y > before.y * 1.3,
        string.format("%.4f %.4f from %.4f %.4f", now.x, now.y, before.x, before.y))
    commands:entity(body):patch({ animation = { model = AGAIN } })
end)
step(function(world)
    local list = meshes(world)
    for _, m in ipairs(list) do
        if not m:has("animation/bounds/rest") then return false end
    end
    local model = world:query({ iter_many = world:descendants(body), with = { "animation/model" } })[1]
    return #list == 2 and model ~= nil and model:get("animation/model").scene:find("zz_humanoid_again", 1, true) ~= nil
end, function(world, commands)
    local bad = 0
    for _, m in ipairs(meshes(world)) do
        if not holds(m:get("Aabb"), m:get("animation/bounds/rest")) or m:get("Aabb").half_extents.y <= m:get("animation/bounds/rest").half_extents.y then
            bad = bad + 1
        end
    end
    suite.assert_test("AB4_a_model_spawned_again_is_grown", bad == 0, bad .. " not grown")
    rests = {}
    for i, m in ipairs(meshes(world)) do
        rests[i] = m:get("animation/bounds/rest")
    end
    local model = world:query({ iter_many = world:descendants(body), with = { "animation/model" } })[1]
    commands:entity(model:id()):remove("animation/bounds")
end)
step(after(0.3), function(world)
    local list, bad = meshes(world), 0
    for i, m in ipairs(list) do
        local box = m:get("Aabb")
        if m:has("animation/bounds/rest") or not (holds(box, rests[i]) and holds(rests[i], box)) then
            bad = bad + 1
        end
    end
    suite.assert_test("AB5_taken_off_the_meshes_get_the_loader_s_boxes_back", #list == 2 and bad == 0,
        #list .. " meshes, " .. bad .. " not back")
end)

local done = false
local function finish()
    done = true
    os.remove("assets/" .. AGAIN .. ".gltf")
    suite.finish("AnimationBoundsSuite")
end
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        finish()
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("AB0_stuck_at_step_" .. at, false, "")
        finish()
    end
end):in_set("zz/animation_bounds_drive")
