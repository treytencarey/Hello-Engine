-- --host
-- `lod/auto` on a client, headless: the levels it makes, read back as entities, handles, ranges
-- and triangle counts. What a camera draws, and a ray cast, are in test_lod_auto_visible.lua: a
-- headless world computes no visibility, and Bevy's mesh ray cast answers nothing in it.
--
-- Fixture: zz_lod_auto.gltf through `gltf/mod_registry`. zz_ball is a bumpy ball of two materials,
-- 736 triangles each, so two mesh assets; zz_prop_a, zz_prop_b and zz_prop_c are copies of it,
-- zz_big a copy at scale 2, zz_artist a copy under `lod/range = { far = 30 }`. zz_light is a cube
-- of 12 triangles, zz_skinned a skinned ball and zz_morph a ball with a morph target.
--
--   A1 the levels: each copy's mesh gets children marked `lod/auto/level`, fewer triangles each,
--      the original's range ends where the first begins, each begins where the one before ends,
--      the last never ends, each with the original's bounds; nothing of the mod's is on any object
--      or on an original; each level has a value of every attribute for every vertex it names
--   A2 made once: every copy uses the same level meshes, and zz_big's distances are twice the others'
--   A3 a copy landing later gets the same level meshes, with none made
--   A4 left alone: the light cube, the skinned and the morph ball, and the artist's copy, which keeps
--      `lod/range`'s range; `lod/range` arriving above a copy with levels takes them, and
--      leaving gives them back; a copy under `lod/range` from its spawn gets levels once it goes
--   A5 colliders built after the levels are the original's: `collider/mesh` shapes and
--      `collider/bb` boxes only under the original meshes
--   A11 a flat grid, whose levels are all exact, gets one level, the coarsest, from the start
--   A12 left alone too: a grid under `min_triangles` that could be simplified, a line list, and
--      a mesh with a `VisibilityRange` of another's, which keeps it, one written in the frame a
--      copy of a finished mesh lands too; and not left alone, a grid of 800 triangles on 16-bit
--      indices, counted from its index string as it is: between `min_triangles` and twice it
--   A13 a copy switched to another mesh loses the old levels and gets the new mesh's; that mesh,
--      whose copies have all gone, gets its levels made again
--   A14 a light mesh changed into a heavy one gets levels; a mesh changed while it is being made
--      gets levels of its new shape
--   A15 no frame of the mod's own is long (prints the longest)
--   A16 a flat-shaded box, every triangle its own vertices, normals and texture coordinates, gets
--      levels, and every corner of every level keeps the normal of a face its triangle lies in; one
--      textured face by face keeps each level's triangles on one face's texture; no level has a
--      triangle of no area, and each attribute of each level has a value for every vertex
--   A6 a changed material on an original is followed by its levels
--   A7 a changed mesh asset makes its levels again: one set on each copy, new meshes
--   A8 a mesh being made is drawn in full meanwhile, over many frames; a hot reload then leaves one
--      set on each copy
--   A9 the last copy gone takes the levels; a copy landing afterwards gets them made again
--   A10 `lod/auto` removed: no levels, and no range on any original but the artist's; back with
--      its own pixel, fractions and merge, the levels are made by them
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local AssetServer = require("bevy::asset::AssetServer")
local Assets = require("bevy::asset::Assets")
local Mesh = require("bevy::mesh::Mesh")
local StandardMaterial = require("bevy::pbr::StandardMaterial")
local MessageReader = require("bevy::prelude").MessageReader
local Option = require("std::option::Option")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("LodAutoSuite")
local T = suite.assert_test

local switches
local SCENE = "modules/lod/auto/tests/fixtures/zz_lod_auto.gltf#Scene0"
local PROPS = { "zz_prop_a", "zz_prop_b", "zz_prop_c", "zz_big" }

local carrier
app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzlodauto" },
        ["core/net/sync"] = false,
    })
end)

-- The longest frame of the mod's own: frames in which the suite acted (it builds a 45,000 triangle
-- mesh in Lua) and the three after are not counted, nor those from writing the mod's file until 30
-- frames after its reload.
local longest, longest_at, quiet = 0, 0, 0
local reloads = 0
app:add_systems(Update, { MessageReader["core/hot_reload/file_changed"] }, function(changed)
    for _, event in ipairs(changed:read()) do
        if tostring(event.path):find("lod/auto/client/init.lua", 1, true) then
            reloads = reloads + 1
            quiet = -27
        end
    end
end):in_set("zz/lod_auto_reloads")

-- The fixture's node of that name under `root`.
local function node(world, root, name)
    for _, e in ipairs(world:query({ iter_many = world:descendants(root), with = { "Name" } })) do
        if e:get("Name").name == name then return e end
    end
end

-- The mesh entities directly below a node: Bevy spawns one for each primitive.
local function originals(world, id)
    local e = world:query({ iter_many = { id }, with = { "Children" } })[1]
    return world:query({
        iter_many = e and e:get("Children") or {},
        with = { "Mesh3d" },
        without = { "lod/auto/level" },
        optional = { "VisibilityRange", "Children", "MeshMaterial3d<StandardMaterial>", "Aabb" },
    })
end

local function levels_of(world, m)
    return world:query({
        iter_many = m:get("Children") or {},
        with = { "lod/auto/level", "Mesh3d", "VisibilityRange" },
        optional = { "MeshMaterial3d<StandardMaterial>", "Aabb" },
    })
end

local function span(r)
    if r == nil then return "none" end
    local stop = r.end_margin.start >= 1e8 and "end" or string.format("%.2f", r.end_margin.start)
    return string.format("%.2f..%s", r.start_margin.start, stop)
end

local function aabb_text(a)
    return a and string.format("%.3f %.3f %.3f / %.3f %.3f %.3f", a.center.x, a.center.y, a.center.z,
        a.half_extents.x, a.half_extents.y, a.half_extents.z) or "none"
