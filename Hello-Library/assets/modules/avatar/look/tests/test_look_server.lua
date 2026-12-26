-- --host
-- `avatar/look` on a server, headless: what it declares for the network, and its defaults.
--
--   S1 `avatar/look` is synced from the server, filled with its limits and rates, and with no
--      `from` or `chain`, which each client finds on the model
--   S2 `avatar/look/aim` is declared with client authority, so the owner's look reaches everyone
--   S3 taken off a player that stays, the aim's entry goes
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local suite = require("modules/core/test_helpers.lua").create_suite("AvatarLookServerSuite")

app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
end)

local phase, clock, done = "spawn", 0, false

local function subject(world)
    return world:query({ with = { "zz/subject", "core/net/sync" }, optional = { "avatar/look" } })[1]
end

app:add_systems(Update, { World, Commands }, function(world, commands)
    clock = clock + (world:delta_time() or 0)
    if done then return end
    local e = subject(world)
    if phase == "spawn" then
        -- a camera too, as a player has, so the entity keeps other synced components
        commands:spawn({ ["zz/subject"] = {}, ["avatar/look"] = {}, camera = {} })
        phase, clock = "check", 0
    elseif phase == "check" and e and e:get("core/net/sync")["avatar/look/aim"] and clock > 0.3 then
        local sync, look = e:get("core/net/sync"), e:get("avatar/look")
        suite.assert_test("S1_synced_from_the_server_with_its_defaults_and_no_joints_named",
            sync["avatar/look"] ~= nil and sync["avatar/look"].authority == "server"
                and math.abs(look.yaw_limit - math.rad(55)) < 1e-6 and math.abs(look.pitch_limit - math.rad(40)) < 1e-6
                and look.send_rate == 10 and look.ease == 10 and look.from == nil and look.chain == nil,
            string.format("sync %s, yaw_limit %s, chain %s", tostring(sync["avatar/look"] and sync["avatar/look"].authority),
                tostring(look.yaw_limit), tostring(look.chain)))
        suite.assert_test("S2_the_aim_is_declared_with_client_authority", sync["avatar/look/aim"].authority == "client",
            tostring(sync["avatar/look/aim"].authority))
        commands:entity(e:id()):remove("avatar/look")
        phase, clock = "removed", 0
    elseif phase == "removed" and clock > 0.5 then
        local sync = e and e:get("core/net/sync") or {}
        suite.assert_test("S3_taken_off_the_aims_entry_goes", e ~= nil and sync.camera ~= nil and sync["avatar/look/aim"] == nil,
            tostring(e))
        done = true
        suite.finish("AvatarLookServerSuite")
    end
    if not done and clock > 10 then
        suite.assert_test("S0_reached_" .. phase, false, "")
        done = true
        suite.finish("AvatarLookServerSuite")
    end
end):in_set("zz/look_server_drive")
