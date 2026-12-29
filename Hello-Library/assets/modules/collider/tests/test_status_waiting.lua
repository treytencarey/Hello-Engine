-- `collider/status` of a scene whose nodes get their components over several frames
-- (`gltf/mod_registry/waiting`): never "done" while a node that carries a collider still waits.
--
-- Server side. The scenes are markers.glb with a hundred plain nodes between `fx_floor`
-- (`collider/mesh`) and `fx_box` (`collider/bb`), so one of the two is built frames before the
-- other. The plain ones have a mesh as well: nodes come by archetype, and those without would all
-- come first. Which end comes first is Bevy's.
--
-- W1 the mod of the last node loads with it: "building" from the first shape on, "done" only once
--    the other has its own, one change
-- W2 the same with both mods loaded
-- W3 one collider, in the middle: "done" once nothing waits, though no collider changes then
-- W4 a collider on every node, in frames with time to spare: the last ones are not known to
--    `collider` yet in the frame that builds those before them, and that is not "done" either
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local json = require("modules/core/dkjson.lua")
local AssetServer = require("bevy::asset::AssetServer")
local suite = require("modules/core/test_helpers.lua").create_suite("ColliderStatusWaitingSuite")
local T = suite.assert_test

-- markers.glb with these nodes, in this order; a number is that many plain ones.
local SOURCE = read_file_bytes("assets/modules/gltf/mod_registry/tests/fixtures/markers.glb")
local function write_scene(file, order)
    local length = string.unpack("<I4", SOURCE, 13)
    local gltf = json.decode(SOURCE:sub(21, 20 + length))
    local named, nodes, roots = {}, {}, {}
    for _, n in ipairs(gltf.nodes) do named[n.name] = n end
    for _, what in ipairs(order) do
        if named[what] ~= nil then
            nodes[#nodes + 1] = named[what]
        else
            for _ = 1, what do nodes[#nodes + 1] = { name = "plain", mesh = named.fx_floor.mesh, extras = { ["zz/plain"] = "{}" } } end
        end
    end
    for i = 1, #nodes do roots[i] = i - 1 end
    gltf.nodes, gltf.scenes = nodes, { { nodes = roots } }
    gltf.animations, gltf.skins, gltf.cameras, gltf.extensions = nil, nil, nil, nil
    local text = json.encode(gltf)
    text = text .. string.rep(" ", -#text % 4)
    local rest = SOURCE:sub(21 + length)
    write_file_bytes("assets/" .. file, "glTF" .. string.pack("<I4I4I4", 2, 20 + #text + #rest, #text) .. "JSON" .. text .. rest)
end
local BOTH, FLOOR = "modules/collider/tests/zz_waiting_both.glb", "modules/collider/tests/zz_waiting_floor.glb"
write_scene(BOTH, { "fx_floor", 100, "fx_box" })
write_scene(FLOOR, { 50, "fx_floor", 50 })
local EVERY, every = "modules/collider/tests/zz_waiting_every.glb", {}
for i = 1, 100 do every[i] = "fx_floor" end
every[101] = "fx_box"
write_scene(EVERY, every)

app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
end)

-- The registry's slowest order, which its schedule leaves open: a mod's base comes two frames after it.
app:configure_sets(First, "core/mod_registry/half_loaded"):before("core/mod_registry")
app:configure_sets(First, "core/mod_registry"):before("gltf/mod_registry/apply")

local phase, clock, scene, shaped, plain = "wait", 0, nil, 0, 0
local states, early = {}, 0

-- Spends the frame's time ahead of the nodes, so they come ten or so a frame.
app:add_systems(First, {}, function()
    local from = os.clock()
    repeat until phase == "W4" or os.clock() - from > 0.006
end):in_set("zz/status_waiting_hog"):before("gltf/mod_registry/apply")

local function shapes(world, scene, name)
    return #world:query({ iter_many = world:descendants(scene), with = { name } })
end

app:add_systems(Update, { World, Commands, Res[AssetServer] }, function(world, commands, asset_server)
    clock = clock + (world:delta_time() or 0)
    local function begin(next_phase, file, shapes_wanted, plain_wanted)
        phase, clock, states, early, shaped, plain = next_phase, 0, {}, 0, shapes_wanted, plain_wanted
        if scene ~= nil then commands:entity(scene):despawn() end
        scene = commands:spawn({ SceneRoot = asset_server:load(file .. "#Scene0"), Transform = {}, ["gltf/mod_registry"] = {} }):id()
    end
    if phase == "wait" then
        if clock > 1.5 then begin("W1", BOTH, 2, 100) end
        return
    elseif phase == "done" then
        return
    end

    local row = world:query({ iter_many = { scene }, with = { "SceneRoot" }, optional = { "collider/status" } })[1]
    local status = row and row:get("collider/status")
    local built = shapes(world, scene, "collider/mesh/shape") + shapes(world, scene, "collider/bb/shape")
    local state = status and status.state
    if state ~= states[#states] then states[#states + 1] = state end
    if state == "done" and (built < shaped or shapes(world, scene, "zz/plain") < plain) then early = early + 1 end

    if state == "done" and clock > 1 then
        local seen = table.concat(states, " > ") .. ", " .. built .. " shapes, " .. early .. " early frames"
        T(phase .. "_never_done_early", early == 0, seen)
        T(phase .. "_building_then_done", #states == 2 and states[1] == "building" and built == shaped, seen)
        if phase == "W1" then
            begin("W2", BOTH, 2, 100)
        elseif phase == "W2" then
            begin("W3", FLOOR, 1, 100)
        elseif phase == "W3" then
            begin("W4", EVERY, 101, 0)
        else
            phase = "done"
        end
    elseif clock > 10 then
        T(phase .. "_reached", false, "stuck for 10 s; " .. table.concat(states, " > ") .. ", " .. built .. " shapes")
        phase = "done"
    end
    if phase == "done" then
        os.remove("assets/" .. BOTH)
        os.remove("assets/" .. FLOOR)
        os.remove("assets/" .. EVERY)
        suite.finish("ColliderStatusWaitingSuite")
    end
end):in_set("zz/status_waiting_suite"):after("collider/status")
