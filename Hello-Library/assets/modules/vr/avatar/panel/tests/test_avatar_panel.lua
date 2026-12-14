-- --host
-- The Avatar panel on this client's own player, driven headless by real clicks: the sidebar's
-- button opens it, and its switches set `vr/avatar/debug` on this client's own player.
--
--   PN1 the button opens the panel, titled, its status showing the rig found and the tracking
--   PN2 a switch turned on sets its part on this client's own player, not on another, and shows on
--   PN3 "Other players" sets `others`
--   PN4 every part off takes `vr/avatar/debug` off again, "Other players" on or not
--   PN5 the panel stays open through its mod's reload, its switches kept
--   PN6 the panel taken off the player (out of VR) takes `vr/avatar/debug` off it
--   PN7 "Measure height" counts down, then calibrates the player from its head's height above the floor
--       (0.7 above the origin, the model 0.9 below it): `height` 1.6 and `scale` 1.6 over the rig's eyes
--   PN8 "Seated" with the head at its standing height raises nothing and goes off; with the head
--       0.5 lower it sets `camera/vr/lift` 0.5, which raises the rig, and shows on; off takes it off.
--       It stays on through the reload (PN5) and goes with the panel (PN6)
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Net = require("modules/core/net/shared/net.lua")
local Pointer = require("bevy::picking::prelude::Pointer")
local Click = require("bevy::picking::prelude::Click")

local suite = helpers.create_suite("AvatarPanelSuite")

local MOD_FILE = "assets/modules/vr/avatar/panel/init.lua"
local original

local IDENTITY = { x = 0, y = 0, z = 0, w = 1 }
local function tracked()
    return {
        h = { p = { x = 0, y = 0.7, z = 0.03 }, r = IDENTITY },
        cl = { p = { x = 0.35, y = 0.35, z = 0.2 }, r = IDENTITY },
        cr = { p = { x = -0.3, y = 0.6, z = 0.25 }, r = IDENTITY },
        by = 0,
        fl = { 0, 0, 0, 0, 0 },
        fr = { 0, 0, 0, 0, 0 },
        conf = { h = 2, l = 2, r = 1 },
    }
end
local MODEL = { model = "modules/avatar/tests/fixtures/humanoid_mixamo", scene = ".gltf#Scene0", clips = {} }

local camera, other
app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    local own_net = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzavpanel" },
        ["core/net/sync"] = false,
    }):id()
    other = commands:spawn({ ["zz/other_connection"] = {}, ["core/net/sync"] = false }):id()
    commands:spawn({ ["ui/theme/dark"] = {} })
    camera = commands:spawn({ Camera2d = {}, Camera = { order = 0 } }):id()
    commands:spawn({
        ["zz/body"] = { name = "me" },
        ["core/net/owner"] = own_net,
        ["core/net/sync"] = false,
        input = {},
        ["input/mode"] = { mode = "input/game" },
        sidebar = {},
        ["vr/avatar"] = {},
        avatar = {},
        ["vr/avatar/pose"] = tracked(),
        ["vr/avatar/panel"] = {},
        -- "body", as there is no headset pose to start the rig from
        ["camera/vr"] = { movement_direction = "body" },
        animation = MODEL,
        Transform = {},
    })
    commands:spawn({
        ["zz/body"] = { name = "peer" },
        ["core/net/owner"] = other,
        ["core/net/sync"] = false,
        ["vr/avatar"] = {},
        avatar = {},
        Transform = { translation = { x = 3, y = 0, z = 0 } },
    })
end)

local function bodies(world)
    local out = {}
    for _, e in ipairs(world:query({ with = { "zz/body" }, optional = { "vr/avatar/debug", "vr/avatar/panel/state", "vr/avatar/panel", "avatar/rig", "vr/avatar/calibration", "camera/vr/lift", "VmXrRig" } })) do
        out[e:get("zz/body").name] = e
    end
    return out
end

local function button(world)
    return world:query({ with = { "vr/avatar/panel/button", "Node" }, optional = { "sidebar/button/open" } })[1]
end

local function views(world)
    return world:query({ with = { "vr/avatar/panel/view" } })
end

