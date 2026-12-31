-- --host (windowed: which meshes a camera draws, `ViewVisibility`, and pictures come only from a renderer)
-- `lod/auto` with a renderer: what each camera draws, what a ray cast answers, and pictures with
-- and without the mod. A picture is Bevy's screenshot, which reaches Lua only as the image's
-- debug text, so its bytes are read out of that text.
--
-- The prop is a bumpy ball made in Lua, 7,680 triangles, at the origin over a floor, lit from W4 on
-- by a point light that casts shadows (its shadow views count in `ViewVisibility`, so W1 and W2 run
-- before it). Cameras look along -Z at it.
--
--   W1 with a near and a far camera on, the original and a level are drawn in the same frame
--   W2 the near camera alone draws the original only; the far one alone a level only
--   W3 a mesh ray cast, seeing every mesh, answers the original, never a level
--   W4 at each level's distance the picture with the mod differs by little from the one without
--   W5 with both cameras on, the original and a level are drawn, shadows and all; prints how much
--      the near camera's picture changes with the far camera on (measured: not at all)
--   W6 W4 on a flat-shaded rock, 2,400 triangles each with its own three vertices and its face's
--      normal: at each level's distance its faceted look differs by little with the mod. Prints too
--      the share of the rock's own pixels that differ, a measurement: 5% and 11% (the smooth ball
--      0.2% to 1.5%), and as much with levels drawn 20 times too near, as simplifying a faceted look
--      changes a share of its facets at any size
--   W7 ranges added elsewhere, which give every range a new slot in the renderer's table, leave the
--      rock's coarsest level drawn: the picture after six more ranges differs by little from the one
--      before (in Level 0 such a level vanished, stools and desks among them); and in a second with
--      no range touched, no ranged mesh has its visibility marked changed. The mod has no system for
--      this: what W7 proves is core's `core/visibility_range`, which keeps every range's slot fresh
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Assets = require("bevy::asset::Assets")
local Mesh = require("bevy::mesh::Mesh")
local Cuboid = require("bevy::math::primitives::Cuboid")
local StandardMaterial = require("bevy::pbr::StandardMaterial")
local MeshRayCast = require("bevy::picking::prelude::MeshRayCast")
local Screenshot = require("bevy::render::view::window::screenshot::Screenshot")
local ScreenshotCaptured = require("bevy::render::view::window::screenshot::ScreenshotCaptured")
local On = require("bevy::ecs::prelude::On")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("LodAutoVisibleSuite")
local T = suite.assert_test

local W, H = 1280, 720
-- The far camera's corner while the near one fills the window: left out of every comparison.
local CORNER = 160

local carrier, prop, near_cam, far_cam, rock_mesh, rock_material
-- A range drawn only past 100 m on an entity of its own, spawned first: W7 adds more like it, and
-- their table, older than any level's, takes the first slots of the renderer's table.
local function far_range(commands, k)
    return commands:spawn({ Transform = {}, ["core/net/sync"] = false, VisibilityRange = {
        start_margin = { start = 100 + k, ["end"] = 101 + k }, end_margin = { start = 1000, ["end"] = 1001 }, use_aabb = false } })
