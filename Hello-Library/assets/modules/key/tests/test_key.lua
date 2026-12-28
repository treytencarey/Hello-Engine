-- --host
-- `key`, `key/lock`, `zone/key` and `key/lock/clip` on a world's server, with players as the spawner
-- makes them for connected clients, moved as their clients move them. Presses are `interact/pressed`
-- as a game's interact mod triggers them; each player has a `hud/message` as a game's HUD gives it; a
-- key item a player carries is its child, holding its entry under `zz/item`, and the suite uses one
-- up on `key/used`, as its item mod would (one marked `zz/keep` it keeps). Plates A and B
-- (`zone/key` "plate") stand apart; the duo plate grants "duo", the token plate "token". A map holds a
-- door frame with an AnimationPlayer and a leaf below it, two levers with their own clips, a bare
-- node with a player, and a late door whose player comes after; a second map, spawned first, holds a
-- frame of the same name.
--
--   K1 a lock needing a name by anyone counts a holder spawned after it: closed, then open; the
--      holder despawned: closed; a holder naming a key in two entries counts once
--   K2 a lock needing two "plate" holders, live, opens while two players stand one on each plate,
--      and closes when one steps off; the same lock latched stays open
--   K2b each player on a plate holds the plate's entry, `zone/key/<zone>`; the plates hold no key
--   K3 while it is closed, the plate lock writes its words in its target's `locked` (`Needs plate`),
--      and takes them out once open; the key lock, which has a user-need, writes none
--   K4 a player with no red key presses the key lock: it stays closed, and the player's HUD names the
--      need by its label; a press on a lock with no user-need does nothing
--   K5 a player carrying the red key presses it: given, kept, open; the key not used up; a player
--      holding a key itself gives it too
--   K5b a lock needing two user keys keeps the first, given by one player, while the second is given
--      by another, each once
--   K6 a lock needing two "duo" holders and a consumed red key: pressed by one carrying two with
--      nobody on the plate, nothing given or used, both keys kept, its HUD "Needs duo"; still closed
--      with two on the plate; pressed then, it opens and one key is used (its item gone, `source` its
--      entry, no more HUD words); closed as one steps off, open again as it steps back, the key still
--      given; another such lock with the plate held first, the key given after
--   K7 the duo plate grants its key to each player on it; the node holds none
--   K16 a player holding a role and a plate's grant keeps the role when it steps off the plate
--   K17 a consumed plate grant: given, the player's entry gone while it stands there, spent; stepped
--      off and back on, granted again; `key/used.source` names the plate
--   K18 an item's entry consumed: `key/used.source` names the first of its entries naming the key,
--      and the lock leaves both as they were
--   K20 `key/lock/clip` alone on a node: `key/lock` comes with its defaults (open); its door's player
--      arriving late is readied then, forward; a lever with its own clip whose player arrives late is
--      driven forward then, never marked
--   K21 a door's clip, found at the frame above the leaf it names, given backward while its lock is
--      closed, marked; forward at its speed while open, backward as the lock closes; a latched lock's
--      own clip stays forward; a lever whose own clips do not list the clip left alone; a lever named
--      with no clip driven on its own clip, never marked; a bare root with no clip named given
--      nothing; the other map's frame of the same name untouched
--   K21b the door lock's clip changed: the frame plays the new one, at the speed the lock says
--   K8 a hot reload of key's, key/lock's, zone/key's and key/lock/clip's server halves: every lock as
--      it was, nothing given or used again, every clip at its speed
--   K9 a replicated lock syncs its three components from the server, and so does a carried key; a
--      node with no sync table gets none
--   K9b a lock and a holder given a sync table later sync too
--   K10 `key/lock` taken off a lock that stays: its word goes from the target
--   K11 a key taken off a replicated holder: its sync entry goes
--   K19 `key/lock/clip` taken off: the frame and the lock that was its own root lose what it gave; the
--      lever keeps its own
--   K12 a target given to a closed lock later gets its words
--   K13 a lock's needs changed to none: open, its words gone
--   K14 `key/lock` taken off a replicated lock: its sync entries go, the rest stay
--   K15 `zone/key` taken off the duo plate: the grant goes from the player on it
--   K22 `zone` taken off the token plate: the grant goes from the player on it
--   K19b a lock with a clip despawned: its door loses what it gave
--   K23 a named lock with no sync table has one record (`key/lock/node`) of what clients must show:
--       the plate lock closed with its words, open with none; the key lock given its key and open;
--       one each after the hot reload; gone once `key/lock` is taken off, and once the lock is
--       given a sync table
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local Net = require("modules/core/net/shared/net.lua")
local On = require("bevy::ecs::prelude::On")

