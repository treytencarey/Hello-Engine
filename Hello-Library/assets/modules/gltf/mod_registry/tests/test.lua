-- Blender custom properties become components, by change detection.
--
-- Fixture: tests/fixtures/markers.glb, a Blender export with Include: Custom
-- Properties. fx_box `collider/bb`, fx_floor `collider/mesh`, fx_start `player/spawner/point`,
-- fx_view `fx/view = { order = 1, fov }`, fx_json `fx/json` as a JSON string, fx_light
-- `fx/light`, and the scene's own `fx/look`. The suite loads a copy of it, so it can
-- re-export the copy. Server side.
--
-- G1 every key lands on its node as a component with its config, the scene's on the scene's node
-- G2 a JSON-object string is decoded
-- G3 Name reads back as written, with no quotes to strip
-- G4 extras changed in place: a new key lands; scalar values never become components
-- G5 a re-export respawns the nodes and applies them again; a key renamed in the file leaves the
--    old name on no node
-- G6 added to a scene that already loaded, it applies that scene
-- G7 taken off a carrier that stays: the nodes stay, and their extras' components go
-- G8 the mod's file is edited (hot reload): the main scene's nodes keep their components, and
--    fx_box still has one box
--
-- Scenes of 2000 nodes, more than a frame has time for (zz_many.gltf, written here):
-- G9 they get their components over many frames, twenty nodes at most in one, each node once,
--    and nothing is left waiting; in frames whose time is spent, still ten and no more than one over
-- G10 a hot reload midway: every node has its component, and none that waited is done twice
-- G11 taken off midway: the nodes stay, none has a component, none waits
-- G12 the scene despawned midway: nothing is left of it
-- G13 the file exported again midway: every new node has what the new file names
-- G14 a node's extras changed in place midway: it gets the new key, and the others still get theirs
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local AssetServer = require("bevy::asset::AssetServer")
local MessageReader = require("bevy::prelude").MessageReader

local suite = helpers.create_suite("GltfModRegistrySuite")
local T = suite.assert_test

local SOURCE = read_file_bytes("assets/modules/gltf/mod_registry/tests/fixtures/markers.glb")
local COPY = "modules/gltf/mod_registry/tests/fixtures/zz_markers_copy.glb"
write_file_bytes("assets/" .. COPY, SOURCE)

local MANY = "modules/gltf/mod_registry/tests/fixtures/zz_many.gltf"
local function write_many(key)
    local nodes, roots = {}, {}
    for i = 1, 2000 do
        nodes[i] = string.format('{"name":"n%d","extras":{"%s":"{\\"i\\": %d}"}}', i, key, i)
        roots[i] = tostring(i - 1)
    end
    write_file_bytes("assets/" .. MANY, '{"asset":{"version":"2.0"},"scene":0,"scenes":[{"nodes":[' .. table.concat(roots, ",")
        .. ']}],"nodes":[' .. table.concat(nodes, ",") .. "]}")
end
write_many("fx/many")
local MOD = "assets/modules/gltf/mod_registry/init.lua"
local MOD_SOURCE = read_file_bytes(MOD)

app:add_systems(Startup, { Commands, Res[AssetServer] }, function(commands, asset_server)
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
    commands:spawn({
        ["zz/root"] = { name = "late" },
        SceneRoot = asset_server:load("modules/gltf/mod_registry/tests/fixtures/markers.glb#Scene0"),
        Transform = { translation = { x = 50, y = 0, z = 0 } },
    })
end)

local function root(world, name)
    for _, e in ipairs(world:query({ with = { "zz/root" } })) do
        if e:get("zz/root").name == name then
            return e
        end
    end
end

-- The node, not its mesh primitive, which can share its Name: the node has the extras.
local function node(world, root_name, name)
    local r = root(world, root_name)
    if r == nil then
        return nil
    end
    for _, e in ipairs(world:query({
        iter_many = world:descendants(r:id()),
        with = { "Name" },
        any_of = { "GltfExtras", "GltfSceneExtras" },
        optional = { "player/spawner/point", "fx/view", "collider/bb", "collider/mesh", "fx/look",
            "fx/json", "fx/nosj", "fx/other", "fx/scalar", "fx/text" },
    })) do
        if e:get("Name").name == name then
            return e
        end
    end
end

local function scene_node(world, root_name)
    local r = root(world, root_name)
    return r and world:query({
        iter_many = world:descendants(r:id()),
        with = { "GltfSceneExtras" },
        optional = { "fx/look" },
    })[1]
