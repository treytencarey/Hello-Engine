-- --host
-- `lod/range` on a client, headless: the `VisibilityRange` it writes on each mesh, read back.
-- Which meshes a camera draws is in test_lod_range_visible.lua.
--
-- Fixture: zz_lod_range.gltf through `gltf/mod_registry`. zz_prop holds two levels as siblings,
-- zz_prop_high { far = 6 } and zz_prop_low { near = 6, far = 40 }; zz_two_materials { far = 10,
-- fade = 2 } is one object of two materials, so two mesh entities; zz_outer { far = 20 } holds
-- zz_inner { near = 2, far = 8 }, each with a mesh of its own.
--
--   R1 every material's mesh of an object gets its range, `fade` past `far`
--   R2 the two levels of a set fade into each other between 6 and 7 m; `near = 0` has no fade in
--   R3 an object inside another keeps its own range; the outer one's mesh has the outer range
--   R4 a changed range rewrites every mesh of the object
--   R5 a mesh landing below a carrier after the component gets the range; a carrier that is itself
--      a mesh gets it on itself; a mesh landing with no carrier above it keeps a range another wrote
--   R6 a bad value (far under near + fade, or negative) leaves the meshes drawn at every distance,
--      and one made good again gets its range
--   R7 a hot reload of the mod leaves one range on each mesh, rewriting none
--   R8 the inner object's `lod/range` removed: its mesh takes the outer range; the outer's removed:
--      both meshes lose theirs, and the meshes stay
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local AssetServer = require("bevy::asset::AssetServer")
local Assets = require("bevy::asset::Assets")
local Mesh = require("bevy::mesh::Mesh")
local Cuboid = require("bevy::math::primitives::Cuboid")
local MessageReader = require("bevy::prelude").MessageReader
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("LodRangeSuite")
local T = suite.assert_test

local root, cube
app:add_systems(Startup, { World, Commands, ResMut[Assets[Mesh]] }, function(world, commands, meshes)
    Net.declare_ownership(world, commands)
    commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzlodrange" },
        ["core/net/sync"] = false,
    })
    cube = meshes:add(Cuboid.new(1, 1, 1))
end)

local rewrites = 0
app:add_systems(PostUpdate, { Query[{ changed = { "VisibilityRange" } }] }, function(changed)
    rewrites = rewrites + #changed:iter()
end):in_set("zz/lod_range_rewrites")

local reloads = 0
app:add_systems(Update, { MessageReader["core/hot_reload/file_changed"] }, function(changed)
    for _, event in ipairs(changed:read()) do
        if tostring(event.path):find("lod/range/client/init.lua", 1, true) then
            reloads = reloads + 1
        end
    end
end):in_set("zz/lod_range_reloads")

local function node(world, name)
    for _, e in ipairs(world:query({ iter_many = world:descendants(root), with = { "Name" }, optional = { "lod/range" } })) do
        if e:get("Name").name == name then return e end
    end
end

-- The mesh entities directly below a node: Bevy spawns one for each primitive.
local function meshes_of(world, id)
    local e = world:query({ iter_many = { id }, with = { "Children" } })[1]
    return world:query({ iter_many = e and e:get("Children") or {}, with = { "Mesh3d" }, optional = { "VisibilityRange" } })
end

