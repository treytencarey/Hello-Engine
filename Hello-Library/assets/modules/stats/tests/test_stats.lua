-- --host --headless
-- `stats` on a server, headless: entries registered by hand as a sub-mod would, rates and
-- instant changes, bounds, and re-basing.
--
--   S1 the current values start at the entries, and the server's base time is set
--   S2 a value rate moves the value, clamped at min; a max rate moves the max, and the value
--      follows it down
--   S3 two changes written in one frame both land, max first, then the value, clamped
--   S4 a change naming no entry is dropped, and `stats/change` is emptied
--   S5 with no change and no rate, the entries are not written again (no edge to the owner), not even
--      by a re-base every 0.25 s, and `stats/now` does not change (a UI that runs on its change does
--      not run)
--   S6 a rate replaced while another is in force re-bases the entries at once, so the owner
--      gets fresh values; the time before it ran under the old rate
--   S7 value_set and max_set set, then clamp
--   S9 `stats` is synced from the server to its owner alone; while a rate is in force the entries
--      are re-based every `rebase` seconds (a second player's, 0.25)
--   S8 a reload of the server half (edited, then put back): the values carry on from where they
--      were under the rate in force, and the rate still moves them

require("modules/core/init.lua")
local Time = require("bevy::time::Time")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local MessageReader = require("bevy::prelude").MessageReader

local suite = helpers.create_suite("StatsSuite")
local T = suite.assert_test

app:add_systems(Startup, { Commands }, function(commands)
    commands:insert_resource("core/hot_reload/settings", { poll_interval = 0, debounce = 0 })
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
end)

-- A reload made as an edit makes one: the file gets a line, and is put back once that re-ran (a
-- second reload). `reload.seen` counts the changes to it the watcher reported.
local reload = { file = "assets/modules/stats/server/init.lua", key = "stats/server/init.lua", seen = 0 }
app:add_systems(Update, { MessageReader["core/hot_reload/file_changed"] }, function(changed)
    for _, event in ipairs(changed:read()) do
        if tostring(event.path):find(reload.key, 1, true) then reload.seen = reload.seen + 1 end
    end
end)

-- Counts every write of `stats` the owner would receive, and every change of `stats/now` a UI would
-- run on, after `stats` writes it.
local writes, shown, rebased = 0, 0, 0
app:add_systems(Update, { Query[{ changed = { "stats" }, with = { "zz/player" } }] }, function(changed)
    writes = writes + #changed:iter()
end)
app:add_systems(Update, { Query[{ changed = { "stats" }, with = { "zz/second" } }] }, function(changed)
    rebased = rebased + #changed:iter()
end)
local stilled = 0
app:add_systems(Update, { Query[{ changed = { "stats" }, with = { "zz/still" } }] }, function(changed)
    stilled = stilled + #changed:iter()
end)
app:add_systems(Update, { Query[{ changed = { "stats/now" }, with = { "zz/player" } }] }, function(changed)
    shown = shown + #changed:iter()
end):after("stats/now")

local function near(a, b, eps) return type(a) == "number" and math.abs(a - b) < (eps or 0.05) end

local phase, clock = "spawn", 0
local ids = {}

-- The suite's clock is the engine's `Time`, the one the stats run on.
app:add_systems(Update, { World, Commands, Res[Time] }, function(world, commands, time)
    clock = clock + time:delta_secs()
    local function step(next_phase) phase, clock = next_phase, 0 end
    local p = world:query({ with = { "zz/player" }, optional = { "stats", "stats/now", "stats/base", "stats/change", "core/net/sync" } })[1]
    local now = p and p:has("stats/now") and p:get("stats/now") or {}

    if phase == "spawn" then
        ids.player = commands:spawn({
            ["zz/player"] = {},
            stats = { rebase = 100, of = {
                a = { value = 50, min = 0, max = 100, initial_max = 100 },
                b = { value = 10, min = 1, max = 100, initial_max = 100 },
            } },
        }):id()
        commands:spawn({
            ["zz/second"] = {},
            stats = { rebase = 0.25, of = { a = { value = 50, min = 0, max = 100, initial_max = 100 } } },
            ["stats/rates"] = { a = { value = { drain = -1 } } },
        })
        commands:spawn({
            ["zz/still"] = {},
            stats = { rebase = 0.25, of = { a = { value = 50, min = 0, max = 100, initial_max = 100 } } },
        })
        step("start")

    elseif phase == "start" then
        if now.a == nil and clock < 5 then return end
        T("S1 the current values start at the entries", near((now.a or {}).value, 50) and near((now.b or {}).value, 10),
            "a=" .. tostring(now.a and now.a.value) .. " b=" .. tostring(now.b and now.b.value))
        T("S1 the server's base time is set", p:has("stats/base"), "")
        commands:entity(ids.player):insert({ ["stats/rates"] = {
            a = { value = { drain = -20 } },
            b = { value = { drain = -50 } },
        } })
        step("rates")

    elseif phase == "rates" then
        if clock < 1 then return end
        T("S2 a value rate moves the value", near(now.a.value, 30, 3), "a=" .. tostring(now.a.value))
        T("S2 the value stops at min", near(now.b.value, 1), "b=" .. tostring(now.b.value))
        commands:entity(ids.player):insert({ ["stats/rates"] = { a = { max = { decay = -40 } } } })
        step("max")

    elseif phase == "max" then
        if clock < 1.5 then return end
        T("S2 a max rate moves the max, and the value follows it down",
            near(now.a.max, 40, 4) and now.a.value <= now.a.max + 1e-6,
            "max=" .. tostring(now.a.max) .. " value=" .. tostring(now.a.value))
        commands:entity(ids.player):insert({ ["stats/rates"] = {} })
        step("still")

    elseif phase == "still" then
        if clock < 0.2 then return end
        ids.value = now.a.value
        commands:entity(ids.player):entry("stats/change"):or_default():and_modify(function(c)
            c.one = { stat = "a", delta = 5 }
        end)
        commands:entity(ids.player):entry("stats/change"):or_default():and_modify(function(c)
            c.two = { stat = "a", delta = 2, max_delta = 30 }
            c.ghost = { stat = "nobody", delta = 5 }
        end)
        step("changes")

    elseif phase == "changes" then
        if clock < 0.3 then return end
        T("S3 two changes in one frame both land", near(now.a.value, ids.value + 7, 0.01),
            "before=" .. tostring(ids.value) .. " after=" .. tostring(now.a.value))
        local pending = p:has("stats/change") and p:get("stats/change") or {}
        T("S4 the change naming no entry is dropped and stats/change emptied", next(pending) == nil and now.nobody == nil, "")
        writes, shown, stilled = 0, 0, 0
        step("quiet")

    elseif phase == "quiet" then
        if clock < 1 then return end
        T("S5 no change and no rate: the entries are not written again, and stats/now does not change",
            writes == 0 and shown == 0 and stilled == 0, "writes=" .. writes .. " stats/now changed " .. shown
                .. " times, a still stat re-based every 0.25 s written " .. stilled .. " times")
        commands:entity(ids.player):insert({ ["stats/rates"] = { a = { value = { regen = 10 } } } })
        step("regen")

    elseif phase == "regen" then
        if clock < 0.5 then return end
        writes, ids.value = 0, now.a.value
        commands:entity(ids.player):insert({ ["stats/rates"] = { a = { value = { regen = 0 } } } })
        step("rebase")

    elseif phase == "rebase" then
        if writes == 0 and clock < 1 then return end
        local entry = p:get("stats").of.a
        T("S6 a replaced rate re-bases the entries at once, the time before under the old rate",
            writes >= 1 and clock < 0.5 and near(entry.value, ids.value, 0.5),
            "writes=" .. writes .. " after " .. clock .. " entry=" .. tostring(entry.value) .. " shown=" .. tostring(ids.value))
        commands:entity(ids.player):insert({ ["stats/rates"] = {} })
        commands:entity(ids.player):entry("stats/change"):or_default():and_modify(function(c)
            c.set = { stat = "a", max_set = 60, value_set = 200 }
        end)
        step("set")

    elseif phase == "set" then
        if clock < 0.3 then return end
        local entry = p:get("stats").of.a
        T("S7 max_set sets the max, value_set the value, clamped", near(now.a.max, 60, 0.01) and near(now.a.value, 60, 0.01)
            and near(entry.value, 60, 0.01), "max=" .. tostring(now.a.max) .. " value=" .. tostring(now.a.value))
        local sync = p:get("core/net/sync") or {}
        T("S9 synced from the server to its owner alone, re-based every rebase seconds while a rate runs",
            sync.stats ~= nil and sync.stats.authority == "server" and sync.stats.target == "owner"
                and rebased >= 8 and rebased <= 40,
            "sync " .. tostring(sync.stats and sync.stats.authority) .. "/" .. tostring(sync.stats and sync.stats.target)
                .. ", the second player's entries written " .. rebased .. " times")
        commands:entity(ids.player):entry("stats/change"):or_default():and_modify(function(c)
            c.low = { stat = "a", value_set = 10 }
        end)
        commands:entity(ids.player):insert({ ["stats/rates"] = { a = { value = { regen = 10 } } } })
        step("before_reload")

    elseif phase == "before_reload" then
        if clock < 1 then return end
        ids.value, ids.seen = now.a.value, reload.seen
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
        if clock < 1 then return end
        -- About 10 a second since the reload began: past what it was, and within the max.
        T("S8 a reload: the values carry on under the rate in force, which still moves them",
            reload.seen >= ids.seen + 2 and now.a.value > ids.value + 5 and now.a.value <= now.a.max,
            "reloads=" .. (reload.seen - ids.seen) .. " before=" .. tostring(ids.value) .. " after=" .. tostring(now.a.value))
        suite.finish("StatsSuite")
        step("done")
    end
end)