end
local function set_aabb(m) return aabb_text(m:get("Aabb")) end

local function triangles(meshes, handle)
    local copy = meshes:get(handle)
    local packed = copy and copy:indices()
    if packed == nil then return -1 end
    local name, s = next(packed)
    return #s // (name == "U16" and 2 or 4) // 3
end

-- A packed attribute or index string, as the engine answers it (`{ Float32x3 = s }`, `{ U32 = s }`),
-- as a list: a table of numbers a vertex, or a number an index.
local function unpacked(packed)
    local format, s = next(packed)
    local layout = ({ Float32x2 = { "<ff", 8 }, Float32x3 = { "<fff", 12 }, U16 = { "<I2", 2 }, U32 = { "<I4", 4 } })[format]
    local out = {}
    for pos = 1, #s, layout[2] do
        local v = { string.unpack(layout[1], s, pos) }
        v[#v] = nil
        out[#out + 1] = (format == "U16" or format == "U32") and v[1] or v
    end
    return out
end

-- Each original mesh of a node: its range, and its levels in order, with their meshes' names,
-- ranges and triangle counts.
local function sets(world, meshes, root, name)
    local n = node(world, root, name)
    if n == nil then return nil end
    local out = {}
    for _, m in ipairs(originals(world, n:id())) do
        local set = { mesh = m, range = m:get("VisibilityRange"), levels = {}, key = tostring(m:get("Mesh3d")) }
        for _, l in ipairs(levels_of(world, m)) do
            set.levels[#set.levels + 1] = {
                entity = l,
                index = l:get("lod/auto/level").index,
                handle = tostring(l:get("Mesh3d")),
                range = l:get("VisibilityRange"),
                triangles = triangles(meshes, l:get("Mesh3d")),
                bounded = l:has("Aabb") and set_aabb(m) == aabb_text(l:get("Aabb")),
            }
        end
        table.sort(set.levels, function(a, b) return a.index < b.index end)
        out[#out + 1] = set
    end
    return out
end

-- Whether every original of every named node has a full, well-ordered set; with what was seen.
local function well_formed(world, meshes, root, names)
    local said, ok = {}, true
    for _, name in ipairs(names) do
        local got = sets(world, meshes, root, name)
        if got == nil or #got == 0 then return false, name .. " not spawned" end
        for _, set in ipairs(got) do
            local parts = { span(set.range) }
            local good = #set.levels > 0 and set.range ~= nil and set.range.start_margin.start == 0
            local prev_end = set.range and set.range.end_margin.start
            local prev_tris = triangles(meshes, set.mesh:get("Mesh3d"))
            for j, l in ipairs(set.levels) do
                parts[#parts + 1] = string.format("%d:%s/%d", l.index, span(l.range), l.triangles)
                good = good and math.abs(l.range.start_margin.start - prev_end) < 1e-4
                    and l.triangles > 0 and l.triangles < prev_tris and l.bounded
                if j == #set.levels then good = good and l.range.end_margin.start >= 1e8 end
                prev_end, prev_tris = l.range.end_margin.start, l.triangles
            end
            ok = ok and good
            said[#said + 1] = name .. " " .. table.concat(parts, " ")
        end
    end
    return ok, table.concat(said, "; ")
end

-- The level meshes in use by the fixture's copies, by name, and how many copies use each.
local flat, flat_mesh
local function level_handles(world)
    local seen, n = {}, 0
    for _, l in ipairs(world:query({ with = { "lod/auto/level", "Mesh3d", "ChildOf" } })) do
        if l:get("ChildOf") == flat then goto next_level end
        local h = tostring(l:get("Mesh3d"))
        if seen[h] == nil then seen[h], n = 0, n + 1 end
        seen[h] = seen[h] + 1
        ::next_level::
    end
    return seen, n
end

local function count(world, filter) return #world:query(filter) end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end
-- Once `check` holds, or 10 s on, so a case that never gets there fails by its own name.
local function once(check) return function(...) return check(...) or t - mark > 10 end end
-- Whether the mod has the mesh of entity `id` in hand, read from its resource.
local function in_hand(world, work, id)
    local e = world:query({ iter_many = { id }, with = { "Mesh3d" } })[1]
    local job = work and work:get().job
    return e ~= nil and job ~= nil and job.key == tostring(e:get("Mesh3d"))
end
local function spawn_scene(commands, assets, x)
    return commands:spawn({
        SceneRoot = assets:load(SCENE),
        ["gltf/mod_registry"] = {},
        Transform = { translation = { x = x or 0, y = 0, z = 0 } },
        ["core/net/sync"] = false,
    }):id()
end

local root, root2, first_handles, first_count, before_change, painted
step(after(0.5), function(world, commands, assets, meshes, materials)
    carrier = commands:spawn({ ["lod/auto"] = {}, ["core/net/sync"] = false }):id()
    root = spawn_scene(commands, assets)
    -- A flat grid of 32 by 32 squares, 2,048 triangles: every level of it is exact.
    local pos, idx = {}, {}
    for j = 0, 32 do for i = 0, 32 do pos[#pos + 1] = { i / 8, 0, j / 8 } end end
    for j = 0, 31 do
        for i = 0, 31 do
            local a = j * 33 + i
            for _, v in ipairs({ a, a + 33, a + 1, a + 1, a + 33, a + 34 }) do idx[#idx + 1] = v end
        end
    end
    local mesh = Mesh.new("TriangleList", "MAIN_WORLD|RENDER_WORLD")
    mesh:insert_attribute(Mesh.ATTRIBUTE_POSITION, { Float32x3 = pos })
    mesh:insert_indices({ U32 = idx })
    flat_mesh = meshes:add(mesh)
    flat = commands:spawn({
        Mesh3d = flat_mesh,
        ["MeshMaterial3d<StandardMaterial>"] = materials:add({}),
        Transform = { translation = { x = 0, y = -3, z = 0 } },
        ["core/net/sync"] = false,
    }):id()
end)
step(function(world, commands, assets, meshes)
    -- The scene's props and the flat grid, each a mesh waiting its turn, all with levels.
    local f = world:query({ iter_many = { flat }, optional = { "Children" } })[1]
    return node(world, root, "zz_big") ~= nil and select(1, well_formed(world, meshes, root, PROPS))
        and f ~= nil and #levels_of(world, f) > 0
end, function(world, commands, assets, meshes)
    local ok, said = well_formed(world, meshes, root, PROPS)
    T("A1_each_copy_gets_levels_in_order", ok, said)
    -- Nothing of the mod's on an object or an original: only levels and the carrier carry it.
    local marked = 0
    marked = marked + #world:query({ iter_many = world:descendants(root), with = { "lod/auto" } })
    for _, e in ipairs(world:query({ iter_many = world:descendants(root), with = { "lod/auto/level" }, optional = { "Name", "ChildOf" } })) do
        if e:has("Name") or not e:has("ChildOf") then marked = marked + 1 end
    end
    local on_originals = 0
    for _, name in ipairs(PROPS) do
        for _, m in ipairs(originals(world, node(world, root, name):id())) do
            if m:has("lod/auto/level") or m:has("lod/auto") then on_originals = on_originals + 1 end
        end
    end
    T("A1_nothing_marked_on_any_object", marked == 0 and on_originals == 0,
        string.format("%d objects and %d originals marked", marked, on_originals))
    -- Each level of each prop has a value of every attribute for every vertex its triangles name.
    local whole, short = 0, 0
    for _, name in ipairs(PROPS) do
        for _, m in ipairs(originals(world, node(world, root, name):id())) do
            for _, l in ipairs(levels_of(world, m)) do
                local level = meshes:get(l:get("Mesh3d"))
                local count = #unpacked(level:attribute(Mesh.ATTRIBUTE_POSITION))
                local top = -1
                for _, i in ipairs(unpacked(level:indices())) do top = math.max(top, i) end
                local normals = level:attribute(Mesh.ATTRIBUTE_NORMAL)
                if top < count and (normals == nil or #unpacked(normals) == count) then whole = whole + 1 else short = short + 1 end
            end
        end
    end
    T("A1_each_level_has_every_attribute_for_every_vertex_it_names", whole > 0 and short == 0,
        string.format("%d levels whole, %d short", whole, short))

    -- Made once: each primitive's level meshes are shared by every copy.
    local by_key = {}
    local shared = true
    for _, name in ipairs(PROPS) do
        for _, set in ipairs(sets(world, meshes, root, name)) do
            local names = {}
            for _, l in ipairs(set.levels) do names[#names + 1] = l.handle end
            local sig = table.concat(names, "|")
            if by_key[set.key] == nil then by_key[set.key] = sig elseif by_key[set.key] ~= sig then shared = false end
        end
    end
    local seen, n = level_handles(world)
    first_handles, first_count = seen, n
    local levels_a = #sets(world, meshes, root, "zz_prop_a")[1].levels + #sets(world, meshes, root, "zz_prop_a")[2].levels
    T("A2_every_copy_uses_the_same_level_meshes", shared and n == levels_a,
        string.format("%d level meshes for %d levels of one copy", n, levels_a))
    local a, big = sets(world, meshes, root, "zz_prop_a")[1], sets(world, meshes, root, "zz_big")[1]
    local doubled = #a.levels == #big.levels and math.abs(big.range.end_margin.start - 2 * a.range.end_margin.start) < 1e-3
    for j = 1, math.min(#a.levels, #big.levels) do
        doubled = doubled and math.abs(big.levels[j].range.start_margin.start - 2 * a.levels[j].range.start_margin.start) < 1e-3
    end
    T("A2_a_copy_at_scale_2_switches_twice_as_far", doubled,
        string.format("%s against %s", span(big.range), span(a.range)))

    -- Left alone.
    local function bare(name)
        local n = node(world, root, name)
        local ms = originals(world, n:id())
        local ok = #ms > 0
        for _, m in ipairs(ms) do ok = ok and #levels_of(world, m) == 0 and not m:has("VisibilityRange") end
        return ok
    end
    T("A4_a_light_mesh_is_left_alone", bare("zz_light"), "")
    T("A4_a_skinned_mesh_is_left_alone", bare("zz_skinned"), "")
    T("A4_a_mesh_with_morph_targets_is_left_alone", bare("zz_morph"), "")
    local artist = sets(world, meshes, root, "zz_artist")
    local artist_ok = #artist == 2
    for _, set in ipairs(artist) do artist_ok = artist_ok and #set.levels == 0 and span(set.range) == "0.00..30.00" end
    T("A4_a_mesh_under_lod_range_keeps_the_artists_range", artist_ok,
        artist[1] and span(artist[1].range) or "none")

    local f = world:query({ iter_many = { flat }, optional = { "Children", "VisibilityRange" } })[1]
    local fl = levels_of(world, f)
    local fr = f:get("VisibilityRange")
    T("A11_a_flat_grid_gets_one_level_from_the_start", #fl == 1 and triangles(meshes, fl[1]:get("Mesh3d")) <= 205
        and fr ~= nil and fr.end_margin.start < 1e-6 and fl[1]:get("VisibilityRange").start_margin.start < 1e-6,
        string.format("%d levels, %s; %s", #fl, fl[1] and triangles(meshes, fl[1]:get("Mesh3d")) .. " triangles" or "",
        span(fr) .. " " .. (fl[1] and span(fl[1]:get("VisibilityRange")) or "")))

    root2 = spawn_scene(commands, assets, 20)
end)
step(function(world, commands, assets, meshes)
    return node(world, root2, "zz_big") ~= nil and select(1, well_formed(world, meshes, root2, PROPS))
end, function(world, commands, assets, meshes)
    local seen, n = level_handles(world)
    local same = n == first_count
    for h in pairs(seen) do same = same and first_handles[h] ~= nil end
    T("A3_a_copy_landing_later_gets_the_same_level_meshes", same,
        string.format("%d level meshes, %d before", n, first_count))
    commands:entity(node(world, root, "zz_prop_a"):id()):insert({ ["collider/mesh"] = {} })
    commands:entity(node(world, root, "zz_prop_c"):id()):insert({ ["collider/bb"] = {} })
    commands:entity(node(world, root2, "zz_prop_c"):id()):insert({ ["lod/range"] = { far = 25 } })
end)
-- Once both colliders are built and zz_prop_c's levels are gone.
step(once(function(world, commands, assets, meshes)
    local c = sets(world, meshes, root2, "zz_prop_c")
    return #c == 2 and #c[1].levels == 0 and #c[2].levels == 0
        and count(world, { with = { "collider/mesh/shape" } }) > 0 and count(world, { with = { "collider/bb/shape" } }) > 0
end), function(world, commands, assets, meshes, materials)
    local function under(shapes)
        local originals_n, levels_n = 0, 0
        for _, s in ipairs(shapes) do
            local parent = world:query({ iter_many = { s:get("ChildOf") }, optional = { "lod/auto/level" } })[1]
            if parent and parent:has("lod/auto/level") then levels_n = levels_n + 1 else originals_n = originals_n + 1 end
        end
        return originals_n, levels_n
    end
    local mo, ml = under(world:query({ with = { "collider/mesh/shape", "ChildOf" } }))
    T("A5_a_collider_built_after_the_levels_is_the_originals", mo == 2 and ml == 0,
        string.format("%d shapes under originals, %d under levels", mo, ml))
    local bo, bl = under(world:query({ with = { "collider/bb/shape", "ChildOf" } }))
    T("A5_a_box_collider_built_after_the_levels_is_the_originals", bo == 2 and bl == 0,
        string.format("%d boxes under originals, %d under levels", bo, bl))
    local c = sets(world, meshes, root2, "zz_prop_c")
    local taken = #c == 2
    for _, set in ipairs(c) do taken = taken and #set.levels == 0 and span(set.range) == "0.00..25.00" end
    T("A4_lod_range_arriving_takes_the_levels", taken, c[1] and (#c[1].levels .. " levels, " .. span(c[1].range)) or "none")
    commands:entity(node(world, root2, "zz_prop_c"):id()):remove("lod/range")
    painted = materials:add({ base_color = { r = 0, g = 1, b = 0, a = 1 } })
    commands:entity(originals(world, node(world, root, "zz_prop_b"):id())[1]:id()):insert({ ["MeshMaterial3d<StandardMaterial>"] = painted })
end)
step(once(function(world, commands, assets, meshes)
    local ls = levels_of(world, originals(world, node(world, root, "zz_prop_b"):id())[1])
    return #ls > 0 and tostring(ls[1]:get("MeshMaterial3d<StandardMaterial>")) == tostring(painted)
        and select(1, well_formed(world, meshes, root2, { "zz_prop_c" }))
end), function(world, commands, assets, meshes)
    local m = originals(world, node(world, root, "zz_prop_b"):id())[1]
    local ok = true
    local ls = levels_of(world, m)
    for _, l in ipairs(ls) do ok = ok and tostring(l:get("MeshMaterial3d<StandardMaterial>")) == tostring(painted) end
    T("A6_a_changed_material_is_followed_by_the_levels", ok and #ls > 0, #ls .. " levels")
    local back, said = well_formed(world, meshes, root2, { "zz_prop_c" })
    T("A4_lod_range_leaving_gives_the_levels_back", back, said)
    commands:entity(node(world, root2, "zz_artist"):id()):remove("lod/range")
end)
step(once(function(world, commands, assets, meshes) return select(1, well_formed(world, meshes, root2, { "zz_artist" })) end),
function(world, commands, assets, meshes)
    local ok, said = well_formed(world, meshes, root2, { "zz_artist" })
    T("A4_a_copy_under_lod_range_from_its_spawn_gets_levels_once_it_goes", ok, said)
    -- The top half's asset, changed in place: every copy's levels are made again.
    local top = originals(world, node(world, root, "zz_prop_a"):id())[1]
    before_change = { key = tostring(top:get("Mesh3d")), handles = {} }
    for _, l in ipairs(levels_of(world, top)) do before_change.handles[tostring(l:get("Mesh3d"))] = true end
    local mesh = meshes:get_mut(top:get("Mesh3d"))
    local pos = unpacked(mesh:attribute(Mesh.ATTRIBUTE_POSITION))
    for _, p in ipairs(pos) do p[1], p[2], p[3] = p[1] * 1.1, p[2] * 1.1, p[3] * 1.1 end
    mesh:insert_attribute(Mesh.ATTRIBUTE_POSITION, { Float32x3 = pos })
end)
step(function(world, commands, assets, meshes)
    -- Waits for new meshes on the changed half of every copy.
    for _, r in ipairs({ root, root2 }) do
        for _, name in ipairs(PROPS) do
            local set = sets(world, meshes, r, name)[1]
            if set == nil or #set.levels == 0 or before_change.handles[set.levels[1].handle] then return false end
        end
    end
    return true
end, function(world, commands, assets, meshes)
    local ok1, said1 = well_formed(world, meshes, root, PROPS)
    local ok2, said2 = well_formed(world, meshes, root2, PROPS)
    -- one set: no copy holds more levels than the first copy does
    local n = #sets(world, meshes, root, "zz_prop_a")[1].levels
    local one = true
    for _, r in ipairs({ root, root2 }) do
        for _, name in ipairs(PROPS) do one = one and #sets(world, meshes, r, name)[1].levels == n end
    end
    T("A7_a_changed_mesh_asset_makes_its_levels_again", ok1 and ok2 and one, said1 .. " / " .. said2)
    -- Where each level of each half of zz_prop_b begins, by its index, with the carrier's defaults.
    switches = {}
    for _, set in ipairs(sets(world, meshes, root, "zz_prop_b")) do
        switches[set.key] = {}
        for _, l in ipairs(set.levels) do switches[set.key][l.index] = l.range.start_margin.start end
    end
    commands:entity(carrier):remove("lod/auto")
end)
-- The originals of both scenes that still hold a range.
local function ranged_originals(world)
    local ranged = 0
    for _, r in ipairs({ root, root2 }) do
        for _, name in ipairs({ "zz_prop_a", "zz_prop_b", "zz_prop_c", "zz_big", "zz_light", "zz_skinned", "zz_morph" }) do
            for _, m in ipairs(originals(world, node(world, r, name):id())) do
                if m:has("VisibilityRange") then ranged = ranged + 1 end
            end
        end
    end
    return ranged
end
step(once(function(world) return count(world, { with = { "lod/auto/level" } }) == 0 and ranged_originals(world) == 0 end),
function(world, commands, assets, meshes)
    local levels = count(world, { with = { "lod/auto/level" } })
    local ranged = ranged_originals(world)
    local artist = sets(world, meshes, root, "zz_artist")
    T("A10_removed_takes_every_level_and_range", levels == 0 and ranged == 0 and span(artist[1].range) == "0.00..30.00",
        string.format("%d levels, %d originals with a range, artist %s", levels, ranged, span(artist[1].range)))
    commands:entity(carrier):insert({ ["lod/auto"] = { pixel = 0.002, fractions = { 0.5, 0.25 }, merge = 2 } })
end)
-- With a pixel twice the size every switch is half as far; with two fractions there are two levels
-- at most; and with `merge = 2` the first is kept only where the second begins over twice as far.
step(once(function(world, commands, assets, meshes) return select(1, well_formed(world, meshes, root, { "zz_prop_b" })) end),
function(world, commands, assets, meshes)
    local ok, said = true, {}
    for _, set in ipairs(sets(world, meshes, root, "zz_prop_b")) do
        local was = switches[set.key] or {}
        local want = {}
        if was[1] and was[2] and was[2] > 2 * was[1] then want[#want + 1] = 1 end
        want[#want + 1] = 2
        local got = {}
        for _, l in ipairs(set.levels) do
            got[#got + 1] = string.format("%d at %.2f m (was %.2f m)", l.index, l.range.start_margin.start, was[l.index] or -1)
            ok = ok and was[l.index] ~= nil and math.abs(l.range.start_margin.start - was[l.index] / 2) < 1e-3 * was[l.index]
        end
        ok = ok and #set.levels == #want
        for i, index in ipairs(want) do ok = ok and set.levels[i] ~= nil and set.levels[i].index == index end
        said[#said + 1] = table.concat(got, ", ")
    end
    T("A10_a_carrier_with_its_own_values_makes_levels_by_them", ok and #said == 2, table.concat(said, "; "))
    commands:entity(carrier):insert({ ["lod/auto"] = {} })
end)
-- A reload in the middle of a job: a 45,000 triangle ball, made in Lua, takes seconds of paced work.
local heavy
step(function(world, commands, assets, meshes)
    return select(1, well_formed(world, meshes, root, PROPS)) and select(1, well_formed(world, meshes, root2, PROPS))
end, function(world, commands, assets, meshes, materials)
    local rings, segments = 150, 151
    local pos, nor, idx = {}, {}, {}
    for r = 0, rings do
        local th = math.pi * r / rings
        for s = 0, segments - 1 do
            local ph = 2 * math.pi * s / segments
            local x, y, z = math.sin(th) * math.cos(ph), math.cos(th), math.sin(th) * math.sin(ph)
            local rad = 1 + 0.05 * math.sin(7 * th) * math.cos(5 * ph)
            pos[#pos + 1] = { x * rad, y * rad, z * rad }
            nor[#nor + 1] = { x, y, z }
        end
    end
    for r = 0, rings - 1 do
        for s = 0, segments - 1 do
            local a, b = r * segments + s, r * segments + (s + 1) % segments
            local c, d = a + segments, b + segments
            if r > 0 then idx[#idx + 1], idx[#idx + 2], idx[#idx + 3] = a, b, c end
            if r < rings - 1 then idx[#idx + 1], idx[#idx + 2], idx[#idx + 3] = b, d, c end
        end
    end
    local mesh = Mesh.new("TriangleList", "MAIN_WORLD|RENDER_WORLD")
    mesh:insert_attribute(Mesh.ATTRIBUTE_POSITION, { Float32x3 = pos })
    mesh:insert_attribute(Mesh.ATTRIBUTE_NORMAL, { Float32x3 = nor })
    -- 22,801 vertices: 16-bit indices, as many a glTF has.
    mesh:insert_indices({ U16 = idx })
    heavy = commands:spawn({
        Mesh3d = meshes:add(mesh),
        ["MeshMaterial3d<StandardMaterial>"] = materials:add({}),
        Transform = { translation = { x = 0, y = 5, z = 0 } },
        ["core/net/sync"] = false,
    }):id()
end)
-- Once it is past its reading, a part a frame, and being simplified.
step(once(function(world, commands, assets, meshes, materials, work)
    return in_hand(world, work, heavy) and work:get().job.phase == "simplify"
end), function(world)
    local h = world:query({ iter_many = { heavy }, optional = { "Children", "VisibilityRange" } })[1]
    T("A8_a_mesh_being_made_is_drawn_in_full_over_many_frames", h ~= nil and #levels_of(world, h) == 0
        and not h:has("VisibilityRange"), "")
    local path = "assets/modules/lod/auto/client/init.lua"
    write_file_bytes(path, read_file_bytes(path))
end)
step(function() quiet = math.min(quiet, 0) return reloads > 0 end, function() quiet = -27 end)
local function heavy_levels(world)
    local h = world:query({ iter_many = { heavy }, optional = { "Children", "VisibilityRange" } })[1]
    return h and levels_of(world, h) or {}, h
end
step(function(world, commands, assets, meshes)
    return #heavy_levels(world) > 0 and select(1, well_formed(world, meshes, root, PROPS))
        and select(1, well_formed(world, meshes, root2, PROPS))
end, function(world, commands, assets, meshes)
    local a = sets(world, meshes, root, "zz_prop_a")
    local one = true
    for _, r in ipairs({ root, root2 }) do
        for _, name in ipairs(PROPS) do
            for i, set in ipairs(sets(world, meshes, r, name)) do one = one and #set.levels == #a[i].levels end
        end
    end
    local hl, h = heavy_levels(world)
    local _, handles = level_handles(world)
    local want = #a[1].levels + #a[2].levels + #hl
    T("A8_a_reload_while_making_leaves_one_set_on_each_copy", one and handles == want and h:has("VisibilityRange"),
        string.format("%d level meshes for %d levels (%d, %d and the heavy one's %d)", handles, want, #a[1].levels, #a[2].levels, #hl))
    commands:entity(heavy):despawn()
    commands:entity(flat):despawn()
    commands:entity(root):despawn()
    commands:entity(root2):despawn()
end)
step(once(function(world) return count(world, { with = { "lod/auto/level" } }) == 0 end), function(world, commands, assets)
    T("A9_the_last_copy_gone_takes_the_levels", count(world, { with = { "lod/auto/level" } }) == 0, "")
    root = spawn_scene(commands, assets)
end)
step(function(world, commands, assets, meshes)
    return node(world, root, "zz_big") ~= nil and select(1, well_formed(world, meshes, root, PROPS))
end, function(world, commands, assets, meshes)
    local ok, said = well_formed(world, meshes, root, PROPS)
    T("A9_a_copy_landing_afterwards_gets_levels_made_again", ok, said)
end)

-- Meshes made in Lua, each with a material of its own.
local function grid_mesh(n)
    local pos, idx = {}, {}
    for j = 0, n do for i = 0, n do pos[#pos + 1] = { i / n, 0, j / n } end end
    for j = 0, n - 1 do
        for i = 0, n - 1 do
            local a = j * (n + 1) + i
            for _, v in ipairs({ a, a + n + 1, a + 1, a + 1, a + n + 1, a + n + 2 }) do idx[#idx + 1] = v end
        end
    end
    return pos, idx
end
local function ball_mesh(rings, segments, size)
    local pos, idx = {}, {}
    for r = 0, rings do
        local th = math.pi * r / rings
        for s = 0, segments - 1 do
            local ph = 2 * math.pi * s / segments
            local rad = size * (1 + 0.05 * math.sin(7 * th) * math.cos(5 * ph))
            pos[#pos + 1] = { math.sin(th) * math.cos(ph) * rad, math.cos(th) * rad, math.sin(th) * math.sin(ph) * rad }
        end
    end
    for r = 0, rings - 1 do
        for s = 0, segments - 1 do
            local a, b = r * segments + s, r * segments + (s + 1) % segments
            local c, d = a + segments, b + segments
            if r > 0 then idx[#idx + 1], idx[#idx + 2], idx[#idx + 3] = a, b, c end
            if r < rings - 1 then idx[#idx + 1], idx[#idx + 2], idx[#idx + 3] = b, d, c end
        end
    end
    return pos, idx
end
local function make(meshes, topology, pos, idx)
    local mesh = Mesh.new(topology, "MAIN_WORLD|RENDER_WORLD")
    mesh:insert_attribute(Mesh.ATTRIBUTE_POSITION, { Float32x3 = pos })
    mesh:insert_indices({ U32 = idx })
    return meshes:add(mesh)
end
local function entity(world, id)
    return world:query({ iter_many = { id }, optional = { "Children", "VisibilityRange", "Mesh3d" } })[1]
end

-- Another mod writing its own range on a mesh as it lands, ahead of lod/auto's work that frame.
app:add_systems(Update, {
    Query[{
        added = { "Mesh3d" },
        with = { "zz/lod_auto_ranged_on_landing" },
    }],
    Commands,
}, function(landed, commands)
    for _, m in ipairs(landed:iter()) do
        commands:entity(m:id()):insert({
            VisibilityRange = { start_margin = { start = 0, ["end"] = 0 }, end_margin = { start = 9, ["end"] = 10 }, use_aabb = false },
        })
    end
end):in_set("zz/lod_auto_ranged_on_landing"):before("lod/auto/work")

local small, small_mesh, lines, foreign, ranged_late, short16, switched, moving, moving_mesh
step(after(0.2), function(world, commands, assets, meshes, materials)
    local function spawn(handle, extra)
        local c = { Mesh3d = handle, ["MeshMaterial3d<StandardMaterial>"] = materials:add({}), Transform = {}, ["core/net/sync"] = false }
        for k, v in pairs(extra or {}) do c[k] = v end
        return commands:spawn(c):id()
    end
    small_mesh = make(meshes, "TriangleList", grid_mesh(8))
    small = spawn(small_mesh)
    -- Lines on a grid's own indices: read as triangles, a mesh the simplifier would collapse.
    lines = spawn(make(meshes, "LineList", grid_mesh(32)))
    local pos16, idx16 = grid_mesh(20)
    local mesh16 = Mesh.new("TriangleList", "MAIN_WORLD|RENDER_WORLD")
    mesh16:insert_attribute(Mesh.ATTRIBUTE_POSITION, { Float32x3 = pos16 })
    mesh16:insert_indices({ U16 = idx16 })
    short16 = spawn(meshes:add(mesh16))
    foreign = spawn(make(meshes, "TriangleList", grid_mesh(32)))
    commands:entity(foreign):insert({
        VisibilityRange = { start_margin = { start = 0, ["end"] = 0 }, end_margin = { start = 10, ["end"] = 11 }, use_aabb = false },
    })
    -- A copy of a finished mesh, given another's range in the frame it lands.
    ranged_late = spawn(originals(world, node(world, root, "zz_prop_a"):id())[1]:get("Mesh3d"), { ["zz/lod_auto_ranged_on_landing"] = {} })
    -- The flat grid's only copy went with A8's end; a copy of the ball switches to its mesh.
    local c = originals(world, node(world, root, "zz_prop_c"):id())[1]
    switched = c:id()
    commands:entity(switched):insert({ Mesh3d = flat_mesh })
end)
step(function(world)
    local s = entity(world, switched)
    return s ~= nil and #levels_of(world, s) == 1
end, function(world, commands, assets, meshes)
    local function bare(id)
        local e = entity(world, id)
        return e ~= nil and #levels_of(world, e) == 0, e
    end
    local small_ok = bare(small)
    T("A12_a_grid_under_min_triangles_is_left_alone", small_ok and not entity(world, small):has("VisibilityRange"), "")
    T("A12_a_line_list_is_left_alone", (bare(lines)) and not entity(world, lines):has("VisibilityRange"), "")
    local s = entity(world, switched)
    local ls = levels_of(world, s)
    T("A13_a_switched_copy_gets_the_new_meshs_levels_made_again", #ls == 1 and triangles(meshes, ls[1]:get("Mesh3d")) <= 205,
        string.format("%d levels, %d triangles", #ls, ls[1] and triangles(meshes, ls[1]:get("Mesh3d")) or 0))
    -- The small grid made heavy, in place.
    local mesh = meshes:get_mut(small_mesh)
    local pos, idx = grid_mesh(32)
    mesh:insert_attribute(Mesh.ATTRIBUTE_POSITION, { Float32x3 = pos })
    mesh:insert_indices({ U32 = idx })
end)
step(once(function(world) local e = entity(world, small) return e ~= nil and #levels_of(world, e) > 0 end), function(world, commands, assets, meshes, materials)
    local e = entity(world, small)
    T("A14_a_light_mesh_made_heavy_gets_levels", e ~= nil and #levels_of(world, e) > 0, e and (#levels_of(world, e) .. " levels") or "gone")
    moving_mesh = make(meshes, "TriangleList", ball_mesh(150, 151, 1))
    moving = commands:spawn({ Mesh3d = moving_mesh, ["MeshMaterial3d<StandardMaterial>"] = materials:add({}),
        Transform = { translation = { x = 0, y = 8, z = 0 } }, ["core/net/sync"] = false }):id()
end)
-- Once it is past its reading, so the change is not simply read.
step(once(function(world, commands, assets, meshes, materials, work)
    return in_hand(world, work, moving) and work:get().job.phase == "simplify"
end), function(world, commands, assets, meshes)
    local e = entity(world, moving)
    T("A14_the_change_lands_while_the_mesh_is_being_made", e ~= nil and #levels_of(world, e) == 0, "")
    local mesh = meshes:get_mut(moving_mesh)
    local pos = ball_mesh(150, 151, 2)
    mesh:insert_attribute(Mesh.ATTRIBUTE_POSITION, { Float32x3 = pos })
end)
step(function(world)
    local e, g = entity(world, moving), entity(world, short16)
    return e ~= nil and #levels_of(world, e) > 0 and g ~= nil and #levels_of(world, g) > 0
end, function(world, commands, assets, meshes)
    T("A12_a_grid_of_800_triangles_on_16_bit_indices_gets_levels", #levels_of(world, entity(world, short16)) > 0, "")
    -- The coarsest level's farthest corner: about 2 m for the new shape, 1 m for the old.
    local ls = levels_of(world, entity(world, moving))
    local level = meshes:get(ls[#ls]:get("Mesh3d"))
    local pos = unpacked(level:attribute(Mesh.ATTRIBUTE_POSITION))
    local far = 0
    for _, p in ipairs(pos) do far = math.max(far, math.sqrt(p[1] * p[1] + p[2] * p[2] + p[3] * p[3])) end
    T("A14_a_mesh_changed_while_being_made_gets_levels_of_its_new_shape", far > 1.8, string.format("farthest corner %.2f m", far))
    print(string.format("[lod/auto] longest frame %.1f ms, at step %d", longest * 1000, longest_at))
    -- Checked last, when every other mesh waiting has had its turn.
    local f = entity(world, foreign)
    T("A12_a_range_of_another_is_kept_and_its_mesh_left_alone", f ~= nil and #levels_of(world, f) == 0
        and span(f:get("VisibilityRange")) == "0.00..10.00", f and span(f:get("VisibilityRange")) or "gone")
    local r = entity(world, ranged_late)
    T("A12_a_range_another_writes_as_a_copy_lands_is_kept", r ~= nil and #levels_of(world, r) == 0
        and span(r:get("VisibilityRange")) == "0.00..9.00", r and (#levels_of(world, r) .. " levels, " .. span(r:get("VisibilityRange"))) or "gone")
    T("A15_no_frame_of_the_mods_own_is_long", longest < 0.2, string.format("%.1f ms at step %d", longest * 1000, longest_at))
end)

-- A16: a box from -1 to 1, each face a 10 by 10 grid, flat shaded: each triangle has its own three
-- vertices, with its face's normal, and texture coordinates from its place, so every edge is a hard
-- edge and none a texture seam; `by_face` gives each face a stretch of its own, a texture seam
-- along every edge of the box.
local function flat_box(n, by_face)
    local pos, nrm, uv, idx = {}, {}, {}, {}
    for face, f in ipairs({ { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }) do
        local u = f[1] ~= 0 and { 0, 1, 0 } or { 1, 0, 0 }
        local w = { f[2] * u[3] - f[3] * u[2], f[3] * u[1] - f[1] * u[3], f[1] * u[2] - f[2] * u[1] }
        for j = 0, n - 1 do
            for i = 0, n - 1 do
                for _, c in ipairs({ { i, j }, { i + 1, j }, { i + 1, j + 1 }, { i, j }, { i + 1, j + 1 }, { i, j + 1 } }) do
                    local a, b = -1 + 2 * c[1] / n, -1 + 2 * c[2] / n
                    local p = { f[1] + a * u[1] + b * w[1], f[2] + a * u[2] + b * w[2], f[3] + a * u[3] + b * w[3] }
                    local t = by_face and { 4 * face + 1 + a, b } or { p[1] + p[3], p[2] - p[3] }
                    pos[#pos + 1], nrm[#nrm + 1], uv[#uv + 1] = p, { f[1], f[2], f[3] }, t
                    idx[#idx + 1] = #pos - 1
                end
            end
        end
    end
    return pos, nrm, uv, idx
end

local box, tiled
step(after(0.1), function(world, commands, assets, meshes, materials)
    local function spawn(by_face, x)
        local pos, nrm, uv, idx = flat_box(10, by_face)
        local mesh = Mesh.new("TriangleList", "MAIN_WORLD|RENDER_WORLD")
        mesh:insert_attribute(Mesh.ATTRIBUTE_POSITION, { Float32x3 = pos })
        mesh:insert_attribute(Mesh.ATTRIBUTE_NORMAL, { Float32x3 = nrm })
        mesh:insert_attribute(Mesh.ATTRIBUTE_UV_0, { Float32x2 = uv })
        mesh:insert_indices({ U32 = idx })
        return commands:spawn({ Mesh3d = meshes:add(mesh), ["MeshMaterial3d<StandardMaterial>"] = materials:add({}),
            Transform = { translation = { x = x, y = -8, z = 0 } }, ["core/net/sync"] = false }):id()
    end
    box, tiled = spawn(false, 0), spawn(true, 4)
end)
step(function(world)
    local e, f = entity(world, box), entity(world, tiled)
    return e ~= nil and #levels_of(world, e) > 0 and f ~= nil and #levels_of(world, f) > 0
end, function(world, commands, assets, meshes)
    -- Each triangle of each level of the tiled box on one face's stretch of the texture.
    local off, said = 0, {}
    for _, l in ipairs(levels_of(world, entity(world, tiled))) do
        local level = meshes:get(l:get("Mesh3d"))
        local uv = unpacked(level:attribute(Mesh.ATTRIBUTE_UV_0))
        local idx = unpacked(level:indices())
        local count = #unpacked(level:attribute(Mesh.ATTRIBUTE_POSITION))
        if #uv ~= count or #unpacked(level:attribute(Mesh.ATTRIBUTE_NORMAL)) ~= count then off = off + 1000 end
        said[#said + 1] = tostring(#idx // 3)
        for i = 1, #idx, 3 do
            local face = math.floor(uv[idx[i] + 1][1] / 4)
            for k = 1, 2 do
                if math.floor(uv[idx[i + k] + 1][1] / 4) ~= face then off = off + 1 end
            end
        end
    end
    T("A16_a_box_textured_face_by_face_keeps_each_triangle_on_one_face", #said >= 1 and off == 0,
        string.format("levels of %s triangles, %d corners on another face's texture", table.concat(said, "/"), off))
    local ls = levels_of(world, entity(world, box))
    local wrong, tris, said = 0, 0, {}
    for _, l in ipairs(ls) do
        local level = meshes:get(l:get("Mesh3d"))
        local pos = unpacked(level:attribute(Mesh.ATTRIBUTE_POSITION))
        local nrm = unpacked(level:attribute(Mesh.ATTRIBUTE_NORMAL))
        local idx = unpacked(level:indices())
        if #nrm ~= #pos then wrong = wrong + 1000 end
        said[#said + 1] = tostring(#idx // 3)
        for i = 1, #idx, 3 do
            local a, b, c = pos[idx[i] + 1], pos[idx[i + 1] + 1], pos[idx[i + 2] + 1]
            local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
            local wx, wy, wz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
            local nx, ny, nz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
            local len = math.sqrt(nx * nx + ny * ny + nz * nz)
            tris = tris + 1
            -- A triangle of no area has no face for its corners to keep.
            if len < 1e-9 then wrong = wrong + 3 end
            for k = 0, 2 do
                local m = nrm[idx[i + k] + 1]
                if (nx * m[1] + ny * m[2] + nz * m[3]) / len < 0.9999 then wrong = wrong + 1 end
            end
        end
    end
    T("A16_a_flat_shaded_box_gets_levels_that_keep_its_hard_edges", #ls >= 1 and tris <= 600 * #ls / 2 and wrong == 0,
        string.format("levels of %s triangles (from 1200), %d corners with another face's normal", table.concat(said, "/"), wrong))
end)

app:add_systems(Last, { World }, function(world)
    quiet = quiet + 1
    if at > 1 and quiet > 3 and (world:delta_time() or 0) > longest then longest, longest_at = world:delta_time(), at end
end):in_set("zz/lod_auto_frames")

local done = false
app:add_systems(Update, { World, Commands, Res[AssetServer], ResMut[Assets[Mesh]], ResMut[Assets[StandardMaterial]],
    Option[Res["lod/auto/work"]] },
    function(world, commands, assets, meshes, materials, work)
        t = t + world:delta_time()
        if done then return end
        local s = steps[at]
        if s == nil then
            done = true
            suite.finish("LodAutoSuite")
        elseif s.ready(world, commands, assets, meshes, materials, work) then
            s.act(world, commands, assets, meshes, materials, work)
            at, mark, quiet = at + 1, t, 0
        elseif t - mark > 40 then
            T("step_" .. at .. "_timed_out", false, "")
            done = true
            suite.finish("LodAutoSuite")
        end
    end)
