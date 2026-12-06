-- --host
-- `lod/view` on plain entities, headless (no renderer: every entity counts as seen).
--
--   LD1 with no camera an entity reads distance 0, seen
--   LD2 the nearest of two active cameras gives the distance, rounded to the metre; an inactive
--       camera nearer still does not count
--   LD3 `step` rounds to its own size
--   LD4 a move that rounds to the same distance writes nothing
--   LD5 a move past it writes the new distance
--   LD6 `lod` taken off takes `lod/view` with it
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")

local suite = helpers.create_suite("LodSuite")

local plain, stepped
app:add_systems(Startup, { Commands }, function(commands)
    plain = commands:spawn({ lod = {}, ["core/net/sync"] = false, Transform = {} }):id()
    stepped = commands:spawn({ lod = { step = 5 }, ["core/net/sync"] = false, Transform = { translation = { x = 0, y = 0, z = 1 } } }):id()
end)

local writes = 0
app:add_systems(PostUpdate, { Query[{ changed = { "lod/view" } }] }, function(changed)
    writes = writes + #changed:iter()
end):in_set("zz/lod_count")

local function view(world, id)
    local e = world:query({ iter_many = { id }, with = { "lod" }, optional = { "lod/view" } })[1]
    return e and e:get("lod/view")
end

local function said(v) return v and string.format("%s/%s", tostring(v.distance), tostring(v.seen)) or "none" end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

step(after(0.5), function(world, commands)
    local v = view(world, plain)
    suite.assert_test("LD1_no_camera_reads_near_and_seen", v ~= nil and v.distance == 0 and v.seen == true, said(v))
    commands:spawn({ Camera3d = {}, Camera = { is_active = true }, Transform = { translation = { x = 7.3, y = 0, z = 0 } } })
    commands:spawn({ Camera3d = {}, Camera = { is_active = true, order = 1 }, Transform = { translation = { x = 0, y = 0, z = -9 } } })
    commands:spawn({ Camera3d = {}, Camera = { is_active = false, order = 2 }, Transform = { translation = { x = 0, y = 1, z = 0 } } })
end)
step(after(0.5), function(world, commands)
    local v, s = view(world, plain), view(world, stepped)
    suite.assert_test("LD2_the_nearest_active_camera_rounded", v ~= nil and v.distance == 7 and v.seen == true, said(v))
    -- 7.37 m from the first camera
    suite.assert_test("LD3_step_rounds_to_its_size", s ~= nil and s.distance == 5, said(s))
    writes = 0
    commands:entity(plain):insert({ Transform = { translation = { x = 0.2, y = 0, z = 0 } } })
end)
step(after(0.5), function(world, commands)
    suite.assert_test("LD4_a_move_rounding_the_same_writes_nothing", writes == 0 and view(world, plain).distance == 7,
        writes .. " writes, " .. said(view(world, plain)))
    commands:entity(plain):insert({ Transform = { translation = { x = 0, y = 0, z = 4 } } })
end)
step(after(0.5), function(world, commands)
    local v = view(world, plain)
    suite.assert_test("LD5_a_move_past_it_writes_the_new_distance", v.distance == 8 and writes == 1, writes .. " writes, " .. said(v))
    commands:entity(plain):remove("lod")
end)
step(after(0.5), function(world)
    local e = world:query({ iter_many = { plain }, with = { "Transform" }, optional = { "lod/view" } })[1]
    suite.assert_test("LD6_lod_taken_off_takes_its_view", e ~= nil and not e:has("lod/view"), "")
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("LodSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    end
end):in_set("zz/lod_drive")
