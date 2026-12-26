-- --headless
-- `stats` on a client, headless: the owner's prediction. The server's entries are written by
-- hand, as their sync would land them.
--
--   P1 with no rates the prediction shows the server's entries, and `stats/now`, still, does not
--      change (a UI that runs on its change does not run)
--   P2 a rate of this client's own moves the shown value at once, with no entry from the server; a
--      game's own stat (the suite's oxygen fixture, its rate from its shared half) likewise
--   P3 new entries close to the prediction ease to them: right after, the shown value is still
--      near the prediction; after `ease`, it is the entries' value
--   P4 new entries far from the prediction (past `snap`) snap at once
--   P5 a rate replaced on this client counts only from its write: the time before ran under
--      the old rate
--   P6 a reload of the client half (edited, then put back) while the prediction is well past the
--      entries: the shown value carries on from the prediction, not back to the entries

require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local Time = require("bevy::time::Time")
local helpers = require("modules/core/test_helpers.lua")
local MessageReader = require("bevy::prelude").MessageReader

local suite = helpers.create_suite("StatsPredictSuite")
local T = suite.assert_test

app:add_systems(Startup, { Commands }, function(commands)
    commands:insert_resource("core/hot_reload/settings", { poll_interval = 0, debounce = 0 })
    commands:spawn({ ["core/world/net"] = { mode = "client" }, ["core/net/sync"] = false })
end)

-- A reload made as an edit makes one: the file gets a line, and is put back once that re-ran (a
-- second reload). `reload.seen` counts the changes to it the watcher reported.
local reload = { file = "assets/modules/stats/client/init.lua", key = "stats/client/init.lua", seen = 0 }
app:add_systems(Update, { MessageReader["core/hot_reload/file_changed"] }, function(changed)
    for _, event in ipairs(changed:read()) do
        if tostring(event.path):find(reload.key, 1, true) then reload.seen = reload.seen + 1 end
    end
end)

-- Every change of `stats/now` a UI would run on, after `stats` writes it.
local shown = 0
app:add_systems(Update, { Query[{ changed = { "stats/now" }, with = { "zz/player" } }] }, function(changed)
    shown = shown + #changed:iter()
end):after("stats/now")

local function near(a, b, eps) return type(a) == "number" and math.abs(a - b) < (eps or 0.05) end

local phase, clock = "spawn", 0
local ids = {}

