-- --host
-- `key/lock/clip` on a client, headless: a map's lock node, each side's own copy, its door's
-- animation root with no clip of its own; the server's record of the root (`animation/clip/node`)
-- spawned here as the net delivers it. `key/lock` is the server's, so `key/lock/open` never exists
-- here: the server's speed reaches the root only through the record.
--
--   KC1 the client readies the door: its root holds `animation/clip` listing the lock's clip,
--       closed (at -speed), and the mark
--   KC2 the lock opens on the server (its record arrives at the server's speed): the root plays at
--       that speed
--   KC3 a late joiner: a door whose record arrived first, open, plays at the server's speed as it
--       is readied
--   KC4 a hot reload of the shared half: the open door keeps its clip and the server's speed
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")

local suite = require("modules/core/test_helpers.lua").create_suite("KeyClipClientSuite")
local SHARED = "modules/key/lock/clip/shared/init.lua"

local function door(commands, map, name, lock)
    commands:spawn({ Name = name, ChildOf = map, Transform = {}, AnimationPlayer = {}, ["core/net/sync"] = false })
    commands:spawn({ Name = lock, ChildOf = map, Transform = {}, ["core/net/sync"] = false,
        ["key/lock"] = { needs = { { name = "zz_key" } } },
        ["key/lock/clip"] = { clip = "zz_open", target = name, speed = 0.5 } })
end

local map
app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({ ["core/world/net"] = { mode = "client" }, ["core/net/sync"] = false })
    map = commands:spawn({ Name = "zz_map", Transform = {}, ["core/net/sync"] = false }):id()
    door(commands, map, "zz_door", "zz_door_lock")
end)

local function record(commands, name, speed, time)
    commands:spawn({ ["animation/clip/node"] = { name = name, speed = speed, time = time }, ["core/net/sync"] = false })
end

local function root(world, name)
    for _, e in ipairs(world:query({ with = { "Name", "AnimationPlayer" }, optional = { "animation/clip", "key/lock/clip/gave" } })) do
        if e:get("Name").name == name then return e end
    end
end

-- The root's clip and speed, and whether this lock marked it.
local function state(world, name)
    local r = root(world, name)
    local c = r and r:get("animation/clip")
    return {
        listed = c ~= nil and (c.clips or {}).zz_open ~= nil,
        speed = c and c.speed,
        marked = r ~= nil and r:has("key/lock/clip/gave"),
    }
end

local function says(s)
    return string.format("listed %s, speed %s, marked %s", tostring(s.listed), tostring(s.speed), tostring(s.marked))
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(after(0.5), function(world, commands)
    local s = state(world, "zz_door")
    suite.assert_test("KC1_the_client_readies_the_door_closed", s.listed and s.speed == -0.5 and s.marked, says(s))
    record(commands, "zz_door", 0.5, 0.2)
end)
step(after(0.5), function(world, commands)
    local s = state(world, "zz_door")
    suite.assert_test("KC2_the_lock_opened_on_the_server_plays_at_its_speed", s.listed and s.speed == 0.5, says(s))
    record(commands, "zz_door2", 0.5, 0.4)
end)
step(after(0.3), function(world, commands)
    door(commands, map, "zz_door2", "zz_door2_lock")
end)
step(after(0.5), function(world, commands)
    local s = state(world, "zz_door2")
    suite.assert_test("KC3_a_late_joiners_door_plays_at_the_servers_speed", s.listed and s.speed == 0.5 and s.marked, says(s))
    write_file_bytes("assets/" .. SHARED, read_file_bytes("assets/" .. SHARED))
end)
step(after(1), function(world, commands)
    local a, b = state(world, "zz_door"), state(world, "zz_door2")
    suite.assert_test("KC4_after_a_hot_reload_an_open_door_keeps_its_clip_and_the_servers_speed",
        a.listed and a.speed == 0.5 and a.marked and b.listed and b.speed == 0.5, says(a) .. "; " .. says(b))
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("KeyClipClientSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("KC0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("KeyClipClientSuite")
    end
end):in_set("zz/key_clip_drive")
