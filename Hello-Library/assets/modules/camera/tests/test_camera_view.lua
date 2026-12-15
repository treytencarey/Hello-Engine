-- --host
-- A carrier's view, asked for by keyed entries, on its own lenses only (the engine's
-- `camera/lenses` list): its `camera/3d` eye and a camera marked as showing it, never another
-- carrier's eye or an unmarked camera. A headless host gives a Camera3d none of its render
-- components, so a `ColorGrading` read on one was written by the base. A game's `DistanceFog` on
-- the lenses stays through a view and a world's `camera/look` coming and going (V7).
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("CameraViewSuite")

local world_net

app:add_systems(Startup, { Commands }, function(commands)
    world_net = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzview" },
        ["core/net/sync"] = false,
    }):id()
end)

local function named(world, name)
    for _, e in ipairs(world:query({
        with = { "zz/name" },
        optional = { "camera/view", "camera/lenses" },
    })) do
        if e:get("zz/name").name == name then
            return e
        end
    end
end

local function eye_of(world, carrier)
    return carrier and world:query({
        iter_many = world:descendants(carrier:id()),
        with = { "camera/3d/eye" },
    })[1]
end

-- The grading a camera renders with: nil when nothing wrote it.
local function grading(world, id)
    local e = id and world:get_entity(id)
    local g = e and e:get("ColorGrading")
    if g == nil then return {} end
    return { saturation = g.global.post_saturation, exposure = g.global.exposure }
end

-- A game's `DistanceFog` on a camera: its `directional_light_exponent`, nil when there is none.
local function fog(world, id)
    local e = id and world:get_entity(id)
    local f = e and e:get("DistanceFog")
    return f and f.directional_light_exponent
end

-- The look's ambient on a camera: its brightness, nil when there is none.
local function ambient(world, id)
    local e = id and world:get_entity(id)
    local a = e and e:get("AmbientLight")
    return a and a.brightness
end

local function near(a, b) return type(a) == "number" and math.abs(a - b) < 1e-3 end

local function says(g)
    return string.format("saturation=%s exposure=%s", tostring(g.saturation), tostring(g.exposure))
end

local phase, clock = "spawn", 0
local mine, yours, fixed, theirs, plain, look

