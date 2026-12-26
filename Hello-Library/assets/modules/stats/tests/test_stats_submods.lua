-- --host --headless
-- `stats/health`, `stats/stamina` and a game's own stat (the suite's fixture
-- `stats/tests/fixtures/zz_oxygen`, written as a project writes one) on a server, headless, on one
-- player, with `stats`. The owner's gait (`gait/active`) is written by hand, as a game's gait mod
-- would.
--
--   M1 each sub-mod registers its entry with its declared defaults
--   M2 the game's own stat: `stats` integrates its rate (5 a second) and applies a change to it
--   M3 stamina: sprinting drains at `drain`; the gait taken off, standing or walking regenerates
--      at `regen`; crouched at `regen × crouch_factor`
--   M4 stamina winded at its floor (1), and not until `min + recover`
--   M7 health at its floor marks `stats/health/empty`, and refilled, no longer
--   M8 a sub-mod taken off: its entry and its rates go, the others stay
--   M10 a reload of health's and stamina's halves (edited, then put back): the entries carry on
--       from where they were, not back to `base`, and the oxygen still drains
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local Time = require("bevy::time::Time")
local helpers = require("modules/core/test_helpers.lua")

local suite = helpers.create_suite("StatsSubmodsSuite")
local T = suite.assert_test