local function lines(world)
    local out = {}
    for _, l in ipairs(world:query({ with = { "vr/avatar/panel/status", "Text" } })) do
        out[l:get("vr/avatar/panel/status").line] = l:get("Text")
    end
    return out
end

local function toggle(world, part)
    for _, t in ipairs(world:query({ with = { "vr/avatar/panel/toggle", "ui/style" } })) do
        if t:get("vr/avatar/panel/toggle").part == part then return t end
    end
end

local function measure_button(world)
    return world:query({ with = { "vr/avatar/panel/measure", "Node" } })[1]
end

local function seat_button(world)
    return world:query({ with = { "vr/avatar/panel/seat", "Node", "ui/style" } })[1]
end

local function title(world)
    local e = world:query({ with = { "sidebar/panel/title", "Text" } })[1]
    return e and e:get("Text")
end

local function click(commands, entity)
    commands:trigger(Pointer[Click], {
        entity = entity,
        pointer_location = { target = { None = { width = 0, height = 0 } } },
        event = { button = "Primary", hit = { camera = camera } },
    })
end

local function debug_of(body)
    local d = body:get("vr/avatar/debug")
    return d and string.format("%s/%s/%s/%s", tostring(d.skeleton), tostring(d.targets), tostring(d.poles), tostring(d.others)) or "none"
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(function(world) return button(world) ~= nil end, function(world, commands)
    click(commands, button(world):id())
end)
step(function(world)
    local l = lines(world)
    return #views(world) == 1 and l[1] ~= nil and l[1]:find("found", 1, true) ~= nil and title(world) == "Avatar"
end, function(world, commands)
    local l = lines(world)
    suite.assert_test("PN1_the_button_opens_the_panel_with_its_status",
        #views(world) == 1 and l[3] == "Tracking: head tracked, left tracked, right stale",
        table.concat({ tostring(l[1]), tostring(l[2]), tostring(l[3]) }, " | "))
    click(commands, toggle(world, "skeleton"):id())
end)
step(after(0.6), function(world, commands)
    local b = bodies(world)
    local on = toggle(world, "skeleton"):get("ui/style").background
    suite.assert_test("PN2_a_switch_sets_its_part_on_this_client_s_own_player",
        debug_of(b.me) == "true/false/false/false" and debug_of(b.peer) == "none" and on == "accent",
        string.format("me %s, peer %s, switch %s", debug_of(b.me), debug_of(b.peer), on))
    click(commands, toggle(world, "others"):id())
end)
step(after(0.6), function(world, commands)
    local b = bodies(world)
    suite.assert_test("PN3_other_players_sets_others",
        debug_of(b.me) == "true/false/false/true" and debug_of(b.peer) == "none"
            and toggle(world, "others"):get("ui/style").background == "accent",
        string.format("me %s, peer %s", debug_of(b.me), debug_of(b.peer)))
    click(commands, toggle(world, "skeleton"):id())
end)
step(after(0.6), function(world, commands)
    local b = bodies(world)
    local off = toggle(world, "skeleton"):get("ui/style").background
    suite.assert_test("PN4_every_switch_off_takes_debug_off",
        debug_of(b.me) == "none" and debug_of(b.peer) == "none" and off == "row_bg",
        string.format("me %s, peer %s, switch %s", debug_of(b.me), debug_of(b.peer), off))
    click(commands, toggle(world, "targets"):id())
end)
step(after(0.6), function(world, commands)
    click(commands, measure_button(world):id())
end)
step(after(0.6), function(world)
    local l = lines(world)
    suite.assert_test("PN7_measure_counts_down", l[4] ~= nil and l[4]:find("measuring in", 1, true) ~= nil
        and not bodies(world).me:has("vr/avatar/calibration"), tostring(l[4]))
end)
step(function(world) return bodies(world).me:has("vr/avatar/calibration") end, function() end)
step(after(0.6), function(world, commands)
    local me = bodies(world).me
    local c = me:get("vr/avatar/calibration")
    local want = 1.6 / me:get("avatar/rig").measure.eye_height
    local l = lines(world)
    suite.assert_test("PN7_then_calibrates_from_the_head_s_height",
        t - mark > 0 and math.abs(c.height - 1.6) < 0.002 and math.abs(c.scale - want) < 0.002
            and l[4] == string.format("Height %.2f m, scale %.2f", c.height, c.scale),
        string.format("height %.3f, scale %.3f (want %.3f), line %s", c.height, c.scale, want, tostring(l[4])))
    click(commands, seat_button(world):id())
end)
step(after(0.6), function(world, commands)
    local me = bodies(world).me
    suite.assert_test("PN8_seated_at_standing_height_raises_nothing",
        not me:get("vr/avatar/panel/state").seated and not me:has("camera/vr/lift") and lines(world)[5] == "Standing",
        string.format("seated %s, lift %s, line %s", tostring(me:get("vr/avatar/panel/state").seated),
            tostring(me:has("camera/vr/lift")), tostring(lines(world)[5])))
    local low = tracked()
    low.h.p.y = 0.2
    commands:entity(me:id()):insert({ ["vr/avatar/pose"] = low })
end)
step(after(0.6), function(world, commands)
    click(commands, seat_button(world):id())
end)
step(after(0.6), function(world, commands)
    local me = bodies(world).me
    local lift = me:get("camera/vr/lift")
    local rig = me:get("VmXrRig")
    suite.assert_test("PN8_seated_lifts_by_standing_less_the_head",
        lift ~= nil and math.abs(lift.y - 0.5) < 0.002 and rig ~= nil and math.abs(rig.translation.y - (-0.9 + 0.5)) < 0.002
            and seat_button(world):get("ui/style").background == "accent" and lines(world)[5] == "Seated: view raised 0.50 m",
        string.format("lift %s, rig y %s, switch %s, line %s", lift and tostring(lift.y) or "none",
            rig and tostring(rig.translation.y) or "none", seat_button(world):get("ui/style").background, tostring(lines(world)[5])))
    click(commands, seat_button(world):id())
end)
step(after(0.6), function(world, commands)
    local me = bodies(world).me
    suite.assert_test("PN8_off_takes_the_lift_off",
        not me:has("camera/vr/lift") and seat_button(world):get("ui/style").background == "row_bg" and lines(world)[5] == "Standing",
        string.format("lift %s, line %s", tostring(me:has("camera/vr/lift")), tostring(lines(world)[5])))
    click(commands, seat_button(world):id())
end)
step(function(world) return bodies(world).me:has("camera/vr/lift") end, function() end)
step(after(0.1), function()
    original = read_file_bytes(MOD_FILE)
    write_file_bytes(MOD_FILE, original .. "\n-- zz reload\n")
end)
step(function(world)
    local b = button(world)
    return t - mark > 2 and b ~= nil and b:has("sidebar/button/open") and #views(world) == 1 and toggle(world, "targets") ~= nil
end, function(world, commands)
    write_file_bytes(MOD_FILE, original)
    original = nil
    local b = bodies(world)
    local state = b.me:get("vr/avatar/panel/state")
    suite.assert_test("PN5_the_panel_stays_open_through_a_reload",
        state.open and state.targets and toggle(world, "targets"):get("ui/style").background == "accent"
            and debug_of(b.me) == "false/true/false/true",
        string.format("open %s, targets %s, me %s", tostring(state.open), tostring(state.targets), debug_of(b.me)))
    suite.assert_test("PN8_seated_stays_through_a_reload",
        state.seated and b.me:has("camera/vr/lift") and seat_button(world) ~= nil
            and seat_button(world):get("ui/style").background == "accent",
        string.format("seated %s, lift %s", tostring(state.seated), tostring(b.me:has("camera/vr/lift"))))
    commands:entity(b.me:id()):remove("vr/avatar/panel")
end)
step(after(0.6), function(world)
    local b = bodies(world)
    suite.assert_test("PN6_the_panel_gone_takes_debug_off",
        debug_of(b.me) == "none", string.format("me %s", debug_of(b.me)))
    suite.assert_test("PN8_the_panel_gone_takes_the_lift", not b.me:has("camera/vr/lift"), "")
end)

local done = false
local function finish()
    done = true
    if original then write_file_bytes(MOD_FILE, original) end
    suite.finish("AvatarPanelSuite")
end
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then
        return
    end
    local s = steps[at]
    if s == nil then
        finish()
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("PN0_stuck_at_step_" .. at, false, "")
        finish()
    end
end):in_set("zz/avatar_panel_drive")