local suite = require("modules/core/test_helpers.lua").create_suite("KeySuite")
local RELOADED = {
    "modules/key/lock/server/init.lua", "modules/key/server/init.lua",
    "modules/zone/key/server/init.lua", "modules/key/lock/clip/server/init.lua",
}

local ids = {}
app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
    commands:spawn({ ["player/spawner"] = {}, ["core/net/sync"] = false })
    commands:spawn({
        Name = "zz_point", Transform = { translation = { x = 0, y = 0, z = 0 } },
        ["player/spawner/point"] = {}, ["core/net/sync"] = false,
    })
    local function plate(x, z, name)
        return commands:spawn({ Transform = { translation = { x = x, y = 1, z = z } },
            zone = { size = { x = 2, y = 3, z = 2 } }, ["zone/key"] = { name = name }, ["core/net/sync"] = false }):id()
    end
    ids.plate_a = plate(10, 0, "plate")
    ids.plate_b = plate(10, 10, "plate")
    ids.duo = plate(30, 0, "duo")
    ids.token = plate(30, -10, "token")
    local function lock(cfg, extra)
        local c = { Transform = {}, ["key/lock"] = cfg, ["core/net/sync"] = false }
        for k, v in pairs(extra or {}) do c[k] = v end
        return commands:spawn(c):id()
    end
    ids.late = lock({ needs = { { name = "beacon" } } }, { ["core/net/sync"] = { Transform = { authority = "server" } } })
    ids.two = lock({ needs = { { name = "plate", n = 2 } } }, { Name = "zz_two", ["interact/target"] = { prompt = "Open", locked = {} } })
    ids.latch = lock({ needs = { { name = "plate", n = 2 } }, hold = "latch" }, { Name = "zz_latch" })
    ids.red = lock({ needs = { { name = "red", by = "user", label = "the red key" } } },
        { Name = "zz_red", ["interact/target"] = { prompt = "Open", locked = {} } })
    ids.both = lock({ needs = { { name = "duo", n = 2 }, { name = "red", by = "user", consume = true } } })
    ids.after = lock({ needs = { { name = "duo", n = 2 }, { name = "red", by = "user", consume = true } } })
    ids.pair = lock({ needs = { { name = "pair", n = 2 } } })
    ids.role = lock({ needs = { { name = "role", by = "user" } } })
    ids.two_keys = lock({ needs = { { name = "role", by = "user" }, { name = "green", by = "user" } } })
    ids.token_lock = lock({ needs = { { name = "token", by = "user", consume = true } } })
    ids.gold = lock({ needs = { { name = "gold", by = "user", consume = true } } })
    ids.pair_holder = commands:spawn({ key = { a = { "pair" }, b = { "pair", "pair" } }, ["core/net/sync"] = false }):id()

    -- The other map first, so a search that ignored roots would find its frame.
    local other = commands:spawn({ Name = "zz_map2", Transform = {}, ["core/net/sync"] = false }):id()
    ids.other_door = commands:spawn({ Name = "zz_door", ChildOf = other, Transform = {}, AnimationPlayer = {},
        ["core/net/sync"] = false }):id()
    commands:spawn({ Name = "zz_door_leaf", ChildOf = ids.other_door, Transform = {}, ["core/net/sync"] = false })
    -- The map: a door frame and its leaf, levers with their own clips, a bare node, a late door, and
    -- the locks moving them.
    local map = commands:spawn({ Name = "zz_map", Transform = {}, ["core/net/sync"] = false }):id()
    ids.door = commands:spawn({ Name = "zz_door", ChildOf = map, Transform = {}, AnimationPlayer = {},
        ["core/net/sync"] = false }):id()
    commands:spawn({ Name = "zz_door_leaf", ChildOf = ids.door, Transform = {}, ["core/net/sync"] = false })
    ids.door_lock = lock({ needs = { { name = "plate", n = 2 } } }, { ChildOf = map,
        ["key/lock/clip"] = { clip = "zz_open", target = "zz_door_leaf", speed = 0.5 } })
    ids.lever2 = commands:spawn({ Name = "zz_lever2", ChildOf = map, Transform = {}, AnimationPlayer = {},
        ["animation/clip"] = { clips = { zz_pull = 1 }, speed = 0 }, ["core/net/sync"] = false }):id()
    ids.lever2_lock = lock({ needs = { { name = "plate", n = 2 } } }, { ChildOf = map,
        ["key/lock/clip"] = { target = "zz_lever2" } })
    ids.bare = commands:spawn({ Name = "zz_bare", ChildOf = map, Transform = {}, AnimationPlayer = {},
        ["core/net/sync"] = false }):id()
    ids.bare_lock = lock({ needs = {} }, { ChildOf = map, ["key/lock/clip"] = { target = "zz_bare" } })
    ids.hatch = lock({ needs = { { name = "plate", n = 2 } }, hold = "latch" }, { Name = "zz_hatch", ChildOf = map,
        AnimationPlayer = {}, ["key/lock/clip"] = { clip = "zz_hatch_open" } })
    ids.lever = commands:spawn({ Name = "zz_lever", ChildOf = map, Transform = {}, AnimationPlayer = {},
        ["animation/clip"] = { clips = { zz_pull = 1 }, speed = 0 }, ["core/net/sync"] = false }):id()
    ids.lever_lock = lock({ needs = { { name = "plate", n = 2 } } }, { ChildOf = map,
        ["key/lock/clip"] = { clip = "zz_other", target = "zz_lever" } })
    ids.late_door = commands:spawn({ Name = "zz_late_door", ChildOf = map, Transform = {}, ["core/net/sync"] = false }):id()
    ids.late_lock = commands:spawn({ ChildOf = map, Transform = {}, ["core/net/sync"] = false,
        ["key/lock/clip"] = { clip = "zz_late", target = "zz_late_door" } }):id()
    ids.late_lever = commands:spawn({ Name = "zz_late_lever", ChildOf = map, Transform = {}, ["core/net/sync"] = false,
        ["animation/clip"] = { clips = { zz_pull = 1 }, speed = 0 } }):id()
    commands:spawn({ ChildOf = map, Transform = {}, ["core/net/sync"] = false, ["key/lock/clip"] = { target = "zz_late_lever" } })
