-- --host
-- `hide_head` on a server, headless: what it declares for the network, and its defaults.
--
--   S1 `hide_head` is synced from the server to its owner alone, so only the owner's screen hides
--      the head, filled with its scale and no `joint`, which the owner's client finds on the model
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local suite = require("modules/core/test_helpers.lua").create_suite("HideHeadServerSuite")

app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
end)

local phase, clock, done = "spawn", 0, false

app:add_systems(Update, { World, Commands }, function(world, commands)
    clock = clock + (world:delta_time() or 0)
    if done then return end
    local e = world:query({ with = { "zz/subject", "core/net/sync", "hide_head" } })[1]
    if phase == "spawn" then
        commands:spawn({ ["zz/subject"] = {}, hide_head = {} })
        phase, clock = "check", 0
    elseif phase == "check" and e and e:get("core/net/sync").hide_head and clock > 0.3 then
        local sync, hide = e:get("core/net/sync").hide_head, e:get("hide_head")
        suite.assert_test("S1_synced_to_its_owner_alone_with_its_scale_and_no_joint_named",
            sync.authority == "server" and sync.target == "owner" and hide.scale == 0.001 and hide.joint == nil,
            string.format("authority %s, target %s, scale %s, joint %s", tostring(sync.authority), tostring(sync.target),
                tostring(hide.scale), tostring(hide.joint)))
        done = true
        suite.finish("HideHeadServerSuite")
    end
    if not done and clock > 10 then
        suite.assert_test("S0_reached_" .. phase, false, "")
        done = true
        suite.finish("HideHeadServerSuite")
    end
end):in_set("zz/hide_head_server_drive")
