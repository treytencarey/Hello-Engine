-- --host
-- `zone` on a world's server, with players as the spawner makes them for connected clients, moved as
-- their clients move them (`core/net/sync/Transform`, which the server's Transform follows).
--
--   Z1 two players spawned on a point inside a box zone are in its list in the frame core first
--      sends them, and `zone/entered` is said once for each; never listed in a zone over the point
--      that must see, which a wall keeps from seeing it, nor in a box above the point; every zone has its list, empty or not; a
--      zone is filled with its defaults
--   Z1b a zone spawned while a player stands at the world's origin lists nobody (its place is read
--      once transforms have propagated)
--   Z2 one walks out: out of the list, `zone/left` said once
--   Z3 it walks into a sphere: in its list, `zone/entered` once
--   Z4 into a cone, along its -Z within its range and angle: in; to the cone's side, past its angle:
--      out; past its range: out
--   Z5 a cone that must see, with a wall between its node and the player: out; moved where the line
--      is clear, through a sensor: in; a box that must see, likewise
--   (the box is scaled, its size given in its own axes; the cone is turned)
--   Z6 a hot reload of the server half, one player touching a sphere's edge (its centre outside): the
--      lists stay, none is written, nothing more is said, and walking out after it is said once
--   Z5b the sphere that must see holds a player it sees within its radius (past a box's half size)
--   Z11 a cone made a box, with a player in the cone outside the box: out of the list, said to leave,
--      and it is a sensor now; a box made to see: no sensor
--   Z7 a replicated zone syncs `zone` and `zone/inside` from the server; one with no sync table
--      (a map's node, each side's own copy) gets none
--   Z8 `player` taken off one that stays in a sphere: out of the list, `zone/left` once
--   Z9 a player despawned (its client gone): out of the list
--   Z10 `zone` taken off a box that stays: its list and its sensor go, and its sync entries
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local Net = require("modules/core/net/shared/net.lua")
local On = require("bevy::ecs::prelude::On")
local Quat = require("bevy::math::Quat")

local suite = require("modules/core/test_helpers.lua").create_suite("ZoneSuite")
local SERVER = "modules/zone/server/init.lua"

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
    commands:spawn({ ["player/spawner"] = {}, ["core/net/sync"] = false })
    commands:spawn({
        Name = "zz_point",
        Transform = { translation = { x = 1.5, y = 0, z = 0 } },
        ["player/spawner/point"] = {},
        ["core/net/sync"] = false,
    })
    commands:spawn({
        Transform = { translation = { x = 0, y = -0.5, z = 0 } },
        Collider3d = { cuboid = { hx = 100, hy = 0.5, hz = 100 } },
        RigidBody3d = "Fixed",
        ["core/net/sync"] = false,
    })
    local zones = {
        -- 4 x 3 x 4 in the world, by its scale
        { name = "box", at = { x = 0, y = 1, z = 0 }, scale = 2, zone = { size = { x = 2, y = 1.5, z = 2 } }, sync = false },
        { name = "sphere", at = { x = 20, y = 1, z = 0 }, zone = { shape = "sphere", radius = 3 }, sync = {} },
        -- its -Z turned to the world's -X
        { name = "cone", at = { x = 0, y = 1, z = 40 }, turn = math.pi / 2,
            zone = { shape = "cone", range = 10, angle = math.rad(30) }, sync = false },
        { name = "beam", at = { x = 40, y = 1.5, z = 40 },
            zone = { shape = "cone", range = 10, angle = math.rad(45), sight = true }, sync = false },
        { name = "room", at = { x = 60, y = 1.5, z = 38 }, zone = { size = { x = 10, y = 3, z = 10 }, sight = true }, sync = false },
        -- above the spawn point
        { name = "loft", at = { x = 1.5, y = 6, z = 0 }, zone = {}, sync = false },
        -- over the spawn point, which a wall hides from its node
        { name = "watch", at = { x = 1.5, y = 1, z = 4 }, zone = { shape = "sphere", radius = 4.5, sight = true }, sync = false },
    }
    for _, z in ipairs(zones) do
        local s = z.scale or 1
        commands:spawn({
            ["zz/zone"] = { name = z.name },
            Transform = { translation = z.at, rotation = Quat.from_rotation_y(z.turn or 0), scale = { x = s, y = s, z = s } },
            zone = z.zone,
            ["core/net/sync"] = z.sync,
        })
    end
    -- a wall in the room
    commands:spawn({
        Transform = { translation = { x = 60, y = 1.5, z = 36.5 } },
        Collider3d = { cuboid = { hx = 1.5, hy = 2, hz = 0.1 } },
        RigidBody3d = "Fixed",
        ["core/net/sync"] = false,
    })
    -- a sensor on the beam's clear line, which sight looks through
    commands:spawn({
        Transform = { translation = { x = 42, y = 1.25, z = 37 } },
        Collider3d = { cuboid = { hx = 0.2, hy = 0.2, hz = 0.2 } },
        RigidBody3d = "Fixed",
        collision_trigger = {},
        ["core/net/sync"] = false,
    })
    -- the wall between the watch and the spawn point
    commands:spawn({
        Transform = { translation = { x = 1.5, y = 1.5, z = 2.2 } },
        Collider3d = { cuboid = { hx = 2.5, hy = 2, hz = 0.1 } },
        RigidBody3d = "Fixed",
        ["core/net/sync"] = false,
    })
    -- the wall before the beam
    commands:spawn({
        Transform = { translation = { x = 40, y = 1.5, z = 37 } },
        Collider3d = { cuboid = { hx = 1.5, hy = 2, hz = 0.1 } },
        RigidBody3d = "Fixed",
        ["core/net/sync"] = false,
    })
end)