end

local function quoted_names(world)
    local n = 0
    for _, e in ipairs(world:query({ with = { "Name", "GltfExtras" } })) do
        if e:get("Name").name:sub(1, 1) == '"' then
            n = n + 1
        end
    end
    return n
end

local reloaded = {}

app:add_systems(Update, { MessageReader["core/hot_reload/file_changed"] }, function(changed)
    for _, event in ipairs(changed:read()) do
        reloaded[#reloaded + 1] = tostring(event.path)
    end
end):in_set("zz/gltf_suite_reloads")

local function was_reloaded(file)
    for _, path in ipairs(reloaded) do
        if path:find(file, 1, true) then
            return true
        end
    end
    return false
end

local function touch(file)
    local path = "assets/" .. file
    write_file_bytes(path, read_file_bytes(path))
end

local phase, clock, frames = "wait", 0, 0
local first_start
local reload_left = 0

-- The frames in which nodes got `fx/many`, how many in each, and every write of it.
local landed, writes = {}, 0
app:add_systems(Update, {
    Query[{ added = { "fx/many" } }],
    Query[{ changed = { "fx/many" } }],
}, function(added, changed)
    if not added:is_empty() then landed[#landed + 1] = #added:iter() end
    writes = writes + #changed:iter()
end):in_set("zz/gltf_suite_landed")

-- Spends the frame's time ahead of the mod.
app:add_systems(First, {}, function()
    if phase == "busy" then
        local from = os.clock()
        repeat until os.clock() - from > 0.01
    end
end):in_set("zz/gltf_suite_hog"):before("gltf/mod_registry/apply")

-- How many nodes of the many still wait, or nil when nothing waits.
local function waiting(world)
    local r = root(world, "many")
    local row = r and world:query({ iter_many = { r:id() }, with = { "gltf/mod_registry/waiting" } })[1]
    return row and #row:get("gltf/mod_registry/waiting").nodes
end

local function count(world, name) return #world:query({ with = { name } }) end

local function all_landed()
    local sum, least, most = 0, math.huge, 0
    for i, n in ipairs(landed) do
        sum, most = sum + n, math.max(most, n)
        if i < #landed then least = math.min(least, n) end
    end
    return sum, least, most
end

local function clean()
    os.remove("assets/" .. COPY)
    os.remove("assets/" .. MANY)
end

app:add_systems(Update, { World, Commands, Res[AssetServer] }, function(world, commands, asset_server)
    clock = clock + (world:delta_time() or 0)
    frames = frames + 1
    local function step(next_phase) phase, clock, frames = next_phase, 0, 0 end
    local function spawn_many()
        landed, writes = {}, 0
        commands:spawn({
            ["zz/root"] = { name = "many" },
            SceneRoot = asset_server:load(MANY .. "#Scene0"),
            Transform = {},
            ["gltf/mod_registry"] = {},
        })
    end

    -- Bevy's watcher reports the copy's creation a moment later, and a scene loaded by then
    -- would respawn once.
    if phase == "wait" and clock > 1.5 then
        commands:spawn({
            ["zz/root"] = { name = "main" },
            SceneRoot = asset_server:load(COPY .. "#Scene0"),
            Transform = {},
            ["gltf/mod_registry"] = {},
        })
        step("applied")

    elseif phase == "applied" then
        local start = node(world, "main", "fx_start")
        local json = node(world, "main", "fx_json")
        -- Bevy's scene spawner ignores a change in the frames just after a scene's spawn.
        if start and start:has("player/spawner/point") and json and json:has("fx/json") and frames > 10 then
            T("G1_fx_start_has_player_spawner_point", true, "")
            local view = node(world, "main", "fx_view")
            local vp = view and view:get("fx/view")
            T("G1_fx_view_keeps_its_config", vp ~= nil and vp.order == 1
                and type(vp.fov) == "number" and vp.fov > 0.3 and vp.fov < 0.5,
                "viewpoint " .. tostring(vp and vp.order) .. " " .. tostring(vp and vp.fov))
            local box = node(world, "main", "fx_box")
            T("G1_fx_box_has_collider_bb", box ~= nil and box:has("collider/bb"), "missing")
            local floor = node(world, "main", "fx_floor")
            T("G1_fx_floor_has_collider_mesh", floor ~= nil and floor:has("collider/mesh"), "missing")
            local scene = scene_node(world, "main")
            local look = scene and scene:get("fx/look")
            T("G1_the_scene_extras_land_on_the_scene_node", look ~= nil and look.tonemapping == "AgX",
                "fx/look " .. tostring(look and look.tonemapping))
            local fj = json:get("fx/json")
            T("G2_a_json_string_is_decoded", fj.a == 1 and fj.b == "two",
                "a=" .. tostring(fj.a) .. " b=" .. tostring(fj.b))
            T("G3_names_read_as_written", quoted_names(world) == 0, quoted_names(world) .. " quoted")
            first_start = start:id()
            commands:entity(json:id()):insert({
                GltfExtras = { value = '{"fx/other": {"k": 2}, "fx/scalar": 1, "fx/text": "x"}' },
            })
            step("changed")
        end

    elseif phase == "changed" then
        local json = node(world, "main", "fx_json")
        local other = json and json:get("fx/other")
        if other ~= nil then
            T("G4_a_new_key_lands", other.k == 2, "k=" .. tostring(other.k))
            T("G4_scalars_are_not_components", not json:has("fx/scalar") and not json:has("fx/text"),
                "a scalar became a component")
            -- Same length, so the binary chunk's offsets stay right.
            write_file_bytes("assets/" .. COPY, (SOURCE:gsub("fx/json", "fx/nosj")))
            step("reexported")
        end

    elseif phase == "reexported" then
        local start = node(world, "main", "fx_start")
        local json = node(world, "main", "fx_json")
        if start and start:id() ~= first_start and start:has("player/spawner/point") and json and json:has("fx/nosj") then
            T("G5_a_reexport_applies_the_new_nodes", true, "")
            T("G5_a_renamed_key_leaves_the_old_name_on_no_node",
                #world:query({ with = { "fx/json" } }) == 0 and not json:has("fx/other"),
                "fx/json on " .. #world:query({ with = { "fx/json" } }))
            local late = node(world, "late", "fx_start")
            T("G6_setup_nothing_without_the_component", late ~= nil and not late:has("player/spawner/point"),
                "applied too early")
            commands:entity(root(world, "late"):id()):insert({ ["gltf/mod_registry"] = {} })
            step("late")
        end

    elseif phase == "late" then
        local late = node(world, "late", "fx_start")
        if late and late:has("player/spawner/point") then
            T("G6_added_to_a_loaded_scene_it_applies_it", true, "")
            commands:entity(root(world, "late"):id()):remove("gltf/mod_registry")
            step("removed")
        end

    elseif phase == "removed" then
        local start = node(world, "late", "fx_start")
        local box = node(world, "late", "fx_box")
        if start and not start:has("player/spawner/point") and box and not box:has("collider/bb") then
            T("G7_taken_off_its_nodes_lose_their_components", true, "")
            T("G7_the_main_scene_keeps_its_own", node(world, "main", "fx_start"):has("player/spawner/point"), "lost")
            touch("modules/gltf/mod_registry/init.lua")
            step("reload")
        end

    elseif phase == "reload" and was_reloaded("gltf/mod_registry/init.lua") then
        step("reloaded")

    elseif phase == "reloaded" and clock > 1.5 then
        local start, box, floor = node(world, "main", "fx_start"), node(world, "main", "fx_box"), node(world, "main", "fx_floor")
        local scene = scene_node(world, "main")
        local boxes = box and #world:query({ iter_many = world:descendants(box:id()), with = { "collider/bb/shape" } }) or 0
        T("G8_after_a_reload_the_nodes_keep_their_components_and_one_box",
            start:has("player/spawner/point") and box:has("collider/bb") and floor:has("collider/mesh")
                and scene:has("fx/look") and boxes == 1,
            "boxes=" .. boxes)
        spawn_many()
        step("many")

    elseif (phase == "many" or phase == "busy") and #landed > 0 and waiting(world) == nil then
        local sum, least, most = all_landed()
        local seen = string.format("%d nodes over %d frames, %d to %d in each, %d writes", sum, #landed, least, most, writes)
        T("G9_" .. phase .. "_each_node_once", sum == 2000 and writes == 2000 and count(world, "fx/many") == 2000, seen)
        if phase == "many" then
            T("G9_many_twenty_at_most_in_a_frame", least >= 10 and most <= 20, seen)
        else
            T("G9_busy_ten_in_a_frame_with_no_time_left", least >= 10 and most <= 11, seen)
        end
        commands:entity(root(world, "many"):id()):despawn()
        step(phase == "many" and "between" or "between_reload")

    elseif phase == "between" and clock > 0.3 then
        spawn_many()
        step("busy")

    elseif phase == "between_reload" and clock > 0.3 then
        reloaded = {}
        spawn_many()
        step("reload_midway")

    elseif phase == "reload_midway" and (waiting(world) or 2000) < 1900 then
        -- Other bytes than G8's: the watcher skips what it has seen.
        write_file_bytes(MOD, MOD_SOURCE .. "\n-- reloaded midway\n")
        step("reloading_midway")

    elseif phase == "reloading_midway" and was_reloaded("gltf/mod_registry/init.lua") then
        reload_left = waiting(world) or 0
        step("reloaded_midway")

    elseif phase == "reloaded_midway" and clock > 0.3 and waiting(world) == nil then
        T("G10_the_reload_came_midway", reload_left > 100, reload_left .. " were left")
        T("G10_every_node_has_its_component", count(world, "fx/many") == 2000, count(world, "fx/many") .. " have it")
        T("G10_none_that_waited_is_done_twice", writes < 4000 - reload_left / 2, writes .. " writes, " .. reload_left .. " were left")
        commands:entity(root(world, "many"):id()):despawn()
        step("between_off")

    elseif phase == "between_off" and clock > 0.3 then
        write_file_bytes(MOD, MOD_SOURCE)
        spawn_many()
        step("off")

    elseif phase == "off" and (waiting(world) or 2000) < 1700 then
        T("G11_some_had_theirs", count(world, "fx/many") > 0, "none")
        commands:entity(root(world, "many"):id()):remove("gltf/mod_registry")
        step("offed")

    elseif phase == "offed" and clock > 0.5 then
        local below = world:descendants(root(world, "many"):id())
        local there = #world:query({ iter_many = below, with = { "GltfExtras" } })
        T("G11_taken_off_midway_the_nodes_stay_with_no_component", there == 2000 and count(world, "fx/many") == 0,
            there .. " nodes, " .. count(world, "fx/many") .. " have it")
        T("G11_none_waits", waiting(world) == nil, tostring(waiting(world)))
        commands:entity(root(world, "many"):id()):despawn()
        spawn_many()
        step("gone")

    elseif phase == "gone" and #landed > 5 then
        T("G12_some_still_wait", (waiting(world) or 0) > 0, "none")
        commands:entity(root(world, "many"):id()):despawn()
        step("went")

    elseif phase == "went" and clock > 0.5 then
        T("G12_despawned_midway_nothing_is_left", count(world, "fx/many") == 0 and count(world, "gltf/mod_registry/waiting") == 0,
            count(world, "fx/many") .. " have it")
        spawn_many()
        step("export")

    elseif phase == "export" and (waiting(world) or 2000) < 1700 then
        write_many("fx/more")
        step("exported")

    elseif phase == "exported" and count(world, "fx/more") == 2000 and waiting(world) == nil then
        T("G13_exported_again_midway_the_new_nodes_have_theirs", count(world, "fx/many") == 0,
            count(world, "fx/many") .. " of the old")
        commands:entity(root(world, "many"):id()):despawn()
        spawn_many()
        step("edit")

    elseif phase == "edit" and (waiting(world) or 2000) < 1700 then
        local row = world:query({ iter_many = { root(world, "many"):id() }, with = { "gltf/mod_registry/waiting" } })[1]
        local list = row:get("gltf/mod_registry/waiting").nodes
        commands:entity(list[#list]):insert({ GltfExtras = { value = '{"fx/more": {"i": 0}, "fx/other": {"k": 3}}' } })
        step("edited")

    elseif phase == "edited" and clock > 0.3 and waiting(world) == nil then
        T("G14_edited_midway_it_gets_the_new_key_and_the_others_theirs",
            count(world, "fx/more") == 2000 and count(world, "fx/other") == 1,
            count(world, "fx/more") .. " have it, " .. count(world, "fx/other") .. " the new key")
        clean()
        phase = "done"
        suite.finish("GltfModRegistrySuite")
    end

    if phase ~= "done" and clock > 15 then
        T("G0_reached_" .. phase, false, "stuck for 15 s")
        write_file_bytes(MOD, MOD_SOURCE)
        clean()
        phase = "done"
        suite.finish("GltfModRegistrySuite")
    end
end):in_set("zz/gltf_suite")
