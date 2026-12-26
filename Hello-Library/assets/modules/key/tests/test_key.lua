-- --host
-- `key`, `key/lock` and `zone/key` on a world's server, with players as the spawner makes them for
-- connected clients, moved as their clients move them. Presses are `interact/pressed` as a game's
-- interact mod triggers them; each player has a `hud/message` as a game's HUD gives it; a key item a
-- player carries is its child, and the suite uses one up on `key/used`, as its item mod would.
-- Plates A and B (`zone/key` "plate") stand apart; the duo plate holds "duo" only for two.
--
--   K1 a lock needing a name by anyone counts a holder spawned after it: closed, then open; the
--      holder despawned: closed; a holder naming a key twice counts once
--   K2 a lock needing two "plate" holders, live, opens while two players stand one on each plate,
--      and closes when one steps off; the same lock latched stays open
--   K3 while it is closed, the plate lock writes its words in its target's `locked` (`Needs plate`),
--      and takes them out once open; the key lock, which has a user-need, writes none
--   K4 a player with no red key presses the key lock: it stays closed, and the player's HUD names the
--      need by its label; a press on a lock with no user-need does nothing
--   K5 a player carrying the red key presses it: given, kept, open; the key not used up; a player
--      holding a key itself gives it too; a lock needing two user keys keeps the first, given by one
--      player, while the second is given by another, each once
--   K6 a lock needing "duo" (the plate for two) and a consumed red key: the key given first by one
--      carrying two, one used (its item gone), no HUD words for the plate still missing, closed until two stand on the plate, open, closed as one steps off, open again
--      as it steps back, the key still given; another such lock with the plate held first, the key
--      given after: open
--   K7 the duo plate holds its key only once both stand on it
--   K8 a hot reload of key's, key/lock's and zone/key's server halves: every lock as it was, nothing
--      given or used again
--   K9 a replicated lock syncs its three components from the server, and so does a carried key; a
--      node with no sync table gets none; a lock and a holder given a sync table later sync too
--   K10 `key/lock` taken off a lock that stays: its word goes from the target
--   K11 a key taken off a replicated holder: its sync entry goes
--   K12 a target given to a closed lock later gets its words
--   K13 a lock's needs changed to none: open, its words gone
--   K14 `key/lock` taken off a replicated lock: its sync entries go, the rest stay
--   K15 `zone/key` taken off the duo plate both stand on: its key goes, and the lock needing it closes
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local Net = require("modules/core/net/shared/net.lua")
local On = require("bevy::ecs::prelude::On")

local suite = require("modules/core/test_helpers.lua").create_suite("KeySuite")
local LOCK = "modules/key/lock/server/init.lua"
local RELOADED = { LOCK, "modules/key/server/init.lua", "modules/zone/key/server/init.lua" }

local ids = {}
app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
    commands:spawn({ ["player/spawner"] = {}, ["core/net/sync"] = false })
    commands:spawn({
        Name = "zz_point", Transform = { translation = { x = 0, y = 0, z = 0 } },
        ["player/spawner/point"] = {}, ["core/net/sync"] = false,
    })
    local function plate(x, z, key)
        return commands:spawn({ Transform = { translation = { x = x, y = 1, z = z } },
            zone = { size = { x = 2, y = 3, z = 2 } }, ["zone/key"] = key, ["core/net/sync"] = false }):id()
    end
    ids.plate_a = plate(10, 0, { name = "plate" })
    ids.plate_b = plate(10, 10, { name = "plate" })
    ids.duo = plate(30, 0, { name = "duo", min = 2 })
    local function lock(cfg, extra)
        local c = { Transform = {}, ["key/lock"] = cfg, ["core/net/sync"] = false }
        for k, v in pairs(extra or {}) do c[k] = v end
        return commands:spawn(c):id()
    end
    ids.late = lock({ needs = { { name = "beacon" } } }, { ["core/net/sync"] = { Transform = { authority = "server" } } })
    ids.two = lock({ needs = { { name = "plate", n = 2 } } }, { ["interact/target"] = { prompt = "Open", locked = {} } })
    ids.latch = lock({ needs = { { name = "plate", n = 2 } }, hold = "latch" })
    ids.red = lock({ needs = { { name = "red", by = "user", label = "the red key" } } },
        { ["interact/target"] = { prompt = "Open", locked = {} } })
    ids.both = lock({ needs = { { name = "duo" }, { name = "red", by = "user", consume = true } } })
    ids.after = lock({ needs = { { name = "duo" }, { name = "red", by = "user", consume = true } } })
    ids.pair = lock({ needs = { { name = "pair", n = 2 } } })
    ids.role = lock({ needs = { { name = "role", by = "user" } } })
    ids.two_keys = lock({ needs = { { name = "role", by = "user" }, { name = "green", by = "user" } } })
    ids.pair_holder = commands:spawn({ key = { names = { "pair", "pair" } }, ["core/net/sync"] = false }):id()