local function ranges(world, id)
    local out = {}
    for _, m in ipairs(meshes_of(world, id)) do
        local r = m:get("VisibilityRange")
        out[#out + 1] = r and string.format("%g..%g/%g..%g", r.start_margin.start, r.start_margin["end"], r.end_margin.start, r.end_margin["end"]) or "none"
    end
    return out
end

-- Every mesh of the node reads `want`, and there is at least one.
local function all(world, name, want)
    local n = node(world, name)
    if n == nil then return false, name .. " not spawned" end
    local got = ranges(world, n:id())
    local ok = #got > 0
    for _, r in ipairs(got) do ok = ok and r == want end
    return ok, name .. ": " .. table.concat(got, ", ")
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end
-- Once `check` holds, or 5 s on, so a case that never gets there fails by its own name.
local function once(check) return function(world) return check(world) or t - mark > 5 end end

local late, bad, itself, other
-- Loaded once core has set up the library's paths, which it has not in Startup.
step(after(0.5), function(world, commands, assets)
    root = commands:spawn({
        SceneRoot = assets:load("modules/lod/range/tests/fixtures/zz_lod_range.gltf#Scene0"),
        ["gltf/mod_registry"] = {},
        Transform = {},
        ["core/net/sync"] = false,
    }):id()
end)
step(function(world) return node(world, "zz_inner") ~= nil and select(1, all(world, "zz_inner", "2..3/8..9")) end, function(world, commands)
    local ok, said = all(world, "zz_two_materials", "0..0/10..12")
    T("R1_every_material_mesh_gets_the_range", ok and #meshes_of(world, node(world, "zz_two_materials"):id()) == 2, said)
    local hi, said_hi = all(world, "zz_prop_high", "0..0/6..7")
    local lo, said_lo = all(world, "zz_prop_low", "6..7/40..41")
    T("R2_two_levels_fade_into_each_other", hi and lo, said_hi .. "; " .. said_lo)
    local outer, said_outer = all(world, "zz_outer", "0..0/20..21")
    local inner, said_inner = all(world, "zz_inner", "2..3/8..9")
    T("R3_an_inner_object_keeps_its_own_range", outer and inner, said_outer .. "; " .. said_inner)
    commands:entity(node(world, "zz_two_materials"):id()):insert({ ["lod/range"] = { far = 15, fade = 2 } })
    late = commands:spawn({ ["lod/range"] = { far = 5 }, Transform = {}, ["core/net/sync"] = false }):id()
    bad = commands:spawn({ ["lod/range"] = { near = 5, far = 3 }, Transform = {}, ["core/net/sync"] = false }):id()
    commands:spawn({ Mesh3d = cube, Transform = {}, ChildOf = bad })
end)
step(once(function(world) return select(1, all(world, "zz_two_materials", "0..0/15..17")) end), function(world, commands)
    local ok, said = all(world, "zz_two_materials", "0..0/15..17")
    T("R4_a_changed_range_rewrites_every_mesh", ok, said)
    commands:spawn({ Mesh3d = cube, Transform = {}, ChildOf = late })
    itself = commands:spawn({ ["lod/range"] = { far = 4 }, Mesh3d = cube, Transform = {}, ["core/net/sync"] = false }):id()
    other = commands:spawn({ Mesh3d = cube, Transform = {}, ["core/net/sync"] = false,
        VisibilityRange = { start_margin = { start = 0, ["end"] = 0 }, end_margin = { start = 9, ["end"] = 10 }, use_aabb = false } }):id()
end)
-- The two that get a range waited for; the bad one, which gets none, has had as long.
step(once(function(world)
    local own = world:query({ iter_many = { itself }, with = { "VisibilityRange" } })[1]
    local got = ranges(world, late)
    return own ~= nil and #got == 1 and got[1] ~= "none"
end), function(world, commands)
    local got = ranges(world, late)
    T("R5_a_mesh_landing_later_gets_the_range", #got == 1 and got[1] == "0..0/5..6", table.concat(got, ", "))
    local own = world:query({ iter_many = { itself }, with = { "Mesh3d" }, optional = { "VisibilityRange" } })[1]
    local r = own and own:get("VisibilityRange")
    T("R5_a_carrier_that_is_a_mesh_gets_it_on_itself", r ~= nil and r.end_margin.start == 4, r and tostring(r.end_margin.start) or "none")
    local o = world:query({ iter_many = { other }, with = { "Mesh3d" }, optional = { "VisibilityRange" } })[1]
    local orr = o and o:get("VisibilityRange")
    T("R5_a_mesh_with_no_carrier_keeps_a_range_another_wrote", orr ~= nil and orr.end_margin.start == 9, orr and tostring(orr.end_margin.start) or "none")
    local b = ranges(world, bad)
    T("R6_a_bad_value_leaves_its_meshes_drawn", #b == 1 and b[1] == "none", table.concat(b, ", "))
    commands:entity(bad):insert({ ["lod/range"] = { near = -1, far = 3 } })
end)
step(after(0.5), function(world, commands)
    local b = ranges(world, bad)
    T("R6_a_negative_value_leaves_its_meshes_drawn", #b == 1 and b[1] == "none", table.concat(b, ", "))
    commands:entity(bad):insert({ ["lod/range"] = { near = 1, far = 3 } })
end)
step(once(function(world) return ranges(world, bad)[1] == "1..2/3..4" end), function(world)
    local b = ranges(world, bad)
    T("R6_a_value_made_good_gets_its_range", #b == 1 and b[1] == "1..2/3..4", table.concat(b, ", "))
    rewrites = 0
    local path = "assets/modules/lod/range/client/init.lua"
    write_file_bytes(path, read_file_bytes(path))
end)
-- The watcher polls the file every 5 s.
step(function() return reloads > 0 end, function() mark = t end)
step(after(2), function(world, commands)
    local ok = true
    local said = {}
    for _, pair in ipairs({ { "zz_prop_high", "0..0/6..7" }, { "zz_prop_low", "6..7/40..41" },
        { "zz_two_materials", "0..0/15..17" }, { "zz_outer", "0..0/20..21" }, { "zz_inner", "2..3/8..9" } }) do
        local one, s = all(world, pair[1], pair[2])
        ok = ok and one
        said[#said + 1] = s
    end
    T("R7_a_reload_leaves_one_range_on_each_mesh", ok and rewrites == 0, rewrites .. " rewrites; " .. table.concat(said, "; "))
    commands:entity(node(world, "zz_inner"):id()):remove("lod/range")
end)
step(once(function(world) return select(1, all(world, "zz_inner", "0..0/20..21")) end), function(world, commands)
    local ok, said = all(world, "zz_inner", "0..0/20..21")
    T("R8_an_inner_range_removed_takes_the_outer_one", ok, said)
    commands:entity(node(world, "zz_outer"):id()):remove("lod/range")
end)
step(once(function(world)
    return ranges(world, node(world, "zz_outer"):id())[1] == "none" and ranges(world, node(world, "zz_inner"):id())[1] == "none"
end), function(world)
    local outer, inner = ranges(world, node(world, "zz_outer"):id()), ranges(world, node(world, "zz_inner"):id())
    T("R8_the_outer_range_removed_leaves_both_drawn", #outer == 1 and outer[1] == "none" and #inner == 1 and inner[1] == "none",
        table.concat(outer, ", ") .. "; " .. table.concat(inner, ", "))
end)

local done = false
app:add_systems(Update, { World, Commands, Res[AssetServer] }, function(world, commands, assets)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("LodRangeSuite")
    elseif s.ready(world) then
        s.act(world, commands, assets)
        at, mark = at + 1, t
    elseif t - mark > 30 then
        T("step_" .. at .. "_timed_out", false, "")
        done = true
        suite.finish("LodRangeSuite")
    end
end)
