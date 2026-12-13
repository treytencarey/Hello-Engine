-- --host --headless
-- `movement/ground` reads what holds a walker up, and a sensor holds nothing up: a walker held in
-- the air inside a fixed sensor ball is not grounded, and one on the floor inside another is.
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")

local suite = helpers.create_suite("MovementGroundSuite")

-- This client's world net, unconnected: what the client owns here is in its `core/net/owns`.
local world_net

local function sensor_ball(commands, x, y)
    commands:spawn({
        Transform = { translation = { x = x, y = y, z = 0 } },
        RigidBody3d = "Fixed",
        Collider3d = { ball = 3 },
        Sensor3d = {},
    })
end

-- A walker this client owns, held where it is by a fixed body.
local function walker(commands, name, x, y)
    commands:spawn({
        ["zz/name"] = { name = name },
        movement = {},
        ["core/net/owner"] = world_net,
        ["core/net/sync"] = false,
        Transform = { translation = { x = x, y = y, z = 0 } },
        RigidBody3d = "Fixed",
        Collider3d = { capsule_y = { radius = 0.4, half_height = 0.5 } },
    })
end

app:add_systems(Startup, { Commands }, function(commands)
    world_net = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzground" },
        ["core/net/sync"] = false,
    }):id()
    commands:spawn({
        Transform = { translation = { x = 0, y = 0, z = 0 } },
        RigidBody3d = "Fixed",
        Collider3d = { cuboid = { hx = 50, hy = 0.1, hz = 50 } },
    })
    -- 5 m up, its origin at the ball's centre: the ray down starts inside the ball
    walker(commands, "in the air", -10, 5)
    sensor_ball(commands, -10, 5)
    -- standing on the floor's top (0.1), 0.9 below its origin, inside a ball of its own
    walker(commands, "on the floor", 10, 1)
    sensor_ball(commands, 10, 1)
end)

local function named(world, name)
    for _, e in ipairs(world:query({ with = { "zz/name" }, optional = { "movement/grounded" } })) do
        if e:get("zz/name").name == name then
            return e
        end
    end
end

local clock, done = 0, false

app:add_systems(Update, { World }, function(world)
    if done then return end
    clock = clock + (world:delta_time() or 0)
    if clock > 1 then
        done = true
        local air, floor = named(world, "in the air"), named(world, "on the floor")
        suite.assert_test("G1_in_the_air_inside_a_sensor_is_not_grounded", air ~= nil and not air:has("movement/grounded"), "")
        suite.assert_test("G2_on_the_floor_inside_a_sensor_is_grounded", floor ~= nil and floor:has("movement/grounded"), "")
        suite.finish("MovementGroundSuite")
    end
end):in_set("zz/movement_ground_suite")