end)

-- A key item's mod, as a game writes one: used, it goes.
local used = {}
app:add_observer(On["key/used"], { Commands }, function(event, commands)
    used[#used + 1] = { entity = event.entity, lock = event.lock, name = event.name }
    commands:entity(event.entity):despawn()
end)

local function player(world, client_id)
    for _, p in ipairs(world:query({ with = { "core/net/owner" }, optional = { "player", "hud/message", "core/net/sync" } })) do
        local c = world:get_entity(p:get("core/net/owner"))
        if c and (c:get("core/net/connection") or {}).client_id == client_id then return p end
    end
end

local function get(world, id, name)
    local e = world:get_entity(id)
    return e and e:has(name) and e:get(name) or nil
end

local function open(world, name) return get(world, ids[name], "key/lock/open") ~= nil end

local function move(commands, p, x, z)
    commands:entity(p:id()):insert({ ["core/net/sync/Transform"] = {
        translation = { x = x, y = 1, z = z }, rotation = { x = 0, y = 0, z = 0, w = 1 } } })
end

local function press(commands, world, lock, client_id)
    commands:trigger("interact/pressed", { entity = ids[lock], by = player(world, client_id):id() })
end

local function carry(commands, world, client_id, name)
    return commands:spawn({ ["zz/item"] = {}, key = { names = { name } }, ChildOf = player(world, client_id):id(),
        Transform = {}, ["core/net/sync"] = {} }):id()
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end
local seen = {}

step(after(0.3), function(world, commands)
    for _, id in ipairs({ 101, 102, 103 }) do
        commands:spawn({ ["core/net/connection"] = { client_id = id, observer = false }, ["core/net/sync"] = false })
    end
end)
step(function(world) return player(world, 101) and player(world, 102) and player(world, 103) and t - mark > 1 end,
    function(world, commands)
        for _, id in ipairs({ 101, 102, 103 }) do
            commands:entity(player(world, id):id()):insert({ ["hud/message"] = { text = "", n = 0, hold = 3 } })
        end
        seen.late_closed = not open(world, "late")
        ids.beacon = commands:spawn({ key = { names = { "beacon" } }, ["core/net/sync"] = false }):id()
    end)
step(after(0.3), function(world, commands)
    seen.late_open = open(world, "late")
    commands:entity(ids.beacon):despawn()
end)
step(after(0.3), function(world, commands)
    suite.assert_test("K1_an_anyone_need_counts_a_holder_spawned_after_the_lock_and_not_once_it_goes",
        seen.late_closed and seen.late_open and not open(world, "late") and not open(world, "pair"),
        string.format("before %s, with it %s, after %s", tostring(seen.late_closed), tostring(seen.late_open),
            tostring(open(world, "late"))))
    seen.locked_closed = (get(world, ids.two, "interact/target").locked or {})["key/lock"]
    move(commands, player(world, 101), 10, 0)
    move(commands, player(world, 102), 10, 10)
end)
step(after(1), function(world, commands)
    seen.two_open, seen.latch_open = open(world, "two"), open(world, "latch")
    seen.locked_open = (get(world, ids.two, "interact/target").locked or {})["key/lock"]
    move(commands, player(world, 102), 0, 5)
end)
step(after(1), function(world, commands)
    suite.assert_test("K2_two_plates_held_open_the_live_lock_and_one_let_go_closes_it_the_latch_stays_open",
        seen.two_open and seen.latch_open and not open(world, "two") and open(world, "latch"),
        string.format("held: live %s latch %s; one let go: live %s latch %s", tostring(seen.two_open),
            tostring(seen.latch_open), tostring(open(world, "two")), tostring(open(world, "latch"))))
    local red_locked = (get(world, ids.red, "interact/target").locked or {})["key/lock"]
    suite.assert_test("K3_a_lock_with_no_user_need_writes_its_words_while_closed_one_with_a_user_need_none",
        seen.locked_closed == "Needs plate" and seen.locked_open == nil
            and (get(world, ids.two, "interact/target").locked or {})["key/lock"] == "Needs plate" and red_locked == nil,
        string.format("closed %s, open %s, the key lock %s", tostring(seen.locked_closed), tostring(seen.locked_open),
            tostring(red_locked)))
    press(commands, world, "red", 101)
    press(commands, world, "two", 102)
end)
step(after(0.3), function(world, commands)
    local hud = player(world, 101):get("hud/message")
    suite.assert_test("K4_a_press_without_the_key_leaves_it_closed_and_the_hud_names_the_need",
        not open(world, "red") and hud.text == "Needs the red key" and hud.n == 1
            and player(world, 102):get("hud/message").n == 0 and not open(world, "two"),
        string.format("open %s, hud %q (%d)", tostring(open(world, "red")), tostring(hud.text), hud.n or -1))
    ids.red_item = carry(commands, world, 103, "red")
    commands:entity(player(world, 102):id()):insert({ key = { names = { "role" } } })
end)
step(after(0.3), function(world, commands)
    press(commands, world, "red", 103)
    press(commands, world, "role", 102)
    press(commands, world, "two_keys", 102)
end)
step(after(0.3), function(world, commands)
    local given = get(world, ids.red, "key/lock/given") or {}
    suite.assert_test("K5_a_press_carrying_the_key_gives_it_and_opens_the_lock_the_key_kept",
        open(world, "red") and given[1] == "red" and #used == 0 and world:get_entity(ids.red_item) ~= nil
            and player(world, 103):get("hud/message").n == 0 and open(world, "role"),
        string.format("open %s, given %s, used %d, role %s", tostring(open(world, "red")), tostring(given[1]), #used,
            tostring(open(world, "role"))))
    ids.spare = carry(commands, world, 103, "red")
    seen.two_keys_first = not open(world, "two_keys") and #(get(world, ids.two_keys, "key/lock/given") or {}) == 1
    carry(commands, world, 103, "green")
end)
step(after(0.3), function(world, commands)
    press(commands, world, "two_keys", 103)
end)
step(after(0.3), function(world, commands)
    local given = get(world, ids.two_keys, "key/lock/given") or {}
    suite.assert_test("K5b_two_user_keys_given_on_two_presses_each_once",
        seen.two_keys_first and open(world, "two_keys") and #given == 2 and given[1] == "role" and given[2] == "green",
        string.format("first %s, open %s, given %s", tostring(seen.two_keys_first), tostring(open(world, "two_keys")),
            table.concat(given, ",")))
end)
step(after(0.3), function(world, commands)
    press(commands, world, "both", 103)
end)
step(after(0.3), function(world, commands)
    local u = used[1] or {}
    seen.used = #used == 1 and (u.entity == ids.red_item or u.entity == ids.spare) and u.lock == ids.both and u.name == "red"
    seen.item_gone = u.entity ~= nil and world:get_entity(u.entity) == nil
    seen.hud_quiet = player(world, 103):get("hud/message").n == 0
    seen.both_closed = not open(world, "both")
    move(commands, player(world, 101), 30, 0)
end)
step(after(1), function(world, commands)
    seen.duo_one = get(world, ids.duo, "key")
    seen.both_one = open(world, "both")
    move(commands, player(world, 102), 30, 0.5)
end)
step(after(1), function(world, commands)
    seen.duo_two = (get(world, ids.duo, "key") or { names = {} }).names[1]
    seen.both_open = open(world, "both")
    seen.after_closed = not open(world, "after")
    move(commands, player(world, 102), 0, 5)
end)
step(after(1), function(world, commands)
    seen.both_off = open(world, "both")
    move(commands, player(world, 102), 30, 0.5)
end)
step(after(1), function(world, commands)
    seen.both_again = open(world, "both")
    press(commands, world, "after", 103)
end)
step(after(0.3), function(world, commands)
    suite.assert_test("K7_the_plate_for_two_holds_its_key_only_once_both_stand_on_it",
        seen.duo_one == nil and seen.duo_two == "duo", string.format("one %s, two %s", tostring(seen.duo_one), tostring(seen.duo_two)))
    local given = get(world, ids.both, "key/lock/given") or {}
    suite.assert_test("K6_plates_and_a_consumed_key_in_either_order",
        seen.used and seen.item_gone and seen.hud_quiet and seen.both_closed and not seen.both_one and seen.both_open and not seen.both_off
            and seen.both_again and given[1] == "red" and seen.after_closed and open(world, "after") and #used == 2
            and world:get_entity(ids.red_item) == nil and world:get_entity(ids.spare) == nil,
        string.format("used %s gone %s quiet %s; closed %s, one on %s, two on %s, one off %s, back %s; the other: before %s, after %s, used %d",
            tostring(seen.used), tostring(seen.item_gone), tostring(seen.hud_quiet), tostring(seen.both_closed), tostring(seen.both_one),
            tostring(seen.both_open), tostring(seen.both_off), tostring(seen.both_again), tostring(seen.after_closed),
            tostring(open(world, "after")), #used))
    seen.before = {}
    for _, name in ipairs({ "late", "two", "latch", "red", "both", "after" }) do seen.before[name] = open(world, name) end
    seen.used_before = #used
    ids.blue = carry(commands, world, 101, "blue")
    for _, f in ipairs(RELOADED) do write_file_bytes("assets/" .. f, read_file_bytes("assets/" .. f)) end
end)
step(after(1.5), function(world, commands)
    local same = true
    for name, was in pairs(seen.before) do same = same and open(world, name) == was end
    suite.assert_test("K8_after_a_hot_reload_every_lock_is_as_it_was",
        same and #used == seen.used_before and (get(world, ids.both, "key/lock/given") or {})[1] == "red", "")

    local sync = get(world, ids.late, "core/net/sync") or {}
    local isync = get(world, ids.blue, "core/net/sync") or {}
    suite.assert_test("K9_a_replicated_lock_and_a_holder_sync_from_the_server_a_node_none",
        (sync["key/lock"] or {}).authority == "server" and (sync["key/lock/given"] or {}).authority == "server"
            and (sync["key/lock/open"] or {}).authority == "server" and type(get(world, ids.two, "core/net/sync")) ~= "table"
            and type(get(world, ids.plate_a, "core/net/sync")) ~= "table" and (isync.key or {}).authority == "server",
        string.format("lock %s, plate %s, item %s", tostring((sync["key/lock"] or {}).authority),
            tostring(get(world, ids.plate_a, "core/net/sync")), tostring((isync.key or {}).authority)))
    commands:entity(ids.two):remove("key/lock")
    commands:entity(ids.blue):remove("key")
    commands:entity(ids.latch):insert({ ["core/net/sync"] = {} })
    commands:entity(ids.pair_holder):insert({ ["core/net/sync"] = {} })
end)
step(after(0.5), function(world, commands)
    local target = get(world, ids.two, "interact/target") or {}
    suite.assert_test("K10_key_lock_taken_off_takes_its_word_from_the_target",
        target.prompt == "Open" and (target.locked or {})["key/lock"] == nil, tostring((target.locked or {})["key/lock"]))
    suite.assert_test("K11_a_key_taken_off_a_replicated_holder_takes_its_sync_entry",
        (get(world, ids.blue, "core/net/sync") or {}).key == nil, "")
    local lsync, hsync = get(world, ids.latch, "core/net/sync") or {}, get(world, ids.pair_holder, "core/net/sync") or {}
    suite.assert_test("K9b_a_lock_and_a_holder_given_a_sync_table_later_sync",
        (lsync["key/lock"] or {}).authority == "server" and (lsync["key/lock/open"] or {}).authority == "server"
            and (hsync.key or {}).authority == "server", "")
    commands:entity(ids.late):insert({ ["interact/target"] = { prompt = "Open", locked = {} } })
end)
step(after(0.3), function(world, commands)
    local words = ((get(world, ids.late, "interact/target") or {}).locked or {})["key/lock"]
    suite.assert_test("K12_a_target_given_to_a_closed_lock_later_gets_its_words", words == "Needs beacon", tostring(words))
    commands:entity(ids.late):insert({ ["key/lock"] = { needs = {} } })
end)
step(after(0.5), function(world, commands)
    local words = ((get(world, ids.late, "interact/target") or {}).locked or {})["key/lock"]
    suite.assert_test("K13_needs_changed_to_none_it_opens_and_its_words_go", open(world, "late") and words == nil, tostring(words))
    commands:entity(ids.late):remove("key/lock")
    seen.both_before = open(world, "both")
    commands:entity(ids.duo):remove("zone/key")
end)
step(after(0.5), function(world, commands)
    local sync = get(world, ids.late, "core/net/sync") or {}
    suite.assert_test("K14_key_lock_taken_off_a_replicated_lock_takes_its_sync_entries",
        sync["key/lock"] == nil and sync["key/lock/given"] == nil and sync["key/lock/open"] == nil
            and (sync.Transform or {}).authority == "server", "")
    suite.assert_test("K15_zone_key_taken_off_its_key_goes_and_the_lock_closes",
        seen.both_before and get(world, ids.duo, "key") == nil and not open(world, "both"),
        string.format("before %s, key %s", tostring(seen.both_before), tostring(get(world, ids.duo, "key"))))
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("KeySuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("K0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("KeySuite")
    end
end):in_set("zz/key_drive")