end
app:add_systems(Startup, { World, Commands, ResMut[Assets[Mesh]], ResMut[Assets[StandardMaterial]] }, function(world, commands, meshes, materials)
    Net.declare_ownership(world, commands)
    far_range(commands, 0)
    commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzlodautovis" },
        ["core/net/sync"] = false,
    })
    -- A bumpy ball, 60 rings by 64 segments, with its own normals.
    local rings, segments = 60, 64
    local pos, nor, idx = {}, {}, {}
    for r = 0, rings do
        local th = math.pi * r / rings
        for s = 0, segments - 1 do
            local ph = 2 * math.pi * s / segments
            local x, y, z = math.sin(th) * math.cos(ph), math.cos(th), math.sin(th) * math.sin(ph)
            local rad = 1 + 0.04 * math.sin(6 * th) * math.cos(5 * ph)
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
    local ball = Mesh.new("TriangleList", "MAIN_WORLD|RENDER_WORLD")
    ball:insert_attribute(Mesh.ATTRIBUTE_POSITION, { Float32x3 = pos })
    ball:insert_attribute(Mesh.ATTRIBUTE_NORMAL, { Float32x3 = nor })
    ball:insert_indices({ U32 = idx })
    prop = commands:spawn({
        Mesh3d = meshes:add(ball),
        ["MeshMaterial3d<StandardMaterial>"] = materials:add({ base_color = { r = 0.8, g = 0.5, b = 0.3, a = 1 }, perceptual_roughness = 0.4 }),
        Transform = {},
        ["core/net/sync"] = false,
    }):id()
    commands:spawn({
        Mesh3d = meshes:add(Cuboid.new(40, 0.1, 400)),
        ["MeshMaterial3d<StandardMaterial>"] = materials:add({ base_color = { r = 0.9, g = 0.9, b = 0.9, a = 1 } }),
        Transform = { translation = { x = 0, y = -1.3, z = -150 } },
        ["core/net/sync"] = false,
    })
    -- W6's rock, 25 rings by 50 segments of bumps at three sizes, flat shaded.
    local function radius(th, ph)
        return 1 + 0.12 * math.sin(3 * th) * math.cos(2 * ph) + 0.06 * math.sin(7 * th + 1) * math.cos(5 * ph)
            + 0.03 * math.sin(13 * th) * math.cos(11 * ph)
    end
    local function corner(r, s, rr, ss)
        local th, ph = math.pi * r / rr, 2 * math.pi * s / ss
        local k = radius(th, ph)
        return { math.sin(th) * math.cos(ph) * k, math.cos(th) * k, math.sin(th) * math.sin(ph) * k }
    end
    local rpos, rnor, ridx = {}, {}, {}
    local function face(a, b, c)
        local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
        local wx, wy, wz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
        local nx, ny, nz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
        local len = math.sqrt(nx * nx + ny * ny + nz * nz)
        for _, p in ipairs({ a, b, c }) do
            rpos[#rpos + 1], rnor[#rnor + 1] = p, { nx / len, ny / len, nz / len }
            ridx[#ridx + 1] = #rpos - 1
        end
    end
    local rr, ss = 25, 50
    for r = 0, rr - 1 do
        for s = 0, ss - 1 do
            local a, b = corner(r, s, rr, ss), corner(r, s + 1, rr, ss)
            local c, d = corner(r + 1, s, rr, ss), corner(r + 1, s + 1, rr, ss)
            if r > 0 then face(a, b, c) end
            if r < rr - 1 then face(b, d, c) end
        end
    end
    local rock = Mesh.new("TriangleList", "MAIN_WORLD|RENDER_WORLD")
    rock:insert_attribute(Mesh.ATTRIBUTE_POSITION, { Float32x3 = rpos })
    rock:insert_attribute(Mesh.ATTRIBUTE_NORMAL, { Float32x3 = rnor })
    rock:insert_indices({ U32 = ridx })
    rock_mesh = meshes:add(rock)
    rock_material = materials:add({ base_color = { r = 0.55, g = 0.5, b = 0.45, a = 1 }, perceptual_roughness = 0.8 })
    near_cam = commands:spawn({ Camera3d = {}, Camera = { order = 0, is_active = true },
        Transform = { translation = { x = 0, y = 0.4, z = 3 } }, ["core/net/sync"] = false }):id()
    far_cam = commands:spawn({ Camera3d = {}, Camera = { order = 1, is_active = false },
        Transform = { translation = { x = 0, y = 0.4, z = 30 } }, ["core/net/sync"] = false }):id()
end)

-- The latest screenshot's bytes, as the text Bevy's debug print gives.
local shot, shots = nil, 0
app:add_observer(On[ScreenshotCaptured], {}, function(event)
    shot, shots = event.image, shots + 1
end)

-- Each byte of a screenshot's text, in order.
local function bytes(text)
    local from = text:find("data: Some%(%[")
    local to = text:find("%]%)", from)
    return text:sub(from + 12, to - 1):gmatch("%d+")
end

-- How two pictures differ, outside the far camera's corner: the share of pixels with a channel
-- more than `limit` (24) apart, and the mean difference.
local function compare(a, b, limit)
    limit = limit or 24
    local ia, ib = bytes(a), bytes(b)
    local differing, total, sum = 0, 0, 0
    for i = 0, W * H - 1 do
        local x, y = i % W, i // W
        local worst = 0
        for _ = 1, 3 do
            local d = math.abs(tonumber(ia()) - tonumber(ib()))
            sum = sum + d
            if d > worst then worst = d end
        end
        ia() ib()
        if not (x >= W - CORNER and y >= H - CORNER) then
            total = total + 1
            if worst > limit then differing = differing + 1 end
        end
    end
    return differing / total, sum / (3 * W * H)
end

local function viewport(full)
    if full then return nil end
    return { physical_position = { x = W - CORNER, y = H - CORNER }, physical_size = { x = CORNER, y = CORNER } }
end

local function levels(world)
    local p = world:query({ iter_many = { prop }, optional = { "Children", "VisibilityRange", "ViewVisibility" } })[1]
    local ls = world:query({ iter_many = p and p:get("Children") or {}, with = { "lod/auto/level", "VisibilityRange" }, optional = { "ViewVisibility" } })
    table.sort(ls, function(x, y) return x:get("lod/auto/level").index < y:get("lod/auto/level").index end)
    return ls, p
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end
-- Once `check` holds, or 5 s on, so a case that never gets there fails by its own name.
local function once(check) return function(...) return check(...) or t - mark > 5 end end

-- Where each level is drawn alone, fully faded in: just past its start and its fade.
local stands, fade = {}, 1
local with_mod = {}
local function place(commands, cam, z, active, full)
    commands:entity(cam):insert({
        Camera = { order = cam == near_cam and 0 or 1, is_active = active, viewport = viewport(full) },
        Transform = { translation = { x = 0, y = 0.4, z = z } },
    })
end
local function capture(commands)
    shot = nil
    commands:spawn({ Screenshot = Screenshot.primary_window(), ["core/net/sync"] = false })
end

step(after(0.5), function(world, commands)
    carrier = commands:spawn({ ["lod/auto"] = {}, ["core/net/sync"] = false }):id()
end)
step(function(world) return #levels(world) > 0 end, function(world, commands)
    local ls, p = levels(world)
    for j, l in ipairs(ls) do stands[j] = l:get("VisibilityRange").start_margin.start + fade + 0.05 end
    local pr = p:get("VisibilityRange")
    print(string.format("[lod/auto] %d levels; the original drawn to %s m; levels from %s m", #ls,
        pr and string.format("%.2f", pr.end_margin.start) or "every distance", table.concat(stands, ", ")))
    place(commands, far_cam, stands[1], true, false)
end)
step(once(function(world)
    local ls, p = levels(world)
    return p:get("ViewVisibility") == true and ls[1]:get("ViewVisibility") == true
end), function(world, commands)
    local ls, p = levels(world)
    T("W1_the_original_and_a_level_drawn_in_the_same_frame", p:get("ViewVisibility") == true and ls[1]:get("ViewVisibility") == true,
        string.format("original %s, level %s", tostring(p:get("ViewVisibility")), tostring(ls[1]:get("ViewVisibility"))))
    place(commands, far_cam, stands[1], false, false)
end)
step(once(function(world)
    local ls, p = levels(world)
    local near_only = p:get("ViewVisibility") == true
    for _, l in ipairs(ls) do near_only = near_only and l:get("ViewVisibility") ~= true end
    return near_only
end), function(world, commands)
    local ls, p = levels(world)
    local near_only = p:get("ViewVisibility") == true
    for _, l in ipairs(ls) do near_only = near_only and l:get("ViewVisibility") ~= true end
    T("W2_the_near_camera_alone_draws_the_original_only", near_only, "")
    place(commands, near_cam, 3, false, true)
    place(commands, far_cam, stands[1], true, true)
end)
step(once(function(world)
    local ls, p = levels(world)
    return p:get("ViewVisibility") ~= true and ls[1]:get("ViewVisibility") == true
end), function(world, commands)
    local ls, p = levels(world)
    T("W2_the_far_camera_alone_draws_a_level_only", p:get("ViewVisibility") ~= true and ls[1]:get("ViewVisibility") == true,
        string.format("original %s, level %s", tostring(p:get("ViewVisibility")), tostring(ls[1]:get("ViewVisibility"))))
end)
-- W3 runs in its own system, which takes MeshRayCast, while step 6 waits: rays seeing every mesh,
-- drawn or not, then those drawn.
local ray_said
app:add_systems(Update, { MeshRayCast }, function(ray_cast)
    if at ~= 6 or ray_said ~= nil then return end
    local hits = {}
    for _, mode in ipairs({ "Any", "Visible", "VisibleInView" }) do
        for _, hit in ipairs(ray_cast:cast_ray({ origin = { x = 0.1, y = 0.1, z = 10 }, direction = { x = 0, y = 0, z = -1 } }, { visibility = mode })) do
            hits[#hits + 1] = { mode = mode, entity = hit.entity }
        end
    end
    ray_said = hits
end):in_set("zz/lod_auto_rays")

step(function() return ray_said ~= nil end, function(world, commands)
    local ls = levels(world)
    local on_level, on_original = 0, 0
    for _, h in ipairs(ray_said) do
        if h.entity == prop then on_original = on_original + 1 end
        for _, l in ipairs(ls) do if h.entity == l:id() then on_level = on_level + 1 end end
    end
    T("W3_a_mesh_ray_cast_answers_the_original", on_original >= 2 and on_level == 0,
        string.format("%d hits on the original, %d on levels", on_original, on_level))
    -- The light comes after W2: a point light's shadow views count in `ViewVisibility` too.
    commands:spawn({
        PointLight = { intensity = 4000000, range = 60, shadows_enabled = true },
        Transform = { translation = { x = 2, y = 5, z = 3 } },
        ["core/net/sync"] = false,
    })
    place(commands, far_cam, stands[1], false, true)
    place(commands, near_cam, stands[1], true, true)
end)

-- W4: a picture at each level's distance, with the mod and then without it. The near camera stands
-- at the first level's distance and the mod is on. With `on_prop`, a third picture with the prop
-- hidden finds its pixels, and the share of them that differ is printed.
local function pictures(name, on_prop)
local differ, without_mod = {}, {}
for j = 1, 3 do
    step(after(1), function(world, commands)
        if stands[j] == nil then return end
        capture(commands)
    end)
    step(function() return stands[j] == nil or shot ~= nil end, function(world, commands)
        with_mod[j] = shot
        if stands[j + 1] then place(commands, near_cam, stands[j + 1], true, true) end
    end)
end
step(function() return true end, function(world, commands)
    commands:entity(carrier):remove("lod/auto")
    place(commands, near_cam, stands[1], true, true)
end)
for j = 1, 3 do
    step(after(1), function(world, commands)
        if stands[j] == nil then return end
        capture(commands)
    end)
    step(function() return stands[j] == nil or shot ~= nil end, function(world, commands)
        if stands[j] ~= nil then
            local share, mean = compare(with_mod[j], shot)
            differ[j], without_mod[j] = share, shot
            print(string.format("[lod/auto] %s level %d at %.2f m: %.3f%% of pixels differ, mean difference %.3f", name, j, stands[j], share * 100, mean))
            T(name .. "_level_" .. j .. "_at_its_distance_differs_by_little", share < 0.002 and mean < 0.5,
                string.format("%.3f%% of pixels differ, mean %.3f", share * 100, mean))
        end
        if stands[j + 1] then place(commands, near_cam, stands[j + 1], true, true) end
    end)
end
if on_prop then
    step(function() return true end, function(world, commands)
        commands:entity(prop):insert({ Visibility = "Hidden" })
        place(commands, near_cam, stands[1], true, true)
    end)
    for j = 1, 3 do
        step(after(1), function(world, commands)
            if stands[j] == nil then return end
            capture(commands)
        end)
        step(function() return stands[j] == nil or shot ~= nil end, function(world, commands)
            if stands[j] ~= nil then
                local covered = compare(with_mod[j], shot, 4)
                local share = differ[j] / covered
                print(string.format("[lod/auto] %s level %d at %.2f m: the prop covers %.3f%% of the window, %.2f%% of its pixels differ",
                    name, j, stands[j], covered * 100, share * 100))
            end
            if stands[j + 1] then place(commands, near_cam, stands[j + 1], true, true) end
        end)
    end
    step(function() return true end, function(world, commands)
        commands:entity(prop):insert({ Visibility = "Inherited" })
    end)
end
end
pictures("W4")

-- W5: the near camera at 3 m with the far one off, then on in its corner.
local alone
step(function() return true end, function(world, commands)
    commands:entity(carrier):insert({ ["lod/auto"] = {} })
end)
step(function(world) return #levels(world) > 0 end, function(world, commands)
    place(commands, near_cam, 3, true, true)
    place(commands, far_cam, stands[1], false, false)
end)
step(after(1), function(world, commands) capture(commands) end)
step(function() return shot ~= nil end, function(world, commands)
    alone = shot
    place(commands, far_cam, stands[1], true, false)
end)
step(once(function(world)
    local ls, p = levels(world)
    return p:get("ViewVisibility") == true and ls[1]:get("ViewVisibility") == true
end), function(world, commands)
    local ls, p = levels(world)
    T("W5_both_cameras_on_draw_the_original_and_a_level", p:get("ViewVisibility") == true and ls[1]:get("ViewVisibility") == true, "")
    capture(commands)
end)
step(function() return shot ~= nil end, function(world, commands)
    local share, mean = compare(alone, shot)
    -- A measurement, not a case: it is Bevy's, and nothing in the mod can change it. Even levels
    -- offset 5 cm from their originals left this picture the same: each camera's shadows come
    -- from what that camera draws.
    print(string.format("[lod/auto] shadows with two cameras: %.3f%% of pixels differ, mean difference %.3f", share * 100, mean))
end)

-- W6: the ball gone, the rock in its place, and W4 again.
step(function() return true end, function(world, commands)
    commands:entity(carrier):remove("lod/auto")
    commands:entity(prop):despawn()
    prop = commands:spawn({ Mesh3d = rock_mesh, ["MeshMaterial3d<StandardMaterial>"] = rock_material, Transform = {},
        ["core/net/sync"] = false }):id()
    place(commands, far_cam, 30, false, false)
end)
step(after(0.5), function(world, commands)
    commands:entity(carrier):insert({ ["lod/auto"] = {} })
end)
step(function(world) return #levels(world) > 0 end, function(world, commands)
    local ls = levels(world)
    for j in pairs(stands) do stands[j] = nil end
    for j, l in ipairs(ls) do stands[j] = l:get("VisibilityRange").start_margin.start + fade + 0.05 end
    print(string.format("[lod/auto] rock: %d levels, from %s m", #ls, table.concat(stands, ", ")))
    place(commands, near_cam, stands[1], true, true)
end)
pictures("W6", true)

-- W7: the rock's coarsest level alone, before and after six ranges are added elsewhere; then a
-- quiet second.
local before_ranges, background, touched_frames = nil, nil, 0
app:add_systems(Update, { Query[{ changed = { "ViewVisibility" }, with = { "VisibilityRange" } }] }, function(changed)
    if not changed:is_empty() then touched_frames = touched_frames + 1 end
end):in_set("zz/lod_auto_touched")
step(function() return true end, function(world, commands)
    commands:entity(carrier):insert({ ["lod/auto"] = {} })
end)
step(function(world) return #levels(world) > 0 end, function(world, commands)
    place(commands, near_cam, stands[#stands], true, true)
    commands:entity(prop):insert({ Visibility = "Hidden" })
end)
step(after(1), function(world, commands) capture(commands) end)
step(function() return shot ~= nil end, function(world, commands)
    background = shot
    commands:entity(prop):insert({ Visibility = "Inherited" })
end)
step(after(1), function(world, commands) capture(commands) end)
step(function() return shot ~= nil end, function(world, commands)
    before_ranges = shot
    for k = 1, 6 do far_range(commands, k) end
end)
step(after(0.5), function(world, commands) capture(commands) end)
step(function() return shot ~= nil end, function(world, commands)
    local share, mean = compare(before_ranges, shot)
    local before_cover, after_cover = compare(background, before_ranges, 4), compare(background, shot, 4)
    print(string.format("[lod/auto] W7: the rock covers %.3f%% of the window before, %.3f%% after; %.3f%% of pixels differ",
        before_cover * 100, after_cover * 100, share * 100))
    T("W7_ranges_added_elsewhere_leave_a_level_drawn", before_cover > 0.0005 and after_cover > 0.5 * before_cover and share < 0.002 and mean < 0.5,
        string.format("covers %.3f%% then %.3f%%; %.3f%% of pixels differ, mean %.3f", before_cover * 100, after_cover * 100, share * 100, mean))
    touched_frames = 0
end)
step(after(1), function(world, commands)
    T("W7_a_quiet_second_takes_no_mesh_into_the_renderer_again", touched_frames == 0, touched_frames .. " frames with a ranged mesh's visibility marked")
end)

local done = false
app:add_systems(Update, { World, Commands }, function(world, commands)
    t = t + world:delta_time()
    if done then return end
    local s = steps[at]
    if s == nil then
        done = true
        suite.finish("LodAutoVisibleSuite")
    elseif s.ready(world, commands) then
        s.act(world, commands)
        at, mark = at + 1, t
    elseif t - mark > 40 then
        T("step_" .. at .. "_timed_out", false, "")
        done = true
        suite.finish("LodAutoVisibleSuite")
    end
end)
