-- --host
-- `facing/look` on a server, headless: what it declares for the network, and its defaults.
--
--   S1 `facing/look` is synced from the server, filled with its threshold and rates
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local suite = require("modules/core/test_helpers.lua").create_suite("FacingLookServerSuite")

app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
end)

local phase, clock, done = "spawn", 0, false

app:add_systems(Update, { World, Commands }, function(world, commands)
    clock = clock + (world:delta_time() or 0)
    if done then return end
    local e = world:query({ with = { "zz/subject", "core/net/sync", "facing/look" } })[1]
    if phase == "spawn" then
        commands:spawn({ ["zz/subject"] = {}, ["facing/look"] = {} })
        phase, clock = "check", 0
    elseif phase == "check" and e and e:get("core/net/sync")["facing/look"] and clock > 0.3 then
        local sync, look = e:get("core/net/sync")["facing/look"], e:get("facing/look")
        suite.assert_test("S1_synced_from_the_server_with_its_threshold_and_rates",
            sync.authority == "server" and math.abs(look.threshold - math.rad(55)) < 1e-6
                and look.turn_rate == 10 and look.standing_turn_rate == 4,
            string.format("authority %s, threshold %s", tostring(sync.authority), tostring(look.threshold)))
        done = true
        suite.finish("FacingLookServerSuite")
    end
    if not done and clock > 10 then
        suite.assert_test("S0_reached_" .. phase, false, "")
        done = true
        suite.finish("FacingLookServerSuite")
    end
end):in_set("zz/facing_look_server_drive")
