-- --host --headless
-- `pass_through` on player-shaped dynamic capsules over a floor. Each pair starts overlapping,
-- 0.1 m apart, as players sharing a spawn point do.
--
--   P1 two plain capsules push each other apart (the control: the overlap is a real contact)
--   P2 two pass_through capsules stay overlapping, and both stand on the floor
--   P3 a pass_through capsule and a plain one push each other apart: it passes only its own kind
--   P4 a pass_through capsule and a body in another group (a limb of `avatar/ragdoll`, in 32) push
--      each other apart
--   P5 filters another mod narrowed (32 left out, as a limp character's) stay narrowed under it,
--      and a body that meets nothing (a fall's NONE) meets nothing still
--   P6 a hot reload of the shared half: the pair still overlaps, and no body's groups change
--   P7 taken off one of the pair: its groups are every group again, the narrowed body's without 32
--      still, and the pair push apart
--   P8 it is synced from the server, as every copy of a body needs it
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")

local suite = helpers.create_suite("PassThroughSuite")
local SHARED = "modules/pass_through/shared/init.lua"
local NARROWED = "GROUP_1|GROUP_2|GROUP_3|GROUP_4|GROUP_5|GROUP_6|GROUP_7|GROUP_8|GROUP_9|GROUP_10|GROUP_11|"
    .. "GROUP_12|GROUP_13|GROUP_14|GROUP_15|GROUP_16|GROUP_17|GROUP_18|GROUP_19|GROUP_20|GROUP_21|GROUP_22|"
    .. "GROUP_23|GROUP_24|GROUP_25|GROUP_26|GROUP_27|GROUP_28|GROUP_29|GROUP_30|GROUP_31"

local function capsule(name, x, z, extra)
    local c = {
        ["zz/body"] = { name = name },
        Transform = { translation = { x = x, y = 1.2, z = z } },
        Collider3d = { capsule_y = { radius = 0.4, half_height = 0.5 } },
        RigidBody3d = "Dynamic",
        LockedAxes3d = "ROTATION_LOCKED_X | ROTATION_LOCKED_Y | ROTATION_LOCKED_Z",
    }
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end

app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
    commands:spawn({
        Transform = { translation = { x = 0, y = -0.5, z = 0 } },
        Collider3d = { cuboid = { hx = 100, hy = 0.5, hz = 100 } },
        RigidBody3d = "Fixed",
    })
    local pass = { pass_through = {} }
    commands:spawn(capsule("plain_a", 0, 0))
    commands:spawn(capsule("plain_b", 0.1, 0))
    commands:spawn(capsule("pass_a", 0, 10, pass))
    commands:spawn(capsule("pass_b", 0.1, 10, pass))
    commands:spawn(capsule("mixed_pass", 0, 20, pass))
    commands:spawn(capsule("mixed_plain", 0.1, 20))
    commands:spawn(capsule("limb_pass", 0, 30, pass))
    commands:spawn(capsule("limb", 0.1, 30, { CollisionGroups3d = { memberships = "GROUP_32", filters = "ALL" } }))
    commands:spawn(capsule("narrow", 0, 40, {
        pass_through = {}, CollisionGroups3d = { memberships = "ALL", filters = NARROWED },
    }))
    commands:spawn(capsule("ghost", 0, 50, {
        pass_through = {}, CollisionGroups3d = { memberships = "ALL", filters = "NONE" },
    }))
end)

local function body(world, name)
    for _, e in ipairs(world:query({ with = { "zz/body" }, optional = { "CollisionGroups3d", "pass_through", "core/net/sync" } })) do
        if e:get("zz/body").name == name then return e end
    end
end

local function at(world, name)
    return world:get_entity(body(world, name):id()).GlobalTransform:compute_transform().translation
end

local function apart(world, a, b)
    local p, q = at(world, a), at(world, b)
    return math.sqrt((p.x - q.x) ^ 2 + (p.z - q.z) ^ 2)
end

-- Groups read back as names in the engine's order; put in number order to compare.
local function sorted(value)
    local ks = {}
    for k in string.gmatch(value, "GROUP_(%d+)") do ks[#ks + 1] = tonumber(k) end
    if #ks == 0 then return value end
    table.sort(ks)
    for i, k in ipairs(ks) do ks[i] = "GROUP_" .. k end
    return table.concat(ks, "|")
end

local function groups(world, name)
    local g = body(world, name):get("CollisionGroups3d")
    return g and (sorted(g.memberships) .. " / " .. sorted(g.filters)) or "none"
end

local steps, at_step, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

local narrowed_on
step(after(2.5), function(world, commands)
    narrowed_on = groups(world, "narrow")
    local d = apart(world, "plain_a", "plain_b")
    suite.assert_test("P1_two_plain_capsules_push_each_other_apart", d > 0.6, string.format("apart %.2f", d))

    d = apart(world, "pass_a", "pass_b")
    local ya, yb = at(world, "pass_a").y, at(world, "pass_b").y
    suite.assert_test("P2_two_pass_through_capsules_overlap_and_stand_on_the_floor",
        d < 0.2 and math.abs(ya - 0.9) < 0.1 and math.abs(yb - 0.9) < 0.1,
        string.format("apart %.2f, centres at %.2f and %.2f (0.9 standing)", d, ya, yb))

    d = apart(world, "mixed_pass", "mixed_plain")
    suite.assert_test("P3_a_pass_through_capsule_and_a_plain_one_push_apart", d > 0.6, string.format("apart %.2f", d))

    d = apart(world, "limb_pass", "limb")
    suite.assert_test("P4_a_pass_through_capsule_meets_a_body_in_group_32", d > 0.6,
        string.format("apart %.2f, groups %s", d, groups(world, "limb_pass")))

    commands:entity(body(world, "narrow"):id()):remove("pass_through")
    -- P5 read before the removal lands, in the next step
end)
step(after(0.3), function(world)
    -- a real reload: the mod's own file written again with the same bytes
    write_file_bytes("assets/" .. SHARED, read_file_bytes("assets/" .. SHARED))
end)
local before
step(after(0.1), function(world)
    before = groups(world, "pass_a") .. " " .. groups(world, "pass_b") .. " " .. groups(world, "mixed_plain")
end)
step(after(2), function(world, commands)
    local now = groups(world, "pass_a") .. " " .. groups(world, "pass_b") .. " " .. groups(world, "mixed_plain")
    local d = apart(world, "pass_a", "pass_b")
    suite.assert_test("P6_after_a_hot_reload_the_pair_still_overlaps_and_no_groups_change",
        d < 0.2 and now == before and groups(world, "pass_a") == "GROUP_31 / " .. string.gsub(NARROWED, "|GROUP_31$", "") .. "|GROUP_32",
        string.format("apart %.2f, groups %s (before the reload %s)", d, now, before))
    commands:entity(body(world, "pass_b"):id()):remove("pass_through")
end)
step(after(2.5), function(world)
    local d = apart(world, "pass_a", "pass_b")
    local back, narrow = groups(world, "pass_b"), groups(world, "narrow")
    local ghost = groups(world, "ghost")
    suite.assert_test("P5_filters_another_mod_narrowed_stay_narrowed",
        narrowed_on == "GROUP_31 / " .. string.gsub(NARROWED, "|GROUP_31$", "") and narrow == "ALL / " .. NARROWED
            and ghost == "GROUP_31 / NONE",
        string.format("with it %s, taken off %s, the one meeting nothing %s", narrowed_on, narrow, ghost))
    local sync = body(world, "pass_a"):get("core/net/sync")
    suite.assert_test("P8_synced_from_the_server", sync and sync.pass_through and sync.pass_through.authority == "server",
        string.format("sync %s", tostring(sync and sync.pass_through and sync.pass_through.authority)))
    suite.assert_test("P7_taken_off_it_is_in_every_group_again_and_the_pair_push_apart",
        d > 0.6 and back == "ALL / ALL",
        string.format("apart %.2f, groups %s", d, back))
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at_step]
    if s == nil then
        done = true
        suite.finish("PassThroughSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at_step, mark = at_step + 1, t
    elseif t - mark > 20 then
        suite.assert_test("P0_stuck_at_step_" .. at_step, false, "")
        done = true
        suite.finish("PassThroughSuite")
    end
end)
