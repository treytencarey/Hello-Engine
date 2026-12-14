-- --host
-- `avatar/fingers` on the Mixamo test model, closed by `avatar/hands` requests, one camera at 1.6 m looking along -Z, read from the
-- bones' own rotations against the rig handles' rest.
--
--   FG1 this client's own body curls each finger by its request's curl: each segment turned about its
--       axis by its angle times the curl, from its rest; the other hand's, at curl 0, stay at rest
--   FG2 another player's body within `within` of the camera is curled
--   FG3 another player's body beyond it keeps the clip's fingers
--   FG4 a hand no request closes keeps the clip's fingers
--   FG5 curl angles a game set on the body before its first request are kept and used
--   FG6 `avatar` taken off takes `avatar/fingers` with it
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Net = require("modules/core/net/shared/net.lua")
local Quat = require("bevy::math::Quat")

local suite = helpers.create_suite("AvatarFingersSuite")

local MODEL = { model = "modules/avatar/tests/fixtures/humanoid_mixamo", scene = ".gltf#Scene0", clips = {} }
local CURLS = { 0.5, 1, 0.5, 0.25, 0.75 }
local DEFAULT = { thumb = { math.rad(35), math.rad(45), math.rad(45) }, index = { math.rad(80), math.rad(90), math.rad(70) },
    middle = { math.rad(80), math.rad(90), math.rad(70) }, ring = { math.rad(80), math.rad(90), math.rad(70) },
    pinky = { math.rad(80), math.rad(90), math.rad(70) } }
local OWN = { thumb = { 0.3 }, index = { 0.6 }, middle = { 0.6 }, ring = { 0.6 }, pinky = { 0.6 } }
local ORDER = { thumb = 1, index = 2, middle = 3, ring = 4, pinky = 5 }

local ZERO = { 0, 0, 0, 0, 0 }

-- the right hand closed by `CURLS` unless `right` is 0, the left open
local function asked(right)
    return { zz = { left = { curl = ZERO }, right = right ~= 0 and { curl = CURLS } or nil } }
end

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    local own = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzfingers" },
        ["core/net/sync"] = false,
    }):id()
    local other = commands:spawn({ ["zz/other_connection"] = {}, ["core/net/sync"] = false }):id()
    commands:spawn({ Camera3d = {}, Camera = { is_active = true }, Transform = { translation = { x = 0, y = 1.6, z = 0 } } })
    for _, b in ipairs({
        { name = "me", owner = own, x = 0, z = 2 },
        { name = "near", owner = other, x = 0, z = -3 },
        { name = "far", owner = other, x = 0, z = -20 },
        { name = "lost", owner = own, x = 3, z = 2, right = 0 },
        { name = "own_angles", owner = own, x = -3, z = 2, fingers = { curl_angles = OWN } },
    }) do
        local bundle = {
            ["zz/body"] = { name = b.name },
            avatar = {},
            ["avatar/hands"] = asked(b.right or 2),
            ["core/net/owner"] = b.owner,
            ["core/net/sync"] = false,
            animation = MODEL,
            Transform = { translation = { x = b.x, y = 0.9, z = b.z } },
        }
        if b.fingers then bundle["avatar/fingers"] = b.fingers end
        commands:spawn(bundle)
    end
end)

local function body(world, name)
    for _, e in ipairs(world:query({ with = { "zz/body" }, optional = { "avatar/rig", "avatar/rig/bones", "avatar/fingers" } })) do
        if e:get("zz/body").name == name then return e end
    end
end

-- The largest angle, over one hand's finger segments, between the bone's rotation and what a curl
-- of `curls` by `angles` would turn it to (all zero: its rest).
local function off(world, name, side, curls, angles)
    local e = body(world, name)
    local worst, count = 0, 0
    for _, h in ipairs(world:query({ iter_many = e:get("avatar/rig/bones"), with = { "avatar/rig/bone", "avatar/rig/finger" } })) do
        local link, part = h:get("avatar/rig/bone"), h:get("avatar/rig/finger")
        if part.side == side then
            local each = angles[part.finger]
            local angle = each[math.min(part.segment, #each)] * curls[ORDER[part.finger]]
            local want = Quat.mul_quat(link.rest, Quat.from_axis_angle(part.curl_axis, angle))
            local now = world:query({ iter_many = { link.entity }, with = { "Transform" } })[1]:get("Transform").rotation
            worst = math.max(worst, Quat.angle_between(now, want))
            count = count + 1
        end
    end
    return worst, count
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(function(world)
    for _, name in ipairs({ "me", "near", "far", "lost", "own_angles" }) do
        local e = body(world, name)
        if not (e and e:get("avatar/rig") and e:get("avatar/rig").ready and e:get("avatar/rig/bones")) then return false end
    end
    return true
end, function() end)
-- the fingers fade in over a quarter second
step(after(1), function(world, commands)
    local right, n = off(world, "me", "right", CURLS, DEFAULT)
    local left = off(world, "me", "left", ZERO, DEFAULT)
    suite.assert_test("FG1_this_client_s_own_fingers_curl_by_their_curls", n >= 15 and right < 0.01 and left < 0.01,
        string.format("%d segments, right %.4f off, left %.4f off", n, right, left))
    local near = off(world, "near", "right", CURLS, DEFAULT)
    suite.assert_test("FG2_another_player_s_fingers_within_detail_curl", near < 0.01, string.format("%.4f off", near))
    local far, far_curled = off(world, "far", "right", ZERO, DEFAULT), off(world, "far", "right", CURLS, DEFAULT)
    suite.assert_test("FG3_another_player_s_fingers_beyond_detail_keep_the_clip", far < 0.01 and far_curled > 0.1,
        string.format("%.4f from rest", far))
    local lost = off(world, "lost", "right", ZERO, DEFAULT)
    suite.assert_test("FG4_a_lost_hand_keeps_the_clip_s_fingers", lost < 0.01, string.format("%.4f from rest", lost))
    local own = off(world, "own_angles", "right", CURLS, OWN)
    local kept = body(world, "own_angles"):get("avatar/fingers").curl_angles.index[1]
    suite.assert_test("FG5_a_game_s_curl_angles_are_kept_and_used", own < 0.01 and math.abs(kept - 0.6) < 1e-6,
        string.format("%.4f off, index %.3f", own, kept))
    commands:entity(body(world, "me"):id()):remove("avatar")
end)
step(after(0.5), function(world)
    local me = body(world, "me")
    suite.assert_test("FG6_avatar_taken_off_takes_the_fingers", not me:has("avatar/fingers"), "")
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("AvatarFingersSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("FG0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("AvatarFingersSuite")
    end
end):in_set("zz/avatar_fingers_drive")
