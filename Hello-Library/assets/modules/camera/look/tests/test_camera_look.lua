-- --host
-- The world's look on the cameras marked `camera/lens`: a real `camera/3d` eye, a camera marked
-- later, never an unmarked one. A headless host gives a Camera3d none of its render components,
-- so anything read on one was written by the mod. `Exposure` does not read back into Lua.
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Net = require("modules/core/net/shared/net.lua")
local MessageReader = require("bevy::prelude").MessageReader

local suite = helpers.create_suite("CameraLookSuite")

local world_net

app:add_systems(Startup, { Commands }, function(commands)
    world_net = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzlook" },
        ["core/net/sync"] = false,
    }):id()
end)

local reloads = 0
app:add_systems(Update, { MessageReader["core/hot_reload/file_changed"] }, function(changed)
    for _, event in ipairs(changed:read()) do
        if tostring(event.path):find("camera/look/client/init.lua", 1, true) then
            reloads = reloads + 1
        end
    end
end):in_set("zz/camera_look_watch")

local function named(world, name)
    for _, e in ipairs(world:query({ with = { "zz/name" } })) do
        if e:get("zz/name").name == name then
            return e
        end
    end
end

local function eye_of(world, carrier)
    return world:query({
        iter_many = world:descendants(carrier:id()),
        with = { "camera/3d/eye" },
    })[1]
end

local function view(world, id)
    local e = id and world:get_entity(id)
    if e == nil then return {} end
    local ambient = e:get("AmbientLight")
    local bloom = e:get("Bloom")
    return {
        tonemapping = e:get("Tonemapping"),
        ambient = ambient and ambient.brightness,
        bloom = bloom and bloom.intensity,
        smaa = e:has("Smaa"),
        lens = e:get("camera/lens"),
    }
end

local function near(a, b) return type(a) == "number" and math.abs(a - b) < 1e-3 end

local function says(v)
    return string.format("tonemapping=%s ambient=%s bloom=%s smaa=%s", tostring(v.tonemapping),
        tostring(v.ambient), tostring(v.bloom), tostring(v.smaa))
end

local SOURCE = "assets/modules/camera/look/client/init.lua"

local phase, clock = "spawn", 0
local eye, fixed, plain, reloads_before

