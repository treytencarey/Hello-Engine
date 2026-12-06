-- `vr/avatar`'s shared skeleton (`shared/skeleton.lua`), on plain values: a part's bones a, b and c,
-- b hanging from a through a node m the part does not pose, c directly under b.
--
--   SK1 each bone's world is composed through what lies between it and the bone above it
--   SK2 a bone turned to a world rotation has it under its true parent
--   SK3 a bone below a written one follows the write in the same frame
--   SK4 a write marks only the bones written
require("modules/core/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Quat = require("bevy::math::Quat")
local Skeleton = require("modules/vr/avatar/shared/skeleton.lua")
local Vec3 = require("bevy::math::Vec3")

local suite = helpers.create_suite("AvatarSkeletonSuite")

local ONE = { x = 1, y = 1, z = 1 }

local function compose(a, b)
    return {
        translation = Vec3.add(a.translation, Quat.mul_vec3(a.rotation, Vec3.mul(a.scale, b.translation))),
        rotation = Quat.mul_quat(a.rotation, b.rotation),
        scale = Vec3.mul(a.scale, b.scale),
    }
end

local function near(a, b)
    return Vec3.distance(a.translation, b.translation) < 1e-4 and Quat.angle_between(a.rotation, b.rotation) < 1e-4
end

local function describe(w)
    return string.format("(%.3f %.3f %.3f)", w.translation.x, w.translation.y, w.translation.z)
end

-- the world a's parent stands at, scaled as a calibrated body is
local P = { translation = { x = 1, y = 2, z = 3 }, rotation = Quat.from_rotation_y(0.5), scale = { x = 2, y = 2, z = 2 } }
local L = {
    a = { translation = { x = 0, y = 1, z = 0 }, rotation = Quat.from_rotation_x(0.3), scale = ONE },
    -- turned well off a's, so a bone composed past it lands somewhere else
    m = { translation = { x = 0.2, y = 0.5, z = 0 }, rotation = Quat.from_rotation_z(0.9), scale = ONE },
    b = { translation = { x = 0, y = 0.4, z = 0 }, rotation = Quat.from_rotation_x(0.2), scale = ONE },
    c = { translation = { x = 0, y = 0.3, z = 0.1 }, rotation = Quat.from_rotation_y(0.4), scale = ONE },
}

local function copy(t)
    return { translation = t.translation, rotation = t.rotation, scale = t.scale }
end

local function fresh()
    local W = { p = P }
    W.a = compose(P, L.a)
    W.m = compose(W.a, L.m)
    W.b = compose(W.m, L.b)
    W.c = compose(W.b, L.c)
    local s = Skeleton.new({
        { entity = "a", parent = "p", own = copy(L.a) },
        { entity = "b", parent = "m", up = 1, own = copy(L.b) },
        { entity = "c", parent = "b", up = 2, own = copy(L.c) },
    }, function(entity) return W[entity] end)
    return s, W
end

app:add_systems(Startup, {}, function()
    local s, W = fresh()
    suite.assert_test("SK1_composed_through_what_lies_between", near(Skeleton.world(s, 2), W.b) and near(Skeleton.world(s, 3), W.c),
        "b " .. describe(Skeleton.world(s, 2)) .. " want " .. describe(W.b) .. ", c " .. describe(Skeleton.world(s, 3)) .. " want " .. describe(W.c))

    local want = Quat.from_rotation_y(1.1)
    Skeleton.set_world_rot(s, 2, want)
    local b = compose(W.m, s.bones[2].own)
    suite.assert_test("SK2_a_turned_bone_has_its_rotation_under_its_true_parent", Quat.angle_between(b.rotation, want) < 1e-4,
        string.format("%.5f rad off", Quat.angle_between(b.rotation, want)))

    s = fresh()
    Skeleton.set_world_rot(s, 1, Quat.from_rotation_z(-0.7))
    local a = compose(P, s.bones[1].own)
    local c = compose(compose(compose(a, L.m), L.b), L.c)
    suite.assert_test("SK3_a_bone_below_a_write_follows_it", near(Skeleton.world(s, 3), c),
        describe(Skeleton.world(s, 3)) .. " want " .. describe(c))
    suite.assert_test("SK4_a_write_marks_only_the_bones_written", s.changed[1] == true and not s.changed[2] and not s.changed[3], "")
    suite.finish("AvatarSkeletonSuite")
end)