app:add_systems(Update, { World, Commands }, function(world, commands)
    clock = clock + (world:delta_time() or 0)
    local function step(next_phase) phase, clock = next_phase, 0 end
    local me, you = named(world, "me"), named(world, "you")

    if phase == "spawn" then
        Net.declare_ownership(world, commands)
        for _, name in ipairs({ "me", "you" }) do
            commands:spawn({
                ["zz/name"] = { name = name },
                ["core/net/owner"] = world_net,
                ["core/net/sync"] = false,
                Transform = {},
                camera = {},
                ["camera/3d"] = {},
            })
        end
        plain = commands:spawn({
            Camera3d = {},
            Camera = { order = -3, is_active = false },
            Transform = {},
            ["core/net/sync"] = false,
        }):id()
        step("eyes")

    elseif phase == "eyes" and eye_of(world, me) and eye_of(world, you) then
        mine, yours = eye_of(world, me):id(), eye_of(world, you):id()
        fixed = commands:spawn({
            Camera3d = {},
            Camera = { order = -2, is_active = false },
            Transform = {},
            ["camera/lens"] = { entity = me:id() },
            ["core/net/sync"] = false,
        }):id()
        step("marked")

    elseif phase == "marked" and (near(grading(world, fixed).saturation, 1) or clock > 10) then
        local m, f = grading(world, mine), grading(world, fixed)
        suite.assert_test("V0_a_lens_whose_carrier_asks_nothing_is_neutral",
            near(m.saturation, 1) and near(m.exposure, 0) and near(f.saturation, 1) and near(f.exposure, 0),
            says(m) .. " / " .. says(f))
        local listed = me:get("camera/lenses") or {}
        local has_eye, has_fixed = false, false
        for _, lens in ipairs(listed) do
            has_eye = has_eye or lens == mine
            has_fixed = has_fixed or lens == fixed
        end
        suite.assert_test("V0_the_carrier_lists_its_lenses", #listed == 2 and has_eye and has_fixed,
            "lenses=" .. #listed)
        commands:entity(me:id()):insert({
            ["camera/view"] = {
                sanity = { saturation = 0.5 },
                hurt = { saturation = 0.5, exposure_offset = -1 },
            },
        })
        step("asked")

    elseif phase == "asked" and (near(grading(world, mine).saturation, 0.25) or clock > 10) then
        local m, f = grading(world, mine), grading(world, fixed)
        local y, p = grading(world, yours), grading(world, plain)
        suite.assert_test("V1_two_askers_combine_on_the_carriers_eye",
            near(m.saturation, 0.25) and near(m.exposure, -1), says(m))
        suite.assert_test("V2_a_camera_marked_as_showing_the_carrier_takes_its_view",
            near(f.saturation, 0.25) and near(f.exposure, -1), says(f))
        suite.assert_test("V3_another_carriers_eye_stays_neutral",
            (y.saturation == nil or near(y.saturation, 1)) and (y.exposure == nil or near(y.exposure, 0)), says(y))
        suite.assert_test("V4_an_unmarked_camera_is_never_written", p.saturation == nil, says(p))
        -- Marked while another carrier has a view: it takes its own carrier's, not that one.
        theirs = commands:spawn({
            Camera3d = {},
            Camera = { order = -4, is_active = false },
            Transform = {},
            ["camera/lens"] = { entity = you:id() },
            ["core/net/sync"] = false,
        }):id()
        commands:entity(me:id()):entry("camera/view"):and_modify(function(view)
            view.hurt = nil
        end)
        step("one left")

    elseif phase == "one left" and (near(grading(world, mine).saturation, 0.5) or clock > 10)
        and (grading(world, theirs).saturation ~= nil or clock > 10) then
        local m, f, t = grading(world, mine), grading(world, fixed), grading(world, theirs)
        suite.assert_test("V5_one_asker_removed_leaves_the_other",
            near(m.saturation, 0.5) and near(m.exposure, 0) and near(f.saturation, 0.5) and near(f.exposure, 0),
            says(m) .. " / " .. says(f))
        suite.assert_test("V3_a_lens_marked_for_another_carrier_takes_that_carriers_view",
            near(t.saturation, 1) and near(t.exposure, 0), says(t))
        commands:entity(me:id()):remove("camera/view")
        step("gone")

    elseif phase == "gone" and (near(grading(world, mine).saturation, 1) or clock > 10) then
        local m, f, p = grading(world, mine), grading(world, fixed), grading(world, plain)
        suite.assert_test("V6_the_view_removed_puts_back_neutral_grading",
            near(m.saturation, 1) and near(m.exposure, 0) and near(f.saturation, 1) and near(f.exposure, 0),
            says(m) .. " / " .. says(f))
        suite.assert_test("V4_an_unmarked_camera_is_still_unwritten", p.saturation == nil, says(p))
        -- A game's effect on the lenses (the open-lens contract): the library never touches it.
        for _, lens in ipairs({ mine, fixed }) do
            commands:entity(lens):insert({ DistanceFog = { directional_light_exponent = 3 } })
        end
        step("fogged")

    elseif phase == "fogged" and (fog(world, mine) and fog(world, fixed) or clock > 10) then
        commands:entity(me:id()):insert({ ["camera/view"] = { sanity = { saturation = 0.5 } } })
        look = commands:spawn({
            ["camera/look"] = { ambient_brightness = 50, bloom = 0.2 },
            ["core/net/sync"] = false,
        }):id()
        step("looked")

    elseif phase == "looked" and (near(grading(world, mine).saturation, 0.5) and near(ambient(world, mine), 50)
        or clock > 10) then
        suite.assert_test("V7_a_foreign_component_survives_a_view_and_a_look",
            near(fog(world, mine), 3) and near(fog(world, fixed), 3),
            "fog=" .. tostring(fog(world, mine)) .. " / " .. tostring(fog(world, fixed))
                .. " ambient=" .. tostring(ambient(world, mine)))
        commands:entity(me:id()):remove("camera/view")
        commands:entity(look):despawn()
        step("unlooked")

    elseif phase == "unlooked" and (near(grading(world, mine).saturation, 1) and ambient(world, mine) == nil
        or clock > 10) then
        suite.assert_test("V7_and_survives_both_going",
            near(fog(world, mine), 3) and near(fog(world, fixed), 3) and ambient(world, mine) == nil,
            "fog=" .. tostring(fog(world, mine)) .. " / " .. tostring(fog(world, fixed))
                .. " ambient=" .. tostring(ambient(world, mine)))
        phase = "done"
        suite.finish("CameraViewSuite")
    end

    if phase ~= "done" and clock > 15 then
        suite.assert_test("V0_reached_" .. phase, false, "stuck in phase '" .. phase .. "' for 15 s")
        phase = "done"
        suite.finish("CameraViewSuite")
    end
end):in_set("zz/camera_view_suite")
