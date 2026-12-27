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
--   Z12 a cone that must see, carried by a player (its child, its node at the eye inside the
--      player's capsule): another player in its cone in the clear is held, from the frame the cone
--      is found; behind a wall, not
--   Z14 a player arriving in a carried cone's view is held in the frame it is first sent
--   Z13 a zone that must see on a map's node, a wall of the same map between it and a player: not
--      held; in the clear: held (the map's root is no player, so its walls are never skipped)
--   Z15 a box zone child spawned in one frame with its parent, placed and turned (a light's): its
--      place is the parent's times its offset, and its Transform stays the offset, as first seen
--      after transforms propagate and 60 frames on; a player standing there is in its list
--   Z16 a zone on a scene's node (a glTF custom property, turned by its parent node): the same, and
--      a player standing there is in its list, every load
--   Z17 a box carried by a player (a kinematic body) holds another player walking into it, and lets
--      it go walking out
--   Z18 a zone on a dynamic body's child leaves the body's mass as it was
--   Z19 a hot reload: the placed zones stay where they stood, their Transforms the offsets, and the
--      carried box keeps its player
--   Z10 and Z11 also see a sensor's parts go (its collider, its mass)
--   Z20 a box zone put round a dynamic body at rest, on an entity whose trigger is not a sensor yet
--      (`collision_trigger/init` does not run in that frame, as when the mod is required again on a
--      scene's re-spawn): the body is not moved, and the zone has no shape until it is a sensor
--   Z21 made a sensor: its shape lands, and a player walking in after is counted
--   Z22 a zone spawned round a body in the frame `collision_trigger` is reloaded: the body is not moved
--   Z23 a zone on an entity already a sensor (its owner's `Sensor3d`, no trigger): it gets its
--      trigger and its shape, and counts a player walking in
--   Z0b in no frame does a zone hold `Collider3d` without `Sensor3d`
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local Net = require("modules/core/net/shared/net.lua")
local AssetServer = require("bevy::asset::AssetServer")
local On = require("bevy::ecs::prelude::On")
local Quat = require("bevy::math::Quat")

local suite = require("modules/core/test_helpers.lua").create_suite("ZoneSuite")
local SERVER = "modules/zone/server/init.lua"

-- The scene of Z16, loaded at the start and spawned twice.
local SCENE, scene_asset = "modules/zone/tests/fixtures/zz_zone_scene.gltf#Scene0", nil
app:add_systems(Startup, { World, Commands, Res[AssetServer] }, function(world, commands, assets)
    Net.declare_ownership(world, commands)
    scene_asset = assets:load(SCENE)
    -- two boxes at rest, kept awake (a sleeping body ignores a new collider), which zones are later
    -- put round; and a trigger with nothing else, made a sensor by its mod here, which Z20 makes a zone
    for i, name in ipairs({ "rest", "rest2" }) do
        commands:spawn({ ["zz/body"] = { name = name }, Transform = { translation = { x = -60 - i * 10, y = 0.5, z = 0 } },
            RigidBody3d = "Dynamic", Collider3d = { cuboid = { hx = 0.5, hy = 0.5, hz = 0.5 } },
            Sleeping3d = { normalized_linear_threshold = -1, angular_threshold = -1, sleeping = false }, ["core/net/sync"] = false })
    end
    commands:spawn({ ["zz/zone"] = { name = "unsensed" }, Transform = { translation = { x = -70, y = 1.5, z = 0 } },
        collision_trigger = {}, ["core/net/sync"] = false })
    -- two dynamic balls on the floor, one with a zone on a child
    for i, name in ipairs({ "bare", "zoned" }) do
        local ball = commands:spawn({ ["zz/body"] = { name = name }, Transform = { translation = { x = -50 - i * 5, y = 0.5, z = 0 } },
            RigidBody3d = "Dynamic", Collider3d = { ball = { radius = 0.5 } }, ReadMassProperties3d = {}, ["core/net/sync"] = false }):id()
        if name == "zoned" then
            commands:spawn({ ["zz/zone"] = { name = "weightless" }, ChildOf = ball, Transform = { translation = { x = 0, y = 0, z = -3 } },
                zone = { size = { x = 2, y = 2, z = 2 } }, ["core/net/sync"] = false })
        end
    end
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
    -- the wall before a carried cone's far end
    commands:spawn({
        Transform = { translation = { x = 80, y = 1.5, z = -5 } },
        Collider3d = { cuboid = { hx = 1.5, hy = 2, hz = 0.1 } },
        RigidBody3d = "Fixed",
        ["core/net/sync"] = false,
    })
    -- a map: its root, a zone that must see, and a wall of its own beside it
    local map = commands:spawn({ Name = "zz_map", Transform = { translation = { x = 100, y = 0, z = 0 } },
        ["core/net/sync"] = false }):id()
    commands:spawn({ ["zz/zone"] = { name = "mapsee" }, ChildOf = map, Transform = { translation = { x = 0, y = 1, z = 0 } },
        zone = { shape = "sphere", radius = 4, sight = true }, ["core/net/sync"] = false })
    commands:spawn({ ChildOf = map, Transform = { translation = { x = 0, y = 1.5, z = 2 } },
        Collider3d = { cuboid = { hx = 2.5, hy = 2, hz = 0.1 } }, RigidBody3d = "Fixed", ["core/net/sync"] = false })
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
    for _, z in ipairs(world:query({ with = { "zz/zone" }, optional = { "zone", "zone/inside", "core/net/sync", "collision_trigger", "Collider3d", "ColliderMassProperties3d" } })) do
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

-- Each placed zone's Transform and place (by its `zz/zone` name, or a scene node's Name), as first
-- seen after transforms have propagated, 60 frames on, and now. A scene loaded again starts afresh.
local scene
local placed = {}
local function named(e)
    if e:has("zz/zone") then return e:get("zz/zone").name end
    local n = e:get("Name")
    return type(n) == "table" and n.name or n
end
app:add_systems(Last, { Query[{ with = { "zone", "Transform", "GlobalTransform" }, optional = { "zz/zone", "Name" } }] }, function(zones)
    for _, e in ipairs(zones:iter()) do
        local n = named(e)
        if n == "fixture" or n == "zz_lamp" then
            local r = placed[n]
            if r == nil or r.id ~= e:id() then
                r = { id = e:id(), frames = 0 }
                placed[n] = r
            end
            r.frames = r.frames + 1
            r.now = { t = e:get("Transform").translation, g = e.GlobalTransform:compute_transform().translation }
            if r.frames == 1 then r.first = r.now elseif r.frames == 60 then r.later = r.now end
        end
    end
end):in_set("zz/zone_placed")

local function near(a, b)
    return math.abs(a.x - b.x) < 1e-3 and math.abs(a.y - b.y) < 1e-3 and math.abs(a.z - b.z) < 1e-3
end

-- First seen and 60 frames on: its Transform the offset, its place `at`.
local function stands(n, offset, at)
    local r = placed[n]
    return r ~= nil and r.later ~= nil and near(r.first.t, offset) and near(r.first.g, at)
        and near(r.later.t, offset) and near(r.later.g, at)
end

local function describe(n)
    local r = placed[n]
    local function v(p) return string.format("(%.2f, %.2f, %.2f)", p.x, p.y, p.z) end
    if r == nil or r.later == nil then return n .. " not seen 60 frames" end
    return string.format("%s: Transform %s then %s, place %s then %s", n, v(r.first.t), v(r.later.t), v(r.first.g), v(r.later.g))
end

-- Whether the scene's lamp zone holds that client's player.
local function lamp_holds(world, client_id)
    local p = player(world, client_id)
    for _, z in ipairs(world:query({ with = { "zone", "Name" }, optional = { "zone/inside" } })) do
        if named(z) == "zz_lamp" then
            for _, e in ipairs(z:get("zone/inside") or {}) do
                if p and e == p:id() then return true end
            end
            return false
        end
    end
    return nil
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
            and cone:has("collision_trigger") and not late:has("collision_trigger") and not late:has("Collider3d")
            and not late:has("ColliderMassProperties3d"),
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
step(after(0.5), function(world, commands)
    local box, sphere = zone(world, "box"), zone(world, "sphere")
    local s = sphere:get("core/net/sync")
    suite.assert_test("Z10_zone_taken_off_takes_its_list_its_sensor_and_its_sync_entries",
        not box:has("zone/inside") and not box:has("collision_trigger") and not box:has("Collider3d")
            and not box:has("ColliderMassProperties3d")
            and not sphere:has("zone/inside") and (type(s) ~= "table" or (s.zone == nil and s["zone/inside"] == nil)),
        string.format("list %s, trigger %s, collider %s, sync %s", tostring(box:has("zone/inside")),
            tostring(box:has("collision_trigger")), tostring(box:has("Collider3d")), tostring(type(s) == "table" and s.zone)))
    for _, id in ipairs({ 103, 104 }) do
        commands:spawn({ ["core/net/connection"] = { client_id = id, observer = false }, ["core/net/sync"] = false })
    end
end)
local carried = {}
-- Before Update, where a zone that must see is tested again each frame: the held cone's list as
-- `zone/found` left it, and 105's place in the second held cone's as `zone/arrive` left it.
local firsts = {}
app:add_systems(PreUpdate, { World }, function(world)
    local held = zone(world, "held")
    if firsts.held == nil and held and held:has("zone/inside") then firsts.held = inside(world, "held", 103) end
    if firsts[105] == nil and player(world, 105) then firsts[105] = inside(world, "held2", 105) end
end):in_set("zz/zone_firsts")
step(function(world) return player(world, 103) and player(world, 104) and t - mark > 1 end, function(world, commands)
    move(commands, player(world, 104), 80, 1, 0)
    move(commands, player(world, 103), 80, 1, -3)
end)
step(after(1.5), function(world, commands)
    -- held at 104's eye, inside its capsule (radius 0.4, half height 0.5), facing its -Z
    commands:spawn({ ["zz/zone"] = { name = "held" }, ChildOf = player(world, 104):id(),
        Transform = { translation = { x = 0, y = 0.6, z = 0 } },
        zone = { shape = "cone", range = 10, angle = math.rad(25), sight = true }, ["core/net/sync"] = false })
end)
step(after(1), function(world, commands)
    carried.clear = inside(world, "held", 103) and firsts.held == true
    move(commands, player(world, 103), 80, 1, -7)
end)
step(after(1), function(world, commands)
    suite.assert_test("Z12_a_carried_zone_that_must_see_holds_who_it_sees_past_its_carrier_not_behind_a_wall",
        carried.clear and not inside(world, "held", 103) and not inside(world, "held", 104),
        string.format("clear (and found) %s %s, behind the wall %s, carrier %s", tostring(carried.clear), tostring(firsts.held), tostring(inside(world, "held", 103)),
            tostring(inside(world, "held", 104))))
    move(commands, player(world, 103), 100, 1, 3.5)
end)
step(after(1.5), function(world, commands)
    carried.walled = inside(world, "mapsee", 103)
    move(commands, player(world, 103), 100, 1, -2)
end)
step(after(1.5), function(world, commands)
    suite.assert_test("Z13_a_maps_zone_that_must_see_holds_no_one_behind_its_own_maps_wall",
        carried.walled == false and inside(world, "mapsee", 103),
        string.format("behind the wall %s, in the clear %s", tostring(carried.walled), tostring(inside(world, "mapsee", 103))))
    -- 104 behind the spawn point, a second cone at its eye turned to face it; the spawner's player for
    -- 102, given again after `player` was taken off, out of the way
    for _, q in ipairs(world:query({ with = { "player", "core/net/owner" } })) do
        local c = world:get_entity(q:get("core/net/owner"))
        if c and (c:get("core/net/connection") or {}).client_id == 102 then move(commands, q, -20, 1, 20) end
    end
    move(commands, player(world, 104), 1.5, 1, -5)
    commands:spawn({ ["zz/zone"] = { name = "held2" }, ChildOf = player(world, 104):id(),
        Transform = { translation = { x = 0, y = 0.6, z = 0 }, rotation = Quat.from_rotation_y(math.pi) },
        zone = { shape = "cone", range = 10, angle = math.rad(25), sight = true }, ["core/net/sync"] = false })
end)
step(after(1.5), function(world, commands)
    commands:spawn({ ["core/net/connection"] = { client_id = 105, observer = false }, ["core/net/sync"] = false })
end)
step(function(world) return player(world, 105) and t - mark > 1 end, function(world, commands)
    suite.assert_test("Z14_a_player_arriving_in_a_carried_zones_view_is_held_as_it_is_first_sent",
        firsts[105] == true and inside(world, "held2", 105),
        string.format("first %s, now %s", tostring(firsts[105]), tostring(inside(world, "held2", 105))))
    -- a light: its parent placed and turned, its zone child, in one frame
    local fixture = commands:spawn({ Transform = { translation = { x = 140, y = 3, z = 0 }, rotation = Quat.from_rotation_y(math.pi / 2) },
        ["core/net/sync"] = false }):id()
    commands:spawn({ ["zz/zone"] = { name = "fixture" }, ChildOf = fixture, Transform = { translation = { x = 4, y = -2, z = 0 } },
        zone = { size = { x = 2, y = 2, z = 2 } }, ["core/net/sync"] = false })
end)
step(function() return placed.fixture and placed.fixture.later end, function(world, commands)
    move(commands, player(world, 103), 140, 1, -4)
end)
step(after(1), function(world, commands)
    suite.assert_test("Z15_a_zone_child_spawned_with_its_turned_parent_stands_where_its_node_stands",
        stands("fixture", { x = 4, y = -2, z = 0 }, { x = 140, y = 1, z = -4 }) and inside(world, "fixture", 103),
        describe("fixture") .. ", held " .. tostring(inside(world, "fixture", 103)))
    scene = commands:spawn({ SceneRoot = scene_asset, ["gltf/mod_registry"] = {}, Transform = {},
        ["core/net/sync"] = false }):id()
end)
step(function() return placed.zz_lamp and placed.zz_lamp.later end, function(world, commands)
    move(commands, player(world, 103), 160, 1, -4)
end)
local loads = {}
step(after(1), function(world, commands)
    loads[1] = stands("zz_lamp", { x = 4, y = -2, z = 0 }, { x = 160, y = 1, z = -4 }) and lamp_holds(world, 103)
    loads[1.5] = describe("zz_lamp") .. ", held " .. tostring(lamp_holds(world, 103))
    commands:entity(scene):despawn()
end)
step(after(0.5), function(world, commands)
    placed.zz_lamp = nil
    scene = commands:spawn({ SceneRoot = scene_asset, ["gltf/mod_registry"] = {}, Transform = {},
        ["core/net/sync"] = false }):id()
end)
step(function() return placed.zz_lamp and placed.zz_lamp.later end, function(world, commands)
    suite.assert_test("Z16_a_scene_nodes_zone_stands_where_its_node_stands_every_load",
        loads[1] and stands("zz_lamp", { x = 4, y = -2, z = 0 }, { x = 160, y = 1, z = -4 }) and lamp_holds(world, 103),
        string.format("first load: %s; second: %s, held %s", loads[1.5], describe("zz_lamp"), tostring(lamp_holds(world, 103))))
    -- a box 3 m before 104 (standing at (1.5, 1, -5)), with 103 away from it
    commands:spawn({ ["zz/zone"] = { name = "carried" }, ChildOf = player(world, 104):id(),
        Transform = { translation = { x = 0, y = 0, z = -3 } }, zone = { size = { x = 2, y = 2, z = 2 } }, ["core/net/sync"] = false })
end)
step(after(1), function(world, commands)
    move(commands, player(world, 103), 1.5, 1, -8)
end)
step(after(1), function(world, commands)
    suite.assert_test("Z17_a_box_carried_by_a_player_holds_another_walking_into_it", inside(world, "carried", 103), "")
    local mass = {}
    for _, b in ipairs(world:query({ with = { "zz/body", "ReadMassProperties3d" } })) do
        mass[b:get("zz/body").name] = b:get("ReadMassProperties3d").mass
    end
    suite.assert_test("Z18_a_zone_on_a_dynamic_bodys_child_leaves_its_mass_as_it_was",
        mass.bare and mass.zoned and mass.bare > 0 and math.abs(mass.zoned - mass.bare) < 1e-4,
        string.format("bare %s, zoned %s", tostring(mass.bare), tostring(mass.zoned)))
    mark_said = #said
    write_file_bytes("assets/" .. SERVER, read_file_bytes("assets/" .. SERVER))
end)
step(after(1.5), function(world, commands)
    local function now(n, offset, at)
        local r = placed[n]
        return r and r.now and near(r.now.t, offset) and near(r.now.g, at)
    end
    suite.assert_test("Z19_after_a_hot_reload_placed_zones_stay_where_they_stood",
        now("fixture", { x = 4, y = -2, z = 0 }, { x = 140, y = 1, z = -4 })
            and now("zz_lamp", { x = 4, y = -2, z = 0 }, { x = 160, y = 1, z = -4 })
            and inside(world, "carried", 103) and lamp_holds(world, 103) == false and #said == mark_said,
        describe("fixture") .. "; " .. describe("zz_lamp") .. string.format("; carried %s, %d said",
            tostring(inside(world, "carried", 103)), #said - mark_said))
    mark_said = #said
    move(commands, player(world, 103), 1.5, 1, -14)
end)
step(after(1), function(world, commands)
    suite.assert_test("Z17b_a_player_walking_out_of_a_carried_box_leaves_it",
        not inside(world, "carried", 103) and count(world, "left", "carried", 103, mark_said) == 1,
        string.format("inside %s, left %d", tostring(inside(world, "carried", 103)), count(world, "left", "carried", 103, mark_said)))
end)

-- Every frame a zone held `Collider3d` without `Sensor3d` (solid), by name.
local solid = {}
app:add_systems(Last, { Query[{ with = { "zone", "Collider3d" }, optional = { "Sensor3d", "zz/zone", "Name" } }] }, function(zones)
    for _, z in ipairs(zones:iter()) do
        if not z:has("Sensor3d") then solid[#solid + 1] = named(z) end
    end
end):in_set("zz/zone_solid")

local function body_at(world, name)
    for _, b in ipairs(world:query({ with = { "zz/body", "Transform" } })) do
        if b:get("zz/body").name == name then return b:get("Transform").translation end
    end
end
local function moved(from, to) return from == nil or to == nil or not near(from, to) end
local rest = {}
step(after(0.5), function(world, commands)
    -- the trigger no longer a sensor, as one whose mod has not run yet
    commands:entity(zone(world, "unsensed"):id()):remove("Sensor3d")
end)
step(after(0.5), function(world, commands)
    rest.from = body_at(world, "rest")
    commands:entity(zone(world, "unsensed"):id()):insert({ zone = { size = { x = 4, y = 3, z = 4 } } })
end)
step(after(1.5), function(world, commands)
    local z = zone(world, "unsensed")
    rest.to = body_at(world, "rest")
    suite.assert_test("Z20_a_zone_put_round_a_body_before_its_trigger_is_a_sensor_moves_it_by_nothing",
        not moved(rest.from, rest.to) and not z:has("Collider3d"),
        string.format("moved %s, a shape %s", tostring(moved(rest.from, rest.to)), tostring(z:has("Collider3d"))))
    commands:entity(z:id()):insert({ Sensor3d = {} })
end)
step(after(0.5), function(world, commands)
    rest.built = zone(world, "unsensed"):has("Collider3d")
    move(commands, player(world, 103), -68.6, 1, 1.5)
end)
step(after(1), function(world, commands)
    suite.assert_test("Z21_made_a_sensor_its_shape_lands_and_a_player_walking_in_is_counted",
        rest.built and inside(world, "unsensed", 103) and not moved(rest.from, body_at(world, "rest")),
        string.format("built %s, held %s", tostring(rest.built), tostring(inside(world, "unsensed", 103))))
    rest.from2 = body_at(world, "rest2")
    write_file_bytes("assets/modules/collision_trigger/shared/init.lua", read_file_bytes("assets/modules/collision_trigger/shared/init.lua"))
    commands:spawn({ ["zz/zone"] = { name = "reloaded" }, Transform = { translation = { x = -80, y = 1.5, z = 0 } },
        zone = { size = { x = 4, y = 3, z = 4 } }, ["core/net/sync"] = false })
end)
step(after(1.5), function(world, commands)
    local z = zone(world, "reloaded")
    suite.assert_test("Z22_a_zone_spawned_round_a_body_as_collision_trigger_reloads_moves_it_by_nothing",
        not moved(rest.from2, body_at(world, "rest2")) and z:has("Collider3d") and z:has("collision_trigger"),
        string.format("moved %s, a shape %s", tostring(moved(rest.from2, body_at(world, "rest2"))), tostring(z:has("Collider3d"))))
    commands:spawn({ ["zz/zone"] = { name = "owned" }, Transform = { translation = { x = -90, y = 1.5, z = 0 } },
        Sensor3d = {}, zone = { size = { x = 4, y = 3, z = 4 } }, ["core/net/sync"] = false })
end)
step(after(0.5), function(world, commands)
    move(commands, player(world, 103), -90, 1, 0)
end)
step(after(1), function(world, commands)
    local z = zone(world, "owned")
    suite.assert_test("Z23_a_zone_on_an_entity_already_a_sensor_gets_its_trigger_and_counts",
        z:has("collision_trigger") and z:has("Collider3d") and inside(world, "owned", 103),
        string.format("trigger %s, shape %s, held %s", tostring(z:has("collision_trigger")), tostring(z:has("Collider3d")),
            tostring(inside(world, "owned", 103))))
    suite.assert_test("Z0b_no_zone_ever_holds_a_shape_without_being_a_sensor", #solid == 0,
        string.format("%d frames solid, first %s", #solid, tostring(solid[1])))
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
