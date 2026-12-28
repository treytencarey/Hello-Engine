-- --host
-- `key/lock` on a client, headless: a map's lock node, each side's own copy, with a target and no
-- words of its own; the server's record of it (`key/lock/node`) spawned here as the net delivers it.
-- `key/lock`'s server half doesn't run here, so what the node shows comes only from the record.
--
--   KL1 the record of a closed lock arrives: the node's target holds its words, no `key/lock/open`
--   KL2 the record says open, with a key given: the words go, `key/lock/open` and the given key are
--       on the node
--   KL3 a late joiner: a node arriving after its record, closed, shows the record's words at once
--   KL4 the record says closed again: the words come back and `key/lock/open` goes
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")

local suite = require("modules/core/test_helpers.lua").create_suite("KeyLockClientSuite")

local function lock(commands, map, name)
    commands:spawn({ Name = name, ChildOf = map, Transform = {}, ["core/net/sync"] = false,
        ["key/lock"] = { needs = { { name = "zz_duo", n = 2 } } },
        ["interact/target"] = { prompt = "Open" } })
end

local map
app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({ ["core/world/net"] = { mode = "client" }, ["core/net/sync"] = false })
    map = commands:spawn({ Name = "zz_map", Transform = {}, ["core/net/sync"] = false }):id()
    lock(commands, map, "zz_lock")
end)

local records = {}
local function record(world, commands, value)
    local id = records[value.name]
    if id == nil then
        records[value.name] = commands:spawn({ ["key/lock/node"] = value, ["core/net/sync"] = false }):id()
    else
        commands:entity(id):insert({ ["key/lock/node"] = value })
    end
end

local function state(world, name)
    for _, e in ipairs(world:query({ with = { "Name", "key/lock" }, optional = { "interact/target", "key/lock/open", "key/lock/given" } })) do
        if e:get("Name").name == name then
            local t = e:has("interact/target") and e:get("interact/target") or {}
            return {
                words = (t.locked or {})["key/lock"],
                prompt = t.prompt,
                open = e:has("key/lock/open"),
                given = e:has("key/lock/given") and table.concat(e:get("key/lock/given"), ",") or "",
            }
        end
    end
    return {}
end

local function says(s)
    return string.format("words %s, prompt %s, open %s, given %s", tostring(s.words), tostring(s.prompt), tostring(s.open), tostring(s.given))
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(after(0.5), function(world, commands)
    record(world, commands, { name = "zz_lock", open = false, given = {}, words = "Needs two" })
end)
step(after(0.5), function(world, commands)
    local s = state(world, "zz_lock")
    suite.assert_test("KL1_a_closed_locks_record_puts_its_words_on_the_clients_node",
        s.words == "Needs two" and s.prompt == "Open" and not s.open, says(s))
    record(world, commands, { name = "zz_lock", open = true, given = { "zz_key" } })
end)
step(after(0.5), function(world, commands)
    local s = state(world, "zz_lock")
    suite.assert_test("KL2_an_open_locks_record_clears_the_words_and_opens_the_node",
        s.words == nil and s.prompt == "Open" and s.open and s.given == "zz_key", says(s))
    record(world, commands, { name = "zz_lock2", open = false, given = {}, words = "Needs a key" })
end)
step(after(0.3), function(world, commands)
    lock(commands, map, "zz_lock2")
end)
step(after(0.5), function(world, commands)
    local s = state(world, "zz_lock2")
    suite.assert_test("KL3_a_node_arriving_after_its_record_shows_its_words", s.words == "Needs a key" and not s.open, says(s))
    record(world, commands, { name = "zz_lock", open = false, given = { "zz_key" }, words = "Needs two" })
end)
step(after(0.5), function(world, commands)
    local s = state(world, "zz_lock")
    suite.assert_test("KL4_closed_again_the_words_come_back_and_open_goes",
        s.words == "Needs two" and not s.open and s.given == "zz_key", says(s))
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("KeyLockClientSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("KL0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("KeyLockClientSuite")
    end
end):in_set("zz/key_lock_client_drive")
