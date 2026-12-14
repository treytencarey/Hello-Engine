-- A measure, not a gate (the runner takes only `test*.lua`): the time a frame of `vr/avatar`'s solve,
-- each part mod's and `lod`'s, from their `lua/` rows in `DiagnosticsStore`, and the whole frame's, for each count of bodies in `STEPS` on
-- the Unreal test model, each playing its idle with both hands, head and fingers tracked. The solve's
-- row leaves out its writes landing at the sync point; the frame's has them. With no camera every
-- body is posed whole; the last step adds one at the grid's corner, so `detail` applies. Run from
-- Hello-Library:
--   hello --script modules/vr/avatar/tests/bench_avatar_solve.lua --host --headless
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local DiagnosticsStore = require("bevy::diagnostic::DiagnosticsStore")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("AvatarSolveBench")

local STEPS = { { n = 1 }, { n = 8 }, { n = 25 }, { n = 50 }, { n = 50, camera = { x = 0, y = 1.6, z = 0 } } }
-- frames, not seconds: a row averages over its last 120 samples, and at 50 bodies three seconds is
-- fewer frames than that, so the average would still hold frames with fewer bodies
local SETTLE = 150

local IDENTITY = { x = 0, y = 0, z = 0, w = 1 }
local other

local function body(commands, k)
    commands:spawn({
        ["zz/body"] = {},
        ["vr/avatar"] = {},
        avatar = {},
        ["vr/avatar/pose"] = {
            h = { p = { x = 0, y = 0.7, z = 0.03 }, r = IDENTITY },
            cl = { p = { x = 0.35, y = 0.35, z = 0.2 }, r = IDENTITY },
            cr = { p = { x = -0.3, y = 0.6, z = 0.25 }, r = IDENTITY },
            by = 0,
            fl = { 0.3, 0.6, 0.6, 0.6, 0.6 },
            fr = { 0.5, 1, 0.5, 0.5, 0.5 },
            conf = { h = 2, l = 2, r = 2 },
        },
        animation = {
            model = "modules/avatar/tests/fixtures/humanoid_ue",
            scene = ".gltf#Scene0",
            clips = { idle = ".gltf#Animation0" },
        },
        ["core/net/owner"] = other,
        ["core/net/sync"] = false,
        Transform = { translation = { x = 2 * (k % 10), y = 0, z = 2 * math.floor(k / 10) } },
    })
end

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzavb" },
        ["core/net/sync"] = false,
    })
    other = commands:spawn({ ["zz/other_connection"] = {}, ["core/net/sync"] = false }):id()
end)

-- each system's set, in the order they run
local PARTS = { "vr/avatar/hands", "vr/avatar/grow", "avatar/solve", "vr/avatar/solve", "vr/avatar/legs/plan", "avatar/torso", "vr/avatar/legs", "avatar/arms",
    "avatar/fingers", "lod/view" }

local function rows(store, n, label)
    local got = {}
    for _, row in ipairs(store:iter()) do
        got[row:path()] = row:average() or -1
    end
    local parts, total = {}, 0
    for _, name in ipairs(PARTS) do
        local ms = got["lua/" .. name] or -1
        total = total + math.max(0, ms)
        parts[#parts + 1] = string.format("%s %.3f", name, ms / n)
    end
    print(string.format("[BENCH] %d bodies%s, ms a body: %s; all %.3f a body (%.3f ms); frame %.3f ms",
        n, label, table.concat(parts, ", "), total / n, total, got["frame_time"] or -1))
end

local t, mark, step, spawned, waiting, camera = 0, 0, 1, 0, true, false
app:add_systems(Update, { World, Commands, Res[DiagnosticsStore] }, function(world, commands, store)
    t = t + 1
    local want = STEPS[step]
    if want == nil then
        return
    end
    local n = want.n
    if spawned < n or (want.camera and not camera) then
        for k = spawned, n - 1 do
            body(commands, k)
        end
        if want.camera and not camera then
            camera = true
            commands:spawn({ Camera3d = {}, Camera = { is_active = true }, Transform = { translation = want.camera } })
        end
        spawned, waiting = n, true
        return
    end
    if waiting then
        -- counted only while waiting, so the measured frames carry no reads of the driver's
        local ready = 0
        for _, e in ipairs(world:query({ with = { "zz/body" }, optional = { "avatar/rig" } })) do
            local rig = e:get("avatar/rig")
            if rig and rig.ready then ready = ready + 1 end
        end
        if ready == n then
            waiting, mark = false, t
        end
    elseif not waiting and t - mark > SETTLE then
        rows(store, n, want.camera and " seen from a corner" or "")
        step = step + 1
        if STEPS[step] == nil then
            suite.assert_test("bench_ran", true, "")
            suite.finish("AvatarSolveBench")
        end
    end
end):in_set("zz/avatar_bench_drive")