end)

-- A key item's mod, as a game writes one: used, it goes, unless it is kept.
local used = {}
app:add_observer(On["key/used"], { Query[{ with = { "zz/keep" } }], Commands }, function(event, kept, commands)
    used[#used + 1] = { entity = event.entity, lock = event.lock, name = event.name, source = event.source }
    if event.source == "zz/item" and not kept:contains(event.entity) then
        commands:entity(event.entity):despawn()
    end
end)

local function player(world, client_id)
    for _, p in ipairs(world:query({ with = { "core/net/owner" }, optional = { "player", "hud/message", "core/net/sync", "key" } })) do
        local c = world:get_entity(p:get("core/net/owner"))
        if c and (c:get("core/net/connection") or {}).client_id == client_id then return p end
    end
end

local function get(world, id, name)
    local e = world:get_entity(id)
    return e and e:has(name) and e:get(name) or nil
end

local function open(world, name) return get(world, ids[name], "key/lock/open") ~= nil end
local function src(name) return "zone/key/" .. tostring(ids[name]) end

-- A player's entry from a source, or nil.
local function entry(world, client_id, source)
    local p = player(world, client_id)
    local k = p and p:has("key") and p:get("key") or {}
    return k[source]
end

-- A named lock's records: the first, and how many there are.
local function records(world, name)
    local first, n = nil, 0
    for _, r in ipairs(world:query({ with = { "key/lock/node" } })) do
        local v = r:get("key/lock/node")
        if v.name == name then first, n = first or v, n + 1 end
    end
    return first, n
end

local function node_says(v)
    if v == nil then return "none" end
    return string.format("open %s given %s words %s", tostring(v.open), table.concat(v.given or {}, ","), tostring(v.words))
end

local function speed(world, id) return (get(world, id, "animation/clip") or {}).speed end
local function gave(world, id) return (get(world, id, "key/lock/clip/gave") or {}).lock end

local function move(commands, p, x, z)
    commands:entity(p:id()):insert({ ["core/net/sync/Transform"] = {
        translation = { x = x, y = 1, z = z }, rotation = { x = 0, y = 0, z = 0, w = 1 } } })
end

local function press(commands, world, lock, client_id)
    commands:trigger("interact/pressed", { entity = ids[lock], by = player(world, client_id):id() })
end

local function carry(commands, world, client_id, name, extra)
    local c = { ["zz/item"] = {}, key = { ["zz/item"] = { name } }, ChildOf = player(world, client_id):id(),
        Transform = {}, ["core/net/sync"] = {} }
    for k, v in pairs(extra or {}) do c[k] = v end
    return commands:spawn(c):id()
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
        seen.late_door_before = get(world, ids.late_door, "animation/clip")
        ids.beacon = commands:spawn({ key = { ["zz/beacon"] = { "beacon" } }, ["core/net/sync"] = false }):id()
    end)
