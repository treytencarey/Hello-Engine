-- --host
-- `zone/pass_through` on a world's server, with players as the spawner makes them for connected
-- clients, moved as their clients move them. Zone A, of this kind, stands over the spawn point, and
-- D, of this kind, overlaps its side; B, of this kind, and C, a zone of no kind, stand apart.
--
--   T1 two players spawned on the point in A have `pass_through` in the frame core first sends
--      them, synced from the server
--   T2 one walks out of every zone: `pass_through` goes
--   T3 into C, a zone of no kind: none
--   T4 into B: it has it again
--   T5 B despawned while it stands there: none
--   T6 a hot reload of the server half: the one in A keeps it, and one walking into A after it
--      gets it
--   T10 from A into D, of this kind and overlapping A, through where they overlap: kept, in D alone
--   T7 C made this kind while one stands in it: it gets it
--   T8 `player` taken off one that stays: `pass_through` goes
--   T9 every zone of this kind despawned: the last one standing in one loses it
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local Net = require("modules/core/net/shared/net.lua")

local suite = require("modules/core/test_helpers.lua").create_suite("ZonePassThroughSuite")
local SERVER = "modules/zone/pass_through/server/init.lua"

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
    commands:spawn({ ["player/spawner"] = {}, ["core/net/sync"] = false })
    commands:spawn({
        Name = "zz_point",
        Transform = { translation = { x = 0, y = 0, z = 0 } },
        ["player/spawner/point"] = {},
        ["core/net/sync"] = false,
    })
    for _, z in ipairs({
        { name = "a", at = { x = 0, y = 1, z = 0 }, kind = true },
        { name = "b", at = { x = 20, y = 1, z = 0 }, kind = true },
        { name = "c", at = { x = 0, y = 1, z = 20 } },
        { name = "d", at = { x = 3, y = 1, z = 0 }, kind = true },
    }) do
        commands:spawn({
            ["zz/zone"] = { name = z.name },
            Transform = { translation = z.at },
            zone = {},
            ["zone/pass_through"] = z.kind and {} or nil,
            ["core/net/sync"] = false,
        })
    end
end)

local function zone(world, name)
    for _, z in ipairs(world:query({ with = { "zz/zone" }, optional = { "zone/inside" } })) do
        if z:get("zz/zone").name == name then return z end
    end
end

local function player(world, client_id)
    for _, p in ipairs(world:query({ with = { "core/net/owner" }, optional = { "player", "pass_through", "core/net/sync" } })) do
        local c = world:get_entity(p:get("core/net/owner"))
        if c and (c:get("core/net/connection") or {}).client_id == client_id then return p end
    end
end

local function passes(world, client_id)
    local p = player(world, client_id)
    return p ~= nil and p:has("pass_through")
end

local function move(commands, p, x, z)
    commands:entity(p:id()):insert({ ["core/net/sync/Transform"] = {
        translation = { x = x, y = 1, z = z }, rotation = { x = 0, y = 0, z = 0, w = 1 } } })
end

-- Each player's `pass_through` as it is first seen, in the frame after its spawn, as core sends it.
local first = {}
app:add_systems(Update, { World }, function(world)
    for _, id in ipairs({ 101, 102 }) do
        if first[id] == nil and player(world, id) then first[id] = passes(world, id) end
    end
end):in_set("zz/zpt_first")

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(after(0.3), function(world, commands)
    for _, id in ipairs({ 101, 102 }) do
        commands:spawn({ ["core/net/connection"] = { client_id = id, observer = false }, ["core/net/sync"] = false })
    end
end)
step(function(world) return player(world, 101) and player(world, 102) and t - mark > 1.5 end, function(world, commands)
    local sync = player(world, 101):get("core/net/sync") or {}
    suite.assert_test("T1_players_spawned_in_a_zone_of_this_kind_pass_through_as_they_are_sent",
        first[101] == true and first[102] == true and passes(world, 101) and passes(world, 102)
            and (sync.pass_through or {}).authority == "server",
        string.format("first %s %s, now %s %s, sync %s", tostring(first[101]), tostring(first[102]),
            tostring(passes(world, 101)), tostring(passes(world, 102)), tostring((sync.pass_through or {}).authority)))
    move(commands, player(world, 102), 10, 10)
end)
step(after(1), function(world, commands)
    suite.assert_test("T2_out_of_every_zone_it_goes", not passes(world, 102) and passes(world, 101), "")
    move(commands, player(world, 102), 0, 20)
end)
step(after(1), function(world, commands)
    local c = zone(world, "c"):get("zone/inside") or {}
    suite.assert_test("T3_a_zone_of_no_kind_gives_none", #c == 1 and not passes(world, 102), string.format("%d in C", #c))
    move(commands, player(world, 102), 20, 0)
end)
step(after(1), function(world, commands)
    suite.assert_test("T4_into_another_zone_of_this_kind_it_has_it", passes(world, 102), "")
    commands:entity(zone(world, "b"):id()):despawn()
end)
step(after(0.5), function(world, commands)
    suite.assert_test("T5_its_zone_despawned_it_goes", not passes(world, 102) and passes(world, 101), "")
    write_file_bytes("assets/" .. SERVER, read_file_bytes("assets/" .. SERVER))
end)
local reload = {}
step(after(1.5), function(world, commands)
    reload.kept = passes(world, 101)
    move(commands, player(world, 102), 0, 0)
end)
step(after(1), function(world, commands)
    suite.assert_test("T6_after_a_hot_reload_it_is_kept_and_given",
        reload.kept and passes(world, 102), string.format("kept %s, given %s", tostring(reload.kept), tostring(passes(world, 102))))
    move(commands, player(world, 102), 1.5, 0)
end)
step(after(1), function(world, commands)
    reload.both = #(zone(world, "a"):get("zone/inside") or {}) == 2 and #(zone(world, "d"):get("zone/inside") or {}) == 1
    move(commands, player(world, 102), 4.2, 0)
end)
step(after(1), function(world, commands)
    local a, d = zone(world, "a"):get("zone/inside") or {}, zone(world, "d"):get("zone/inside") or {}
    suite.assert_test("T10_out_of_one_zone_of_this_kind_still_in_another_it_keeps_it",
        reload.both and #a == 1 and #d == 1 and passes(world, 102),
        string.format("both %s, A %d, D %d", tostring(reload.both), #a, #d))
    move(commands, player(world, 102), 0, 20)
end)
step(after(1), function(world, commands)
    reload.before = passes(world, 102)
    commands:entity(zone(world, "c"):id()):insert({ ["zone/pass_through"] = {} })
end)
step(after(0.5), function(world, commands)
    suite.assert_test("T7_a_zone_made_this_kind_gives_it_to_who_stands_there",
        reload.before == false and passes(world, 102), string.format("before %s", tostring(reload.before)))
    commands:entity(player(world, 101):id()):remove("player")
end)
step(after(0.5), function(world, commands)
    suite.assert_test("T8_player_taken_off_it_goes", player(world, 101) ~= nil and not passes(world, 101), "")
    commands:entity(zone(world, "a"):id()):despawn()
    commands:entity(zone(world, "c"):id()):despawn()
    commands:entity(zone(world, "d"):id()):despawn()
end)
step(after(1), function(world)
    suite.assert_test("T9_every_zone_of_this_kind_despawned_the_last_one_in_one_loses_it", not passes(world, 102), "")
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("ZonePassThroughSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("T0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("ZonePassThroughSuite")
    end
end):in_set("zz/zpt_drive")