-- What was said, in order: { kind, zone, player }.
local said = {}
app:add_observer(On["zone/entered"], {}, function(event)
    said[#said + 1] = { kind = "entered", zone = event.entity, player = event.player }
end)
app:add_observer(On["zone/left"], {}, function(event)
    said[#said + 1] = { kind = "left", zone = event.entity, player = event.player }
end)

local function zone(world, name)
    for _, z in ipairs(world:query({ with = { "zz/zone" }, optional = { "zone", "zone/inside", "core/net/sync", "collision_trigger", "Collider3d" } })) do
        if z:get("zz/zone").name == name then return z end
    end
end

local function player(world, client_id)
    for _, p in ipairs(world:query({ with = { "core/net/owner" }, optional = { "player", "Transform" } })) do
        local c = world:get_entity(p:get("core/net/owner"))
        if c and (c:get("core/net/connection") or {}).client_id == client_id then return p end
    end
end

local function connection(world, client_id)
    for _, c in ipairs(world:query({ with = { "core/net/connection" } })) do
        if c:get("core/net/connection").client_id == client_id then return c end
    end
end

local function inside(world, name, client_id)
    local z, p = zone(world, name), player(world, client_id)
    for _, e in ipairs(z and z:get("zone/inside") or {}) do
        if p and e == p:id() then return true end
    end
    return false
end

-- How many times `kind` was said for that zone and player since `from` (an index into `said`).
local function count(world, kind, name, client_id, from)
    local z, p = zone(world, name), player(world, client_id)
    local n = 0
    for i = (from or 0) + 1, #said do
        local s = said[i]
        if s.kind == kind and z and s.zone == z:id() and p and s.player == p:id() then n = n + 1 end
    end
    return n
end

-- Every write of a zone's list.
local writes = 0
app:add_systems(Last, { Query[{ changed = { "zone/inside" }, with = { "zz/zone" } }] }, function(changed)
    writes = writes + #changed:iter()
end):in_set("zz/zone_writes")

local function move(commands, p, x, y, z)
    commands:entity(p:id()):insert({ ["core/net/sync/Transform"] = {
        translation = { x = x, y = y or 1, z = z }, rotation = { x = 0, y = 0, z = 0, w = 1 } } })
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

-- Each player's place in the box's list as it is first seen, in the frame after its spawn, as core
-- sends it.
local first = {}
app:add_systems(Update, { World }, function(world)
    for _, id in ipairs({ 101, 102 }) do
        if first[id] == nil and player(world, id) then first[id] = inside(world, "box", id) end
    end
end):in_set("zz/zone_first")

local mark_said, was_in_sphere = 0, false
step(after(0.3), function(world, commands)
    for _, id in ipairs({ 101, 102 }) do
        commands:spawn({ ["core/net/connection"] = { client_id = id, observer = false }, ["core/net/sync"] = false })
    end
end)
step(function(world) return player(world, 101) and player(world, 102) and t - mark > 1.5 end, function(world, commands)
    local cfg = zone(world, "sphere"):get("zone")
    local lists = true
    for _, name in ipairs({ "box", "sphere", "cone", "beam", "room", "watch", "loft" }) do
        lists = lists and zone(world, name):has("zone/inside")
    end
    local watched = count(world, "entered", "watch", 101) + count(world, "entered", "watch", 102)
    suite.assert_test("Z1_players_spawned_inside_are_in_its_list_as_they_are_sent_and_said_to_enter_once",
        first[101] == true and first[102] == true and inside(world, "box", 101) and inside(world, "box", 102)
            and count(world, "entered", "box", 101) == 1 and count(world, "entered", "box", 102) == 1
            and watched == 0 and not inside(world, "watch", 101) and lists and #zone(world, "loft"):get("zone/inside") == 0
            and cfg.size.x == 4 and cfg.size.y == 3 and cfg.range == 10 and math.abs(cfg.angle - math.rad(30)) < 1e-6
            and cfg.sight == false and zone(world, "box"):get("zone").shape == "box",
        string.format("first %s %s, entered %d %d, the watch said %d, every list %s, shape %s", tostring(first[101]),
            tostring(first[102]), count(world, "entered", "box", 101), count(world, "entered", "box", 102), watched,
            tostring(lists), tostring(cfg.shape)))
    mark_said = #said
    -- a node of a scene placed away from the origin, as a map's is: its own Transform is the origin
    local scene = commands:spawn({ Transform = { translation = { x = 30, y = 1, z = -30 } }, ["core/net/sync"] = false }):id()
    commands:spawn({ ["zz/zone"] = { name = "late" }, Transform = {}, zone = {}, ChildOf = scene, ["core/net/sync"] = false })
end)
step(after(0.5), function(world, commands)
    local late = zone(world, "late")
    suite.assert_test("Z1b_a_zone_spawned_while_a_player_stands_at_the_origin_lists_nobody",
        late and late:has("zone/inside") and #late:get("zone/inside") == 0 and #said == mark_said,
        string.format("%d listed", late and #(late:get("zone/inside") or {}) or -1))
    mark_said = #said
    move(commands, player(world, 102), 10, 1, 0)
end)
step(after(1), function(world, commands)
    suite.assert_test("Z2_walking_out_takes_it_out_and_says_it_left_once",
        not inside(world, "box", 102) and inside(world, "box", 101) and count(world, "left", "box", 102, mark_said) == 1,
        string.format("inside %s, left %d", tostring(inside(world, "box", 102)), count(world, "left", "box", 102, mark_said)))
    mark_said = #said
    move(commands, player(world, 102), 22.8, 1, 0)
end)
step(after(1), function(world, commands)
    suite.assert_test("Z3_walking_into_a_sphere_puts_it_in_and_says_so_once",
        inside(world, "sphere", 102) and count(world, "entered", "sphere", 102, mark_said) == 1,
        string.format("inside %s, entered %d", tostring(inside(world, "sphere", 102)),
            count(world, "entered", "sphere", 102, mark_said)))
    mark_said = #said
    move(commands, player(world, 102), -6, 1, 41)
end)
local cone = {}
step(after(1), function(world, commands)
    cone.along = inside(world, "cone", 102)
    move(commands, player(world, 102), -6, 1, 45) -- 6 m along, 5 m aside: 40 degrees off
end)
step(after(1), function(world, commands)
    cone.aside = inside(world, "cone", 102)
    move(commands, player(world, 102), -11, 1, 60) -- round its side
end)
step(after(1), function(world, commands)
    move(commands, player(world, 102), -11, 1, 40) -- 11 m along
end)
step(after(1), function(world, commands)
    suite.assert_test("Z4_a_cone_holds_what_lies_within_its_range_and_angle",
        cone.along and not cone.aside and not inside(world, "cone", 102)
            and count(world, "entered", "cone", 102, mark_said) == 1 and count(world, "left", "cone", 102, mark_said) == 1,
        string.format("along %s, aside %s, past its range %s", tostring(cone.along), tostring(cone.aside),
            tostring(inside(world, "cone", 102))))
    move(commands, player(world, 102), 40, 1, 34) -- behind the wall
end)
local beam = {}
step(after(1), function(world, commands)
    beam.behind = inside(world, "beam", 102)
    move(commands, player(world, 102), 44, 1, 34) -- the line passes the wall's end, through a sensor
end)
step(after(1), function(world, commands)
    beam.clear = inside(world, "beam", 102)
    move(commands, player(world, 102), 60, 1, 34) -- in the room, behind its wall
end)
step(after(1), function(world, commands)
    beam.room_behind = inside(world, "room", 102)
    move(commands, player(world, 102), 64.5, 1, 34)
end)
step(after(1), function(world, commands)
    suite.assert_test("Z5_a_zone_that_must_see_holds_no_one_behind_a_wall",
        beam.behind == false and beam.clear and beam.room_behind == false and inside(world, "room", 102),
        string.format("the beam: behind the wall %s, in the clear %s; the room: behind its wall %s, in the clear %s",
            tostring(beam.behind), tostring(beam.clear), tostring(beam.room_behind), tostring(inside(world, "room", 102))))
    move(commands, player(world, 102), 23.2, 1, 0) -- touching the sphere, its centre 3.2 m from the sphere's
end)
step(after(1.5), function(world, commands)
    beam.edge = inside(world, "sphere", 102)
    mark_said, writes = #said, 0
    write_file_bytes("assets/" .. SERVER, read_file_bytes("assets/" .. SERVER))
end)
step(after(1.5), function(world, commands)
    beam.reloaded = beam.edge and inside(world, "sphere", 102) and inside(world, "box", 101) and #said == mark_said
    beam.said, beam.writes = #said - mark_said, writes
    move(commands, player(world, 101), 10, 1, 10)
    move(commands, player(world, 102), 20, 1, 1)
end)
step(after(1), function(world, commands)
    suite.assert_test("Z6_after_a_hot_reload_the_lists_stay_nothing_more_is_said_and_leaving_is_said_once",
        beam.reloaded and beam.writes == 0 and not inside(world, "box", 101) and count(world, "left", "box", 101, mark_said) == 1,
        string.format("at the edge %s, kept %s (%d said, %d lists written by the reload), left %d", tostring(beam.edge),
            tostring(beam.reloaded), beam.said, beam.writes, count(world, "left", "box", 101, mark_said)))
    move(commands, player(world, 101), -6, 1, 41)
end)
local shape = {}
step(after(1), function(world, commands)
    shape.cone = inside(world, "cone", 101)
    mark_said = #said
    commands:entity(zone(world, "cone"):id()):insert({ zone = { shape = "box", size = { x = 2, y = 2, z = 2 } } })
    commands:entity(zone(world, "late"):id()):insert({ zone = { sight = true } })
end)
step(after(0.5), function(world, commands)
    local cone, late = zone(world, "cone"), zone(world, "late")
    suite.assert_test("Z11_a_cone_made_a_box_drops_who_stood_in_the_cone_and_is_a_sensor_a_box_made_to_see_is_none",
        shape.cone and not inside(world, "cone", 101) and count(world, "left", "cone", 101, mark_said) == 1
            and cone:has("collision_trigger") and not late:has("collision_trigger") and not late:has("Collider3d"),
        string.format("in the cone %s, then %s, left %d, the box a sensor %s, the seeing one %s", tostring(shape.cone),
            tostring(inside(world, "cone", 101)), count(world, "left", "cone", 101, mark_said),
            tostring(cone:has("collision_trigger")), tostring(late:has("collision_trigger"))))
    move(commands, player(world, 101), 4.5, 1, 5) -- in the watch's sphere, where its wall hides nothing
end)
step(after(1), function(world, commands)
    suite.assert_test("Z5b_a_sphere_that_must_see_holds_who_it_sees_within_its_radius", inside(world, "watch", 101), "")

    local s, b = zone(world, "sphere"):get("core/net/sync"), zone(world, "box"):get("core/net/sync")
    suite.assert_test("Z7_a_replicated_zone_syncs_zone_and_its_list_from_the_server_and_a_node_none",
        type(s) == "table" and s.zone and s.zone.authority == "server" and s["zone/inside"]
            and s["zone/inside"].authority == "server" and type(b) ~= "table",
        string.format("sphere %s / %s, box %s", tostring(s and s.zone and s.zone.authority),
            tostring(s and s["zone/inside"] and s["zone/inside"].authority), tostring(b)))
    mark_said = #said
    was_in_sphere = inside(world, "sphere", 102)
    commands:entity(player(world, 102):id()):remove("player")
end)
step(after(0.5), function(world, commands)
    local p = player(world, 102)
    local listed = false
    for _, e in ipairs(zone(world, "sphere"):get("zone/inside")) do listed = listed or e == p:id() end
    suite.assert_test("Z8_player_taken_off_one_that_stays_takes_it_out_and_says_it_left",
        was_in_sphere and not listed and count(world, "left", "sphere", 102, mark_said) == 1,
        string.format("in the sphere before %s, listed %s, left %d", tostring(was_in_sphere), tostring(listed),
            count(world, "left", "sphere", 102, mark_said)))
    move(commands, player(world, 101), 1.5, 1, 0)
end)
step(function(world) return inside(world, "box", 101) end, function(world, commands)
    commands:entity(connection(world, 101):id()):despawn()
end)
step(after(1), function(world, commands)
    local list = zone(world, "box"):get("zone/inside")
    suite.assert_test("Z9_a_player_despawned_is_out_of_the_list", player(world, 101) == nil and #list == 0,
        string.format("player %s, %d listed", tostring((player(world, 101))), #list))
    commands:entity(zone(world, "box"):id()):remove("zone")
    commands:entity(zone(world, "sphere"):id()):remove("zone")
end)
step(after(0.5), function(world)
    local box, sphere = zone(world, "box"), zone(world, "sphere")
    local s = sphere:get("core/net/sync")
    suite.assert_test("Z10_zone_taken_off_takes_its_list_its_sensor_and_its_sync_entries",
        not box:has("zone/inside") and not box:has("collision_trigger") and not box:has("Collider3d")
            and not sphere:has("zone/inside") and (type(s) ~= "table" or (s.zone == nil and s["zone/inside"] == nil)),
        string.format("list %s, trigger %s, collider %s, sync %s", tostring(box:has("zone/inside")),
            tostring(box:has("collision_trigger")), tostring(box:has("Collider3d")), tostring(type(s) == "table" and s.zone)))
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("ZoneSuite")
    elseif s.ready(world) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 20 then
        suite.assert_test("Z0_stuck_at_step_" .. at, false, "")
        done = true
        suite.finish("ZoneSuite")
    end
end):in_set("zz/zone_drive")