step(after(0.3), function(world, commands)
    seen.late_open = open(world, "late")
    commands:entity(ids.beacon):despawn()
end)
step(after(0.3), function(world, commands)
    seen.late_door_still = get(world, ids.late_door, "animation/clip")
    commands:entity(ids.late_door):insert({ AnimationPlayer = {} })
    commands:entity(ids.late_lever):insert({ AnimationPlayer = {} })
end)
step(after(0.3), function(world, commands)
    local base = get(world, ids.late_lock, "key/lock") or {}
    suite.assert_test("K20_a_clip_alone_brings_its_lock_with_defaults_and_readies_a_late_player_forward",
        seen.late_door_before == nil and seen.late_door_still == nil and type(base.needs) == "table" and #base.needs == 0 and base.hold == "live"
            and open(world, "late_lock") and speed(world, ids.late_door) == 1 and gave(world, ids.late_door) == ids.late_lock
            and speed(world, ids.late_lever) == 1 and gave(world, ids.late_lever) == nil,
        string.format("before %s, needs %s hold %s, open %s, speed %s, the lever's %s", tostring(seen.late_door_before), tostring(base.needs),
            tostring(base.hold), tostring(open(world, "late_lock")), tostring(speed(world, ids.late_door)), tostring(speed(world, ids.late_lever))))
end)
step(after(0.3), function(world, commands)
    suite.assert_test("K1_an_anyone_need_counts_a_holder_spawned_after_the_lock_and_not_once_it_goes",
        seen.late_closed and seen.late_open and not open(world, "late") and not open(world, "pair"),
        string.format("before %s, with it %s, after %s, pair %s", tostring(seen.late_closed), tostring(seen.late_open),
            tostring(open(world, "late")), tostring(open(world, "pair"))))
    seen.locked_closed = (get(world, ids.two, "interact/target").locked or {})["key/lock"]
    seen.node_closed = records(world, "zz_two")
    seen.door_closed = speed(world, ids.door) == -0.5 and gave(world, ids.door) == ids.door_lock
        and ((get(world, ids.door, "animation/clip") or {}).clips or {}).zz_open == 1
    seen.hatch_closed = speed(world, ids.hatch) == -1 and gave(world, ids.hatch) == ids.hatch
    seen.lever2_closed = speed(world, ids.lever2)
    move(commands, player(world, 101), 10, 0)
    move(commands, player(world, 102), 10, 10)
end)
step(after(1), function(world, commands)
    seen.two_open, seen.latch_open = open(world, "two"), open(world, "latch")
    seen.locked_open = (get(world, ids.two, "interact/target").locked or {})["key/lock"]
    seen.node_open = records(world, "zz_two")
    seen.door_open = speed(world, ids.door)
    seen.hatch_open = speed(world, ids.hatch)
    seen.lever2_open = speed(world, ids.lever2)
    local a, b = entry(world, 101, src("plate_a")) or {}, entry(world, 102, src("plate_b")) or {}
    suite.assert_test("K2b_each_player_on_a_plate_holds_its_entry_the_plates_hold_no_key",
        #a == 1 and a[1] == "plate" and #b == 1 and b[1] == "plate" and entry(world, 101, src("plate_b")) == nil
            and get(world, ids.plate_a, "key") == nil and get(world, ids.plate_b, "key") == nil,
        string.format("a %s, b %s, plate a's key %s", tostring(a[1]), tostring(b[1]), tostring(get(world, ids.plate_a, "key"))))
    move(commands, player(world, 102), 0, 5)
end)
step(after(1), function(world, commands)
    suite.assert_test("K2_two_plates_held_open_the_live_lock_and_one_let_go_closes_it_the_latch_stays_open",
        seen.two_open and seen.latch_open and not open(world, "two") and open(world, "latch")
            and entry(world, 102, src("plate_b")) == nil,
        string.format("held: live %s latch %s; one let go: live %s latch %s", tostring(seen.two_open),
            tostring(seen.latch_open), tostring(open(world, "two")), tostring(open(world, "latch"))))
    local red_locked = (get(world, ids.red, "interact/target").locked or {})["key/lock"]
    suite.assert_test("K3_a_lock_with_no_user_need_writes_its_words_while_closed_one_with_a_user_need_none",
        seen.locked_closed == "Needs plate" and seen.locked_open == nil
            and (get(world, ids.two, "interact/target").locked or {})["key/lock"] == "Needs plate" and red_locked == nil,
        string.format("closed %s, open %s, the key lock %s", tostring(seen.locked_closed), tostring(seen.locked_open),
            tostring(red_locked)))
    local lever = get(world, ids.lever, "animation/clip") or {}
    suite.assert_test("K21_a_door_plays_forward_while_its_lock_is_open_backward_when_closed_latched_stays_forward",
        seen.door_closed and seen.door_open == 0.5 and speed(world, ids.door) == -0.5
            and seen.hatch_closed and seen.hatch_open == 1 and speed(world, ids.hatch) == 1
            and lever.speed == 0 and (lever.clips or {}).zz_other == nil and get(world, ids.lever, "key/lock/clip/gave") == nil
            and get(world, ids.other_door, "animation/clip") == nil
            and seen.lever2_closed == -1 and seen.lever2_open == 1 and speed(world, ids.lever2) == -1
            and get(world, ids.lever2, "key/lock/clip/gave") == nil
            and get(world, ids.bare, "animation/clip") == nil and get(world, ids.bare, "key/lock/clip/gave") == nil,
        string.format("door closed %s open %s now %s; hatch closed %s open %s now %s; lever %s; other %s; lever2 %s %s %s; bare %s",
            tostring(seen.door_closed), tostring(seen.door_open), tostring(speed(world, ids.door)), tostring(seen.hatch_closed),
            tostring(seen.hatch_open), tostring(speed(world, ids.hatch)), tostring(lever.speed),
            tostring(get(world, ids.other_door, "animation/clip")), tostring(seen.lever2_closed), tostring(seen.lever2_open),
            tostring(speed(world, ids.lever2)), tostring(get(world, ids.bare, "animation/clip"))))
    commands:entity(ids.door_lock):insert({ ["key/lock/clip"] = { clip = "zz_open2", target = "zz_door_leaf", speed = 0.5 } })
    press(commands, world, "red", 101)
    press(commands, world, "two", 102)
end)
step(after(0.3), function(world, commands)
    local hud = player(world, 101):get("hud/message")
    suite.assert_test("K4_a_press_without_the_key_leaves_it_closed_and_the_hud_names_the_need",
        not open(world, "red") and hud.text == "Needs the red key" and hud.n == 1
            and player(world, 102):get("hud/message").n == 0 and not open(world, "two"),
        string.format("open %s, hud %q (%d)", tostring(open(world, "red")), tostring(hud.text), hud.n or -1))
    local door = get(world, ids.door, "animation/clip") or {}
    suite.assert_test("K21b_a_changed_clip_plays_on_the_frame_at_the_locks_speed",
        (door.clips or {}).zz_open2 == 1 and (door.clips or {}).zz_open == nil and door.speed == -0.5
            and gave(world, ids.door) == ids.door_lock,
        string.format("new %s, old %s, speed %s", tostring((door.clips or {}).zz_open2), tostring((door.clips or {}).zz_open),
            tostring(door.speed)))
    ids.red_item = carry(commands, world, 103, "red")
    commands:entity(player(world, 102):id()):entry("key"):or_default():and_modify(function(k) k["zz/role"] = { "role" } end)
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
    seen.node_red = records(world, "zz_red")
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
    press(commands, world, "both", 103)
end)
step(after(0.3), function(world, commands)
    -- Nobody on the plate: the key that is used up is not spent on a press that cannot open the lock.
    local hud = player(world, 103):get("hud/message")
    seen.held = #used == 0 and world:get_entity(ids.red_item) ~= nil and world:get_entity(ids.spare) ~= nil
        and #(get(world, ids.both, "key/lock/given") or {}) == 0
    seen.hud_words = hud.n == 1 and hud.text == "Needs duo"
    seen.both_closed = not open(world, "both")
    move(commands, player(world, 101), 30, 0)
end)
step(after(1), function(world, commands)
    seen.duo_one = (entry(world, 101, src("duo")) or {})[1]
    seen.both_one = open(world, "both")
    move(commands, player(world, 102), 30, 0.5)
end)
step(after(1), function(world, commands)
    seen.duo_two = (entry(world, 102, src("duo")) or {})[1]
    seen.duo_node = get(world, ids.duo, "key")
    seen.both_shut_keyless = not open(world, "both")
    seen.after_closed = not open(world, "after")
    seen.role_and_duo = (entry(world, 102, "zz/role") or {})[1] == "role" and seen.duo_two == "duo"
    press(commands, world, "both", 103)
end)
step(after(0.3), function(world, commands)
    -- Both on the plate: the press opens the lock, so it spends the key.
    local u = used[1] or {}
    seen.used = #used == 1 and (u.entity == ids.red_item or u.entity == ids.spare) and u.lock == ids.both
        and u.name == "red" and u.source == "zz/item"
    seen.item_gone = u.entity ~= nil and world:get_entity(u.entity) == nil
    seen.hud_once = player(world, 103):get("hud/message").n == 1
    seen.both_open = open(world, "both")
    move(commands, player(world, 102), 0, 5)
end)
step(after(1), function(world, commands)
    seen.both_off = open(world, "both")
    suite.assert_test("K16_a_role_stays_when_the_plate_grant_beside_it_goes",
        seen.role_and_duo and (entry(world, 102, "zz/role") or {})[1] == "role" and entry(world, 102, src("duo")) == nil,
        string.format("both before %s, role now %s, duo now %s", tostring(seen.role_and_duo),
            tostring((entry(world, 102, "zz/role") or {})[1]), tostring(entry(world, 102, src("duo")))))
    move(commands, player(world, 102), 30, 0.5)
end)
step(after(1), function(world, commands)
    seen.both_again = open(world, "both")
    press(commands, world, "after", 103)
end)
step(after(0.3), function(world, commands)
    suite.assert_test("K7_the_plate_grants_its_key_to_each_player_on_it_the_node_none",
        seen.duo_one == "duo" and seen.duo_two == "duo" and seen.duo_node == nil,
        string.format("one %s, two %s, node %s", tostring(seen.duo_one), tostring(seen.duo_two), tostring(seen.duo_node)))
    local given = get(world, ids.both, "key/lock/given") or {}
    suite.assert_test("K6_a_consumed_key_is_spent_only_by_the_press_that_opens",
        seen.held and seen.hud_words and seen.both_closed and not seen.both_one and seen.both_shut_keyless
            and seen.used and seen.item_gone and seen.hud_once and seen.both_open
            and not seen.both_off and seen.both_again and given[1] == "red" and seen.after_closed and open(world, "after")
            and #used == 2 and world:get_entity(ids.red_item) == nil and world:get_entity(ids.spare) == nil,
        string.format("held %s words %s; closed %s, one on %s, two on keyless %s; pressed: used %s gone %s hud once %s open %s;"
            .. " one off %s, back %s; the other: before %s, after %s, used %d",
            tostring(seen.held), tostring(seen.hud_words), tostring(seen.both_closed), tostring(seen.both_one),
            tostring(seen.both_shut_keyless), tostring(seen.used), tostring(seen.item_gone), tostring(seen.hud_once),
            tostring(seen.both_open), tostring(seen.both_off), tostring(seen.both_again),
            tostring(seen.after_closed), tostring(open(world, "after")), #used))
    move(commands, player(world, 101), 30, -10)
end)
step(after(1), function(world, commands)
    seen.token_held = (entry(world, 101, src("token")) or {})[1] == "token"
    press(commands, world, "token_lock", 101)
end)
step(after(0.3), function(world, commands)
    local u = used[#used] or {}
    seen.token_used = #used == 3 and u.source == src("token") and u.name == "token" and u.entity == player(world, 101):id()
    seen.token_spent = entry(world, 101, src("token")) == nil and open(world, "token_lock")
        and (get(world, ids.token, "zone/key/spent") or {})[1] == player(world, 101):id()
        and #(get(world, ids.token, "zone/inside") or {}) == 1
    move(commands, player(world, 101), 30, -4)
end)
step(after(1), function(world, commands)
    seen.token_left = #(get(world, ids.token, "zone/key/spent") or {}) == 0 and entry(world, 101, src("token")) == nil
    move(commands, player(world, 101), 30, -10)
end)
step(after(1), function(world, commands)
    suite.assert_test("K17_a_consumed_plate_grant_is_spent_while_there_and_granted_again_after_leaving",
        seen.token_held and seen.token_used and seen.token_spent and seen.token_left
            and (entry(world, 101, src("token")) or {})[1] == "token",
        string.format("held %s, used %s, spent %s, left %s, again %s", tostring(seen.token_held), tostring(seen.token_used),
            tostring(seen.token_spent), tostring(seen.token_left), tostring((entry(world, 101, src("token")) or {})[1])))
    ids.gold_item = carry(commands, world, 103, "gold",
        { ["zz/keep"] = {}, key = { ["zz/item"] = { "gold" }, ["zz/later"] = { "gold" } } })
end)
step(after(0.3), function(world, commands)
    press(commands, world, "gold", 103)
end)
step(after(0.3), function(world, commands)
    local u = used[#used] or {}
    local k = get(world, ids.gold_item, "key") or {}
    suite.assert_test("K18_an_items_entry_consumed_names_it_and_the_lock_leaves_it",
        #used == 4 and u.source == "zz/item" and u.entity == ids.gold_item and open(world, "gold")
            and (k["zz/item"] or {})[1] == "gold" and (k["zz/later"] or {})[1] == "gold",
        string.format("used %d, source %s, entry %s", #used, tostring(u.source), tostring((k["zz/item"] or {})[1])))
    seen.before = {}
    for _, name in ipairs({ "late", "two", "latch", "red", "both", "after", "token_lock", "door_lock", "hatch" }) do
        seen.before[name] = open(world, name)
    end
    seen.speeds = { speed(world, ids.door), speed(world, ids.hatch), speed(world, ids.late_door), speed(world, ids.lever) }
    seen.used_before = #used
    ids.blue = carry(commands, world, 101, "blue")
    for _, f in ipairs(RELOADED) do write_file_bytes("assets/" .. f, read_file_bytes("assets/" .. f)) end
end)
step(after(1.5), function(world, commands)
    local same = true
    for name, was in pairs(seen.before) do same = same and open(world, name) == was end
    local speeds = { speed(world, ids.door), speed(world, ids.hatch), speed(world, ids.late_door), speed(world, ids.lever) }
    for i = 1, 4 do same = same and speeds[i] == seen.speeds[i] end
    suite.assert_test("K8_after_a_hot_reload_every_lock_and_clip_is_as_it_was",
        same and #used == seen.used_before and (get(world, ids.both, "key/lock/given") or {})[1] == "red"
            and gave(world, ids.door) == ids.door_lock and (entry(world, 101, src("token")) or {})[1] == "token",
        string.format("speeds %s,%s,%s,%s", tostring(speeds[1]), tostring(speeds[2]), tostring(speeds[3]), tostring(speeds[4])))

    local sync = get(world, ids.late, "core/net/sync") or {}
    local isync = get(world, ids.blue, "core/net/sync") or {}
    suite.assert_test("K9_a_replicated_lock_and_a_holder_sync_from_the_server_a_node_none",
        (sync["key/lock"] or {}).authority == "server" and (sync["key/lock/given"] or {}).authority == "server"
            and (sync["key/lock/open"] or {}).authority == "server" and type(get(world, ids.two, "core/net/sync")) ~= "table"
            and type(get(world, ids.pair_holder, "core/net/sync")) ~= "table" and (isync.key or {}).authority == "server",
        string.format("lock %s, item %s", tostring((sync["key/lock"] or {}).authority), tostring((isync.key or {}).authority)))
    local _, n_two = records(world, "zz_two")
    local red, n_red = records(world, "zz_red")
    seen.nodes_reloaded = n_two == 1 and n_red == 1 and red.open and (red.given or {})[1] == "red"
    seen.nodes_reloaded_says = string.format("two %d, red %d %s", n_two, n_red, node_says(red))
    seen.node_latch = records(world, "zz_latch")
    commands:entity(ids.two):remove("key/lock")
    commands:entity(ids.blue):remove("key")
    commands:entity(ids.latch):insert({ ["core/net/sync"] = {} })
    commands:entity(ids.pair_holder):insert({ ["core/net/sync"] = {} })
    commands:entity(ids.door_lock):remove("key/lock/clip")
    commands:entity(ids.hatch):remove("key/lock/clip")
    commands:entity(ids.lever_lock):remove("key/lock/clip")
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
    local lever = get(world, ids.lever, "animation/clip") or {}
    suite.assert_test("K19_key_lock_clip_taken_off_takes_what_it_gave_the_lever_keeps_its_own",
        get(world, ids.door, "animation/clip") == nil and get(world, ids.door, "key/lock/clip/gave") == nil
            and get(world, ids.hatch, "animation/clip") == nil and get(world, ids.hatch, "key/lock/clip/gave") == nil
            and (lever.clips or {}).zz_pull == 1 and speed(world, ids.late_door) == 1,
        string.format("door %s, hatch %s, lever %s", tostring(get(world, ids.door, "animation/clip")),
            tostring(get(world, ids.hatch, "animation/clip")), tostring((lever.clips or {}).zz_pull)))
    local c, o, r = seen.node_closed, seen.node_open, seen.node_red
    local _, n_two = records(world, "zz_two")
    local _, n_latch = records(world, "zz_latch")
    suite.assert_test("K23_a_named_map_lock_keeps_one_record_of_what_clients_show",
        c ~= nil and not c.open and c.words == "Needs plate" and #(c.given or {}) == 0
            and o ~= nil and o.open and o.words == nil
            and r ~= nil and r.open and (r.given or {})[1] == "red" and r.words == nil
            and seen.nodes_reloaded and seen.node_latch ~= nil and n_two == 0 and n_latch == 0,
        string.format("closed %s; open %s; red %s; reloaded %s; latch before %s; after: two %d, latch %d",
            node_says(c), node_says(o), node_says(r), seen.nodes_reloaded_says, node_says(seen.node_latch), n_two, n_latch))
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
    seen.duo_before = (entry(world, 102, src("duo")) or {})[1]
    commands:entity(ids.duo):remove("zone/key")
end)
step(after(0.5), function(world, commands)
    seen.duo_after = entry(world, 102, src("duo"))
    seen.token_before = (entry(world, 101, src("token")) or {})[1]
    commands:entity(ids.token):remove("zone")
    seen.late_door_had = speed(world, ids.late_door)
    commands:entity(ids.late_lock):despawn()
end)
step(after(0.5), function(world, commands)
    local sync = get(world, ids.late, "core/net/sync") or {}
    suite.assert_test("K14_key_lock_taken_off_a_replicated_lock_takes_its_sync_entries",
        sync["key/lock"] == nil and sync["key/lock/given"] == nil and sync["key/lock/open"] == nil
            and (sync.Transform or {}).authority == "server", "")
    suite.assert_test("K15_zone_key_taken_off_its_grant_goes_from_the_player_on_it",
        seen.duo_before == "duo" and seen.duo_after == nil and (entry(world, 102, "zz/role") or {})[1] == "role",
        string.format("before %s, after %s", tostring(seen.duo_before), tostring(entry(world, 102, src("duo")))))
    suite.assert_test("K22_zone_taken_off_a_plate_its_grant_goes",
        seen.token_before == "token" and entry(world, 101, src("token")) == nil, tostring(seen.token_before))
    suite.assert_test("K19b_a_lock_despawned_its_door_loses_what_it_gave",
        seen.late_door_had == 1 and get(world, ids.late_door, "animation/clip") == nil
            and get(world, ids.late_door, "key/lock/clip/gave") == nil, tostring(seen.late_door_had))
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