-- Hot reload, as an edit makes one: `reload.start(files)` gives each file (under `assets/`) a
-- line; `reload.step()`, called each frame, puts each back once that re-ran (a second reload) and
-- answers true when every file has re-run twice. `reload.count()` is the fewest re-runs of any.
local reload = { seen = {}, files = {}, original = {}, base = {} }
app:add_systems(Startup, { Commands }, function(commands)
    commands:insert_resource("core/hot_reload/settings", { poll_interval = 0, debounce = 0 })
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
end)
app:add_systems(Update, { require("bevy::prelude").MessageReader["core/hot_reload/file_changed"] }, function(changed)
    for _, event in ipairs(changed:read()) do
        local path = tostring(event.path):gsub("\\", "/")
        for _, f in ipairs(reload.files) do
            if path:sub(-#f) == f then reload.seen[f] = (reload.seen[f] or 0) + 1 end
        end
    end
end)
function reload.start(files)
    reload.files = files
    for _, f in ipairs(files) do
        reload.base[f] = reload.seen[f] or 0
        reload.original[f] = read_file_bytes("assets/" .. f)
        write_file_bytes("assets/" .. f, reload.original[f] .. "\n-- zz reload\n")
    end
end
function reload.count()
    local fewest
    for _, f in ipairs(reload.files) do
        local n = (reload.seen[f] or 0) - reload.base[f]
        if fewest == nil or n < fewest then fewest = n end
    end
    return fewest or 0
end
function reload.step()
    for _, f in ipairs(reload.files) do
        if (reload.seen[f] or 0) - reload.base[f] >= 1 and reload.original[f] ~= nil then
            write_file_bytes("assets/" .. f, reload.original[f]); reload.original[f] = nil
        end
    end
    return reload.count() >= 2
end

local function near(a, b, eps) return type(a) == "number" and math.abs(a - b) < (eps or 0.05) end
local function fmt(x) return string.format("%.2f", x or -1) end

local phase, clock = "spawn", 0
local ids, mark = {}, {}

app:add_systems(Update, { World, Commands, Res[Time] }, function(world, commands, time)
    clock = clock + time:delta_secs()
    local function step(next_phase) phase, clock = next_phase, 0 end
    local p = world:query({ with = { "zz/player" }, optional = {
        "stats", "stats/now", "stats/rates", "stats/stamina/winded", "stats/health/empty", "core/net/sync",
    } })[1]
    local of = p and p:has("stats") and p:get("stats").of or {}
    local now = p and p:has("stats/now") and p:get("stats/now") or {}
    local function change(key, c)
        commands:entity(ids.player):entry("stats/change"):or_default():and_modify(function(all) all[key] = c end)
    end

    if phase == "spawn" then
        ids.player = commands:spawn({
            ["zz/player"] = {},
            stats = { rebase = 0.5 },
            ["stats/health"] = {},
            ["stats/stamina"] = {},
            ["stats/tests/fixtures/zz_oxygen"] = {},
        }):id()
        step("registered")

    elseif phase == "registered" then
        if (of.health == nil or of.stamina == nil or of.oxygen == nil or now.oxygen == nil) and clock < 5 then return end
        T("M1 health registers 100, 0..100", of.health ~= nil and of.health.value == 100 and of.health.min == 0
            and of.health.max == 100, "")
        T("M1 stamina registers 100, 1..100", of.stamina ~= nil and of.stamina.value == 100 and of.stamina.min == 1, "")
        local sync = p:get("core/net/sync") or {}
        local st = sync["stats/stamina"] or {}
        T("M1 stamina is synced to its owner, health is not", st.authority == "server" and st.target == "owner"
            and sync["stats/health"] == nil, tostring(st.authority) .. "/" .. tostring(st.target))
        T("M1 the game's own stat registers 50", of.oxygen ~= nil and of.oxygen.initial_max == 50, "")
        mark.oxygen = now.oxygen.value
        change("drain", { stat = "stamina", delta = -50 })
        step("breathe")

    elseif phase == "breathe" then
        if clock < 1 then return end
        mark.breathed = mark.oxygen - now.oxygen.value
        mark.oxygen = now.oxygen.value
        change("tank", { stat = "oxygen", delta = 20 })
        step("tank")

    elseif phase == "tank" then
        if clock < 0.2 then return end
        T("M2 the game's own stat: its rate integrates and a change lands",
            near(mark.breathed, 5, 1) and near(now.oxygen.value, math.min(50, mark.oxygen + 20) - 1, 0.5),
            "breathed " .. fmt(mark.breathed) .. " a second, " .. fmt(mark.oxygen) .. " +20 -> " .. fmt(now.oxygen.value))
        step("sprint")

    elseif phase == "sprint" then
        if clock < 0.2 then return end
        mark.stamina = now.stamina.value
        commands:entity(ids.player):insert({ ["gait/active"] = { name = "sprint", moving = true } })
        step("sprinting")

    elseif phase == "sprinting" then
        if clock < 1 then return end
        T("M3 sprinting drains about 10 a second", near(mark.stamina - now.stamina.value, 10, 2),
            fmt(mark.stamina) .. " -> " .. fmt(now.stamina.value))
        commands:entity(ids.player):remove("gait/active")
        step("ungaited")

    elseif phase == "ungaited" then
        if clock < 0.2 then mark.stamina = now.stamina.value return end
        if clock < 1.2 then return end
        T("M3 the gait taken off mid-sprint: it regenerates", near(now.stamina.value - mark.stamina, 0.5, 0.15),
            fmt(mark.stamina) .. " -> " .. fmt(now.stamina.value))
        change("floor", { stat = "stamina", value_set = 1 })
        step("winded")

    elseif phase == "winded" then
        if not p:has("stats/stamina/winded") and clock < 3 then return end
        T("M4 winded at the floor", p:has("stats/stamina/winded"), fmt(now.stamina.value))
        commands:entity(ids.player):insert({ ["gait/active"] = { name = "walk", moving = true } })
        change("up", { stat = "stamina", value_set = 9 })
        step("walking")

    elseif phase == "walking" then
        if clock < 1 then return end
        T("M3 walking regenerates about 0.5 a second", now.stamina.value > 9.2 and now.stamina.value < 10,
            fmt(now.stamina.value))
        T("M4 still winded below min + recover", p:has("stats/stamina/winded"), fmt(now.stamina.value))
        mark.stamina = now.stamina.value
        commands:entity(ids.player):insert({ ["gait/active"] = { name = "crouch", moving = false } })
        step("crouched")

    elseif phase == "crouched" then
        if clock < 2 then return end
        T("M3 crouched regenerates at half", near(now.stamina.value - mark.stamina, 0.5, 0.15),
            fmt(mark.stamina) .. " -> " .. fmt(now.stamina.value))
        change("high", { stat = "stamina", value_set = 50 })
        step("recovered")

    elseif phase == "recovered" then
        if p:has("stats/stamina/winded") and clock < 3 then return end
        T("M4 no longer winded once past min + recover", not p:has("stats/stamina/winded"), fmt(now.stamina.value))
        change("hurt", { stat = "health", delta = -500 })
        step("empty")

    elseif phase == "empty" then
        if not p:has("stats/health/empty") and clock < 3 then return end
        T("M7 health at its floor: empty", p:has("stats/health/empty") and now.health.value == 0, fmt(now.health.value))
        change("heal", { stat = "health", delta = 50 })
        step("healed")

    elseif phase == "healed" then
        if p:has("stats/health/empty") and clock < 3 then return end
        T("M7 healed: no longer empty", not p:has("stats/health/empty") and near(now.health.value, 50), fmt(now.health.value))
        commands:entity(ids.player):remove("stats/stamina")
        step("removed")

    elseif phase == "removed" then
        if of.stamina ~= nil and clock < 3 then return end
        local rates = p:has("stats/rates") and p:get("stats/rates") or {}
        T("M8 stamina taken off: its entry and rates go, the others stay",
            of.stamina == nil and rates.stamina == nil and of.health ~= nil and of.oxygen ~= nil and rates.oxygen ~= nil, "")
        commands:entity(ids.player):insert({ ["stats/stamina"] = {} })
        change("full", { stat = "oxygen", value_set = 50 })
        step("before_reload")

    elseif phase == "before_reload" then
        if (of.stamina == nil or clock < 0.5) and clock < 3 then return end
        change("spent", { stat = "stamina", value_set = 40 })
        step("spent")

    elseif phase == "spent" then
        if clock < 0.3 then return end
        mark.oxygen, mark.health, mark.stamina = now.oxygen.value, now.health.value, now.stamina.value
        reload.start({
            "modules/stats/health/server/init.lua",
            "modules/stats/stamina/server/init.lua",
            "modules/stats/stamina/shared/init.lua",
        })
        step("reloading")

    elseif phase == "reloading" then
        if not reload.step() and clock < 8 then return end
        step("reloaded")

    elseif phase == "reloaded" then
        if clock < 1 then return end
        T("M10 a reload of health's and stamina's halves: the entries carry on, the oxygen still drains",
            reload.count() >= 2 and near(now.health.value, mark.health) and now.stamina.value < 50
                and now.stamina.value >= mark.stamina and now.oxygen.value < mark.oxygen - 2,
            "reloads=" .. reload.count() .. " health " .. fmt(mark.health) .. "->" .. fmt(now.health.value)
                .. " stamina " .. fmt(mark.stamina) .. "->" .. fmt(now.stamina.value)
                .. " oxygen " .. fmt(mark.oxygen) .. "->" .. fmt(now.oxygen.value))
        suite.finish("StatsSubmodsSuite")
        step("done")
    end
end)