app:add_systems(Update, { World, Commands, Res[Time] }, function(world, commands, time)
    clock = clock + time:delta_secs()
    local function step(next_phase) phase, clock = next_phase, 0 end
    local p = world:query({ with = { "zz/player" }, optional = { "stats/now" } })[1]
    local oxy = world:query({ with = { "zz/oxygen" }, optional = { "stats/now" } })[1]
    local now = p and p:has("stats/now") and p:get("stats/now") or {}
    local a = now.a or {}

    if phase == "spawn" then
        ids.player = commands:spawn({
            ["zz/player"] = {},
            stats = { rebase = 1, snap = 2, ease = 0.5, of = {
                a = { value = 50, min = 0, max = 100, initial_max = 100 },
            } },
        }):id()
        commands:spawn({
            ["zz/oxygen"] = {},
            ["stats/tests/fixtures/zz_oxygen"] = {},
            stats = { of = { oxygen = { value = 50, min = 0, max = 50, initial_max = 50 } } },
        })
        step("start")

    elseif phase == "start" then
        if a.value == nil and clock < 5 then return end
        shown = 0
        step("still")

    elseif phase == "still" then
        if clock < 1 then return end
        T("P1 with no rates, the server's entries, and stats/now still", near(a.value, 50) and near(a.max, 100) and shown == 0,
            "value=" .. tostring(a.value) .. ", stats/now changed " .. shown .. " times")
        commands:entity(ids.player):insert({ ["stats/rates"] = { a = { value = { sprint = -10 } } } })
        step("rate")

    elseif phase == "rate" then
        if clock < 0.5 then return end
        T("P2 this client's rate moves the shown value at once", a.value < 49 and a.value >= 44.5, "value=" .. tostring(a.value))
        local o = oxy and oxy:has("stats/now") and oxy:get("stats/now").oxygen or {}
        T("P2 a game's own stat is predicted from its own rate", type(o.value) == "number" and o.value < 45 and o.value > 30,
            "oxygen=" .. tostring(o.value))
        ids.shown = a.value
        commands:entity(ids.player):insert({ stats = { rebase = 1, snap = 2, ease = 0.5, of = {
            a = { value = a.value - 1, min = 0, max = 100, initial_max = 100 },
        } } })
        step("ease")

    elseif phase == "ease" then
        if clock < 0.05 then return end
        if ids.eased == nil then
            ids.eased = true
            T("P3 entries near the prediction ease: right after, still near what was shown",
                a.value > ids.shown - 1 - 0.2 and a.value < ids.shown + 0.01 and a.value > ids.shown - 1.5,
                "shown=" .. tostring(ids.shown) .. " now=" .. tostring(a.value))
        end
        if clock < 0.7 then return end
        -- eased away: the entries' value under the rate since, 1 below what was shown then
        T("P3 ... and after `ease`, the entries' value", near(a.value, ids.shown - 1 - 10 * clock, 0.4),
            "shown=" .. tostring(ids.shown) .. " now=" .. tostring(a.value) .. " after " .. clock)
        commands:entity(ids.player):insert({ ["stats/rates"] = {} })
        step("settle")

    elseif phase == "settle" then
        if clock < 0.2 then return end
        ids.settled = a.value
        commands:entity(ids.player):insert({ stats = { rebase = 1, snap = 2, ease = 0.5, of = {
            a = { value = 10, min = 0, max = 100, initial_max = 100 },
        } } })
        step("snap")

    elseif phase == "snap" then
        if clock < 0.05 then return end
        T("P4 entries far from the prediction snap at once", near(a.value, 10, 0.01), "now=" .. tostring(a.value))
        commands:entity(ids.player):insert({ ["stats/rates"] = { a = { value = { regen = 20 } } } })
        step("old")

    elseif phase == "old" then
        if clock < 0.5 then return end
        ids.before = a.value
        commands:entity(ids.player):insert({ ["stats/rates"] = { a = { value = { regen = 0 } } } })
        step("replaced")

    elseif phase == "replaced" then
        if clock < 0.5 then return end
        T("P5 a replaced rate counts only from its write", near(a.value, ids.before, 0.5) and ids.before > 15,
            "before=" .. tostring(ids.before) .. " now=" .. tostring(a.value))
        commands:entity(ids.player):insert({ ["stats/rates"] = { a = { value = { regen = 10 } } } })
        step("before_reload")

    elseif phase == "before_reload" then
        if clock < 0.5 then return end
        -- The entries are still 10; the prediction is past `snap` from them.
        ids.before, ids.seen = a.value, reload.seen
        reload.original = read_file_bytes(reload.file)
        write_file_bytes(reload.file, reload.original .. "\n-- zz reload\n")
        step("reloading")

    elseif phase == "reloading" then
        if reload.seen == ids.seen and clock < 5 then return end
        write_file_bytes(reload.file, reload.original)
        step("putting_back")

    elseif phase == "putting_back" then
        if reload.seen < ids.seen + 2 and clock < 5 then return end
        step("reloaded")

    elseif phase == "reloaded" then
        if clock < 0.5 then return end
        T("P6 a reload: the shown value carries on from the prediction, not back to the entries",
            reload.seen >= ids.seen + 2 and a.value > ids.before + 2,
            "reloads=" .. (reload.seen - ids.seen) .. " before=" .. tostring(ids.before) .. " now=" .. tostring(a.value))
        suite.finish("StatsPredictSuite")
        step("done")
    end
end)