app:add_systems(Update, { World, Commands }, function(world, commands)
    clock = clock + (world:delta_time() or 0)
    local function step(next_phase) phase, clock = next_phase, 0 end
    local me = named(world, "me")

    if phase == "spawn" then
        Net.declare_ownership(world, commands)
        commands:spawn({
            ["zz/name"] = { name = "me" },
            ["core/net/owner"] = world_net,
            ["core/net/sync"] = false,
            Transform = {},
            camera = {},
            ["camera/3d"] = {},
        })
        plain = commands:spawn({
            ["zz/name"] = { name = "plain" },
            Camera3d = {},
            Camera = { order = -3, is_active = false },
            Transform = {},
            ["core/net/sync"] = false,
        }):id()
        step("eye")

    elseif phase == "eye" and me and eye_of(world, me) and clock > 0.5 then
        eye = eye_of(world, me):id()
        local e = view(world, eye)
        suite.assert_test("L0_with_no_look_nothing_is_written_on_a_lens",
            e.tonemapping == nil and e.ambient == nil and not e.smaa, says(e))
        suite.assert_test("L0_the_eye_is_marked_as_its_carriers_lens",
            e.lens ~= nil and e.lens.entity == me:id(), "lens=" .. tostring(e.lens and e.lens.entity))
        commands:spawn({
            ["zz/name"] = { name = "look a" },
            ["camera/look"] = { tonemapping = "AgX", ambient_brightness = 239, bloom = 0.2 },
            ["core/net/sync"] = false,
        })
        step("looked")

    elseif phase == "looked" and (near(view(world, eye).ambient, 239) or clock > 10) then
        local e, p = view(world, eye), view(world, plain)
        suite.assert_test("L1_an_existing_eye_takes_the_look",
            e.tonemapping == "AgX" and near(e.ambient, 239) and near(e.bloom, 0.2) and e.smaa, says(e))
        suite.assert_test("L2_an_unmarked_camera_is_never_written",
            p.tonemapping == nil and p.ambient == nil and p.bloom == nil and not p.smaa, says(p))
        -- Marked with no edge of a look in the same frame, as a game's own camera mod would.
        fixed = commands:spawn({
            Camera3d = {},
            Camera = { order = -2, is_active = false },
            Transform = {},
            ["camera/lens"] = { entity = me:id() },
            ["core/net/sync"] = false,
        }):id()
        step("marked later")

    elseif phase == "marked later" and (near(view(world, fixed).ambient, 239) or clock > 10) then
        local f = view(world, fixed)
        suite.assert_test("L3_a_camera_marked_later_takes_the_look",
            f.tonemapping == "AgX" and near(f.ambient, 239) and near(f.bloom, 0.2) and f.smaa, says(f))
        commands:spawn({
            ["zz/name"] = { name = "look b" },
            ["camera/look"] = { tonemapping = "Reinhard", ambient_brightness = 50, smaa = false },
            ["core/net/sync"] = false,
        })
        step("second look")

    elseif phase == "second look" and clock > 0.5 then
        local e, f = view(world, eye), view(world, fixed)
        suite.assert_test("L4_with_two_looks_the_first_is_applied",
            e.tonemapping == "AgX" and near(e.ambient, 239) and f.tonemapping == "AgX" and near(f.ambient, 239),
            says(e) .. " / " .. says(f))
        commands:entity(named(world, "look a"):id()):remove("camera/look")
        step("other look")

    elseif phase == "other look" and (near(view(world, eye).ambient, 50) or clock > 10) then
        local e, f = view(world, eye), view(world, fixed)
        suite.assert_test("L5_the_first_removed_the_other_is_applied_without_what_it_leaves_out",
            e.tonemapping == "Reinhard" and near(e.ambient, 50) and e.bloom == nil and not e.smaa
                and f.tonemapping == "Reinhard" and near(f.ambient, 50) and f.bloom == nil and not f.smaa,
            says(e) .. " / " .. says(f))
        reloads_before = reloads
        write_file_bytes(SOURCE, read_file_bytes(SOURCE))
        step("reloading")

    elseif phase == "reloading" and ((reloads > reloads_before and clock > 1) or clock > 10) then
        local e = view(world, eye)
        suite.assert_test("L6_a_reload_keeps_the_look",
            reloads > reloads_before and e.tonemapping == "Reinhard" and near(e.ambient, 50) and not e.smaa,
            "reloads=" .. reloads .. " " .. says(e))
        commands:entity(named(world, "look b"):id()):insert({
            ["camera/look"] = { tonemapping = "Reinhard", ambient_brightness = 77, smaa = false },
        })
        step("changed")

    elseif phase == "changed" and (near(view(world, eye).ambient, 77) or clock > 10) then
        local e, f = view(world, eye), view(world, fixed)
        suite.assert_test("L6_after_a_reload_a_changed_look_reaches_every_lens",
            near(e.ambient, 77) and near(f.ambient, 77), says(e) .. " / " .. says(f))
        commands:entity(named(world, "look b"):id()):remove("camera/look")
        step("gone")

    elseif phase == "gone" and (view(world, eye).ambient == nil or clock > 10) and clock > 0.3 then
        local e, f, p = view(world, eye), view(world, fixed), view(world, plain)
        suite.assert_test("L7_the_last_look_removed_puts_back_the_defaults",
            e.tonemapping == "TonyMcMapface" and e.ambient == nil and e.bloom == nil and not e.smaa
                and f.tonemapping == "TonyMcMapface" and f.ambient == nil and f.bloom == nil and not f.smaa,
            says(e) .. " / " .. says(f))
        suite.assert_test("L2_an_unmarked_camera_is_still_unwritten",
            p.tonemapping == nil and p.ambient == nil and p.bloom == nil and not p.smaa, says(p))
        phase = "done"
        suite.finish("CameraLookSuite")
    end

    if phase ~= "done" and clock > 15 then
        suite.assert_test("L0_reached_" .. phase, false, "stuck in phase '" .. phase .. "' for 15 s")
        phase = "done"
        suite.finish("CameraLookSuite")
    end
end):in_set("zz/camera_look_suite")
