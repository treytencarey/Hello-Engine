-- --host
-- `texture/mipmaps` on a client, headless: the levels it writes into each image, read back. That a
-- distant floor shimmers less is in test_texture_mipmaps_visible.lua; that a server makes none is in
-- test_texture_mipmaps_server.lua.
--
-- Fixture: zz_mipmaps.gltf, planes with embedded PNGs and no property on any of them: zz_floor
-- (scale 20) with a 64x64 black and white checkerboard of 8 pixel squares as colour and the same as
-- metallic-roughness data; zz_shared_a and zz_shared_b (scale 0.5) sharing one material and its
-- 32x32 texture; zz_small (scale 0.3) 16x16; zz_one one pixel; zz_wide (0.4 by 0.1) 64x16. Images
-- made in Lua for the rest.
--
--   M1 every texture gets its full chain: 64x64 seven levels and 21,844 bytes, 64x16 seven levels
--      and 5,468 bytes, with linear filtering between levels, 8 times anisotropy (the default) and
--      the glTF's own repeat
--   M2 the checkerboard's 4x4 level is one grey: 188 in colour (half in linear light), 128 in data
--   M3 each texture changes once, the shared one too, with all its levels, and each material using
--      it changes then too (Bevy draws a material with the texture it was prepared with until the
--      material changes), the floor's twice
--   M4 the floor's colour, then its data, then the others from the largest surface down
--   M5 one pixel is a full chain already: untouched
--   M6 a mesh landing later, its bounds later still, gets its texture's levels; an image changed back to one level (a file
--      reloaded) gets them again
--   M7 a compressed image, one of 16-bit floats, one in BGRA order, one with levels of its own, a
--      render target, a storage texture and one with no data are untouched; the one with no data,
--      which it found it can't use, is forgotten once removed
--   M8 a hot reload of the mod lands while a 2048x2048 texture is in hand: it ends with 12 right
--      levels, written once
--   M9 removed while a 1024x1024 texture is in hand: it keeps one level, the work stops and lets it
--      go; the carrier back, it is done, with the carrier's anisotropy; prints pixels a millisecond
--   M10 no run of the work system is long: under 40 ms, the units that can't be split being the
--      engine copying a texture's pixels into Lua and its levels back, each in a run of its own
--      (prints the longest run, and the longest frame)
--   M11 an image whose pixels change while it is in hand ends with the levels of its new pixels
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local AssetServer = require("bevy::asset::AssetServer")
local AssetEvent = require("bevy::asset::AssetEvent")
local Assets = require("bevy::asset::Assets")
local Image = require("bevy::image::Image")
local Mesh = require("bevy::mesh::Mesh")
local StandardMaterial = require("bevy::pbr::StandardMaterial")
local Cuboid = require("bevy::math::primitives::Cuboid")
local MessageReader = require("bevy::prelude").MessageReader
local Net = require("modules/core/net/shared/net.lua")
local Option = require("std::option::Option")

local suite = helpers.create_suite("TextureMipmapsSuite")
local T = suite.assert_test

local SCENE = "modules/texture/mipmaps/tests/fixtures/zz_mipmaps.gltf#Scene0"
local BOTH = "MAIN_WORLD|RENDER_WORLD"

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzmipmaps" },
        ["core/net/sync"] = false,
    })
end)

-- An image's asset id written out: a handle's own text differs with where it came from.
local function id_of(handle)
    local index = handle:id().Index
    return index and (index.index.index .. ":" .. index.index.generation) or tostring(handle)
end

-- Each image's changes, in order, with the level count it had when told; and materials changed.
local changes, order, material_changes = {}, {}, {}
app:add_systems(Update, {
    MessageReader[AssetEvent[Image]],
    MessageReader[AssetEvent[StandardMaterial]],
    ResMut[Assets[Image]],
}, function(image_events, material_events, images)
    for _, event in ipairs(image_events:read()) do
        if event.Modified then
            local handle = images:get_strong_handle(event.Modified.id)
            local key = handle and id_of(handle) or "?"
            local image = handle and images:get(handle)
            local list = changes[key] or {}
            changes[key] = list
            list[#list + 1] = image and image.texture_descriptor.mip_level_count or -1
            order[#order + 1] = key
        end
    end
    for _, event in ipairs(material_events:read()) do
        if event.Modified then
            local index = event.Modified.id.Index
            local key = index and (index.index.index .. ":" .. index.index.generation) or "?"
            material_changes[key] = (material_changes[key] or 0) + 1
        end
    end
end):in_set("zz/texture_mipmaps_changes")

local reloads = 0
app:add_systems(Update, { MessageReader["core/hot_reload/file_changed"] }, function(changed)
    for _, event in ipairs(changed:read()) do
        if tostring(event.path):find("texture/mipmaps/client/init.lua", 1, true) then reloads = reloads + 1 end
    end
end):in_set("zz/texture_mipmaps_reloads")

-- The longest frame, but for those in which the suite acted (it builds images in Lua) and the three
-- after, and those from writing the mod's file until 30 frames after its reload; and the longest run
-- of the mod's work system, timed between a system before it and one after (the steps, which build
-- large images in Lua, run before both).
local longest, quiet, started_at = 0, 0, false
local work_longest, work_began = 0, nil
app:add_systems(Last, { World }, function(world)
    quiet = quiet + 1
    if started_at and quiet > 3 and (world:delta_time() or 0) > longest then longest = world:delta_time() end
end):in_set("zz/texture_mipmaps_frames")
app:add_systems(Update, {}, function() work_began = os.clock() end)
    :in_set("zz/texture_mipmaps_work_begins"):before("texture/mipmaps/work"):after("texture/mipmaps/watch")
app:add_systems(Update, {}, function()
    if work_began ~= nil then work_longest = math.max(work_longest, os.clock() - work_began) end
    work_began = nil
end):in_set("zz/texture_mipmaps_work_ends"):after("texture/mipmaps/work")

local root, carrier
local m_handles = {}
-- The fixture's material of each node, by the name after the mesh's in its mesh entity's name.
local function textures(world, materials)
    local out = {}
    if root == nil then return out end
    for _, e in ipairs(world:query({ iter_many = world:descendants(root), with = { "Mesh3d", "Name", "MeshMaterial3d<StandardMaterial>" } })) do
        local name = e:get("Name").name:match("%.(.+)$")
        local handle = e:get("MeshMaterial3d<StandardMaterial>")
        local m = materials:get(handle)
        if name and m then
            out[name] = m
            m_handles[name] = handle
        end
    end
    return out
end

local function levels(images, handle)
    local image = handle and images:get(handle)
    return image and image.texture_descriptor.mip_level_count or -1
end

local function changed(handle) return changes[id_of(handle)] or {} end

-- Whether the mod has this image in hand, read from its resource.
local function in_hand(work, handle)
    local job = work and work:get().job
    return job ~= nil and job.handle == handle
end

-- A plain image made in Lua, of one level.
local function picture(images, w, h, byte, format)
    return images:add(Image.new({ width = w, height = h }, "2d", string.rep(string.char(byte, byte, byte, 255), w * h), format or "rgba8unorm-srgb", BOTH))
end

-- A plate textured with the image, `scale` metres across. A headless engine computes no bounds; a
-- glTF's meshes bring their own, and these get theirs at once, or with `unbounded` when the suite
-- gives them (as Bevy does on screen, once the mesh has loaded).
local BOUNDS = { center = { x = 0, y = 0, z = 0 }, half_extents = { x = 0.5, y = 0.005, z = 0.5 } }
local function spawn_textured(commands, meshes, materials, handle, scale, unbounded)
    local plate = {
        Mesh3d = meshes:add(Cuboid.new(1, 0.01, 1)),
        ["MeshMaterial3d<StandardMaterial>"] = materials:add({ base_color_texture = handle }),
        Transform = { translation = { x = 0, y = -5, z = 0 }, scale = { x = scale, y = 1, z = scale } },
        Visibility = "Inherited",
        ["core/net/sync"] = false,
    }
    if not unbounded then plate.Aabb = BOUNDS end
    return commands:spawn(plate):id()
end

local steps, at, t, mark = {}, 1, 0, 0
local function step(ready, act) steps[#steps + 1] = { ready = ready, act = act } end
local function after(seconds) return function() return t - mark > seconds end end

local tex, odd, late, big, pause
-- Each of the images the mod must leave alone, as the suite made it: its levels, pixels and sampler.
local odd_base = {}
local function snapshot(images, h)
    local image = images:get(h)
    local d = image.texture_descriptor
    return string.format("%d %s %s %s", d.mip_level_count, tostring(d.usage), image.data or "none", tostring(image.sampler))
end
local function all_done(world, images, materials)
    tex = textures(world, materials)
    local names = { "zz_floor", "zz_shared", "zz_small", "zz_wide" }
    for _, n in ipairs(names) do
        if tex[n] == nil or levels(images, tex[n].base_color_texture) < 2 then return false end
    end
    return levels(images, tex.zz_floor.metallic_roughness_texture) > 1
end

-- Loaded once core has set up the library's paths, which it has not in Startup. The images that
-- must stay as they are come first, so a look over the world has them to pass over.
step(after(0.5), function(world, commands, assets, images, meshes, materials)
    carrier = commands:spawn({ ["texture/mipmaps"] = {}, ["core/net/sync"] = false }):id()
    root = commands:spawn({ SceneRoot = assets:load(SCENE), Transform = {}, ["core/net/sync"] = false }):id()
    local compressed = images:add(Image.new({ width = 8, height = 8 }, "2d", string.rep("\0", 32), "bc1-rgba-unorm-srgb", BOTH))
    local floats = images:add(Image.new({ width = 4, height = 4 }, "2d", string.rep("\0", 128), "rgba16float", BOTH))
    local leveled = picture(images, 4, 4, 9)
    local own = images:get_mut(leveled)
    own.data = string.rep(string.char(9, 9, 9, 255), 21)
    own.texture_descriptor.mip_level_count = 3
    local target = images:add(Image.new_target_texture(64, 64, "rgba8unorm-srgb"))
    local storage = picture(images, 16, 16, 30, "rgba8unorm")
    images:get_mut(storage).texture_descriptor.usage = "COPY_DST|STORAGE_BINDING|TEXTURE_BINDING"
    local empty = images:add(Image.new_uninit({ width = 16, height = 16 }, "2d", "rgba8unorm-srgb", BOTH))
    local bgra = picture(images, 16, 16, 60, "bgra8unorm-srgb")
    -- Larger than the floor, so each is looked at before anything else is done.
    odd = { compressed = compressed, floats = floats, leveled = leveled, target = target, storage = storage, empty = empty, bgra = bgra }
    for name, h in pairs(odd) do odd_base[name] = snapshot(images, h) end
    for _, h in pairs(odd) do spawn_textured(commands, meshes, materials, h, 40) end
end)
step(function(world, commands, assets, images, meshes, materials) return all_done(world, images, materials) end,
function(world, commands, assets, images, meshes, materials)
    local floor, wide = images:get(tex.zz_floor.base_color_texture), images:get(tex.zz_wide.base_color_texture)
    local d = floor.sampler.Descriptor
    T("M1_every_texture_gets_its_full_chain",
        floor.texture_descriptor.mip_level_count == 7 and #floor.data == 21844
            and wide.texture_descriptor.mip_level_count == 7 and #wide.data == 5468
            and levels(images, tex.zz_shared.base_color_texture) == 6 and levels(images, tex.zz_small.base_color_texture) == 5
            and tostring(d.mipmap_filter) == "Linear" and tostring(d.min_filter) == "Linear"
            and d.anisotropy_clamp == 8 and tostring(d.address_mode_u) == "Repeat",
        string.format("floor %d levels %d bytes, wide %d levels %d bytes, shared %d, small %d; mip %s aniso %s u %s",
            floor.texture_descriptor.mip_level_count, #floor.data, wide.texture_descriptor.mip_level_count, #wide.data,
            levels(images, tex.zz_shared.base_color_texture), levels(images, tex.zz_small.base_color_texture),
            tostring(d.mipmap_filter), tostring(d.anisotropy_clamp), tostring(d.address_mode_u)))

    -- The 4x4 level begins after 64, 32, 16 and 8 squared pixels.
    local function grey(data)
        local at, said, ok = (4096 + 1024 + 256 + 64) * 4, {}, true
        for p = 0, 15 do
            local r, g, b, a = data:byte(at + 4 * p + 1, at + 4 * p + 4)
            said[#said + 1] = r
            ok = ok and r == g and g == b and a == 255
        end
        return ok, said
    end
    local ok_c, colour = grey(floor.data)
    local ok_d, data = grey(images:get(tex.zz_floor.metallic_roughness_texture).data)
    local function near(list, want)
        for _, v in ipairs(list) do if math.abs(v - want) > 1 then return false end end
        return true
    end
    T("M2_a_checkerboard_averages_to_the_right_grey", ok_c and ok_d and near(colour, 188) and near(data, 128),
        "colour " .. table.concat(colour, ",") .. "; data " .. table.concat(data, ","))
end)
-- An image is told changed the frame after its write.
step(after(0.5), function(world, commands, assets, images, meshes, materials)
    local once, said = true, {}
    for _, h in ipairs({ tex.zz_floor.base_color_texture, tex.zz_floor.metallic_roughness_texture,
        tex.zz_shared.base_color_texture, tex.zz_small.base_color_texture, tex.zz_wide.base_color_texture }) do
        local c = changed(h)
        once = once and #c == 1 and c[1] == levels(images, h)
        said[#said + 1] = "[" .. table.concat(c, ",") .. "]"
    end
    -- Each material changes once for each of its textures done, so it is drawn with them: the
    -- floor's twice, the one pixel one never, and no other.
    local want = { zz_floor = 2, zz_shared = 1, zz_small = 1, zz_wide = 1, zz_one = 0 }
    local total, painted = 0, {}
    for _, n in pairs(material_changes) do total = total + n end
    local right = total == 5
    for name, n in pairs(want) do
        local got = material_changes[id_of(m_handles[name])] or 0
        right = right and got == n
        painted[#painted + 1] = name .. " " .. got
    end
    local carriers = #world:query({ with = { "texture/mipmaps" } })
    T("M3_each_texture_changes_once_with_all_its_levels_and_its_materials_with_it",
        once and right and carriers == 1,
        string.format("levels when told %s; materials changed: %s, %d in all; %d entities carry the mod",
            table.concat(said, " "), table.concat(painted, ", "), total, carriers))

    local want = { tex.zz_floor.base_color_texture, tex.zz_floor.metallic_roughness_texture,
        tex.zz_shared.base_color_texture, tex.zz_small.base_color_texture, tex.zz_wide.base_color_texture }
    local names = { [id_of(want[1])] = "floor colour", [id_of(want[2])] = "floor data", [id_of(want[3])] = "shared",
        [id_of(want[4])] = "small", [id_of(want[5])] = "wide" }
    local got, in_order = {}, true
    for _, key in ipairs(order) do
        if names[key] then got[#got + 1] = names[key] end
    end
    for i, h in ipairs(want) do in_order = in_order and got[i] == names[id_of(h)] end
    T("M4_the_largest_surface_first_and_colour_first", in_order and #got == 5, table.concat(got, ", "))

    local one = tex.zz_one.base_color_texture
    T("M5_one_pixel_is_untouched", levels(images, one) == 1 and #changed(one) == 0 and #images:get(one).data == 4,
        string.format("%d levels, %d changes", levels(images, one), #changed(one)))
    late = picture(images, 32, 32, 77)
end)
-- Its mesh lands frames after the image, and its bounds frames after that.
local plate
step(after(0.2), function(world, commands, assets, images, meshes, materials)
    plate = spawn_textured(commands, meshes, materials, late, 1, true)
end)
step(after(0.3), function(world, commands, assets, images)
    commands:entity(plate):insert({ Aabb = BOUNDS })
end)
step(function(world, commands, assets, images) return levels(images, late) > 1 end,
function(world, commands, assets, images)
    T("M6_a_mesh_landing_later_gets_levels", levels(images, late) == 6 and #images:get(late).data == 4 * 1365, "")
end)
-- Once its material is marked too, so that the change below is told by the image's own edge alone.
step(function(world)
    local p = world:query({ iter_many = { plate }, with = { "MeshMaterial3d<StandardMaterial>" } })[1]
    local index = p and p:get("MeshMaterial3d<StandardMaterial>"):id().Index
    return index ~= nil and (material_changes[index.index.index .. ":" .. index.index.generation] or 0) > 0
end, function(world, commands, assets, images)
    -- As a file reloaded: one level again, of another size.
    local again = images:get_mut(late)
    again.texture_descriptor.size.width = 64
    again.texture_descriptor.size.height = 64
    again.texture_descriptor.mip_level_count = 1
    again.data = string.rep(string.char(20, 20, 20, 255), 64 * 64)
end)
step(function(world, commands, assets, images) return levels(images, late) > 1 end,
function(world, commands, assets, images, meshes, materials, work)
    T("M6_an_image_changed_to_one_level_gets_them_again", levels(images, late) == 7 and #images:get(late).data == 21844,
        string.format("%d levels, %d bytes", levels(images, late), #images:get(late).data))
    local said, ok = {}, true
    for name, h in pairs(odd) do
        local same = snapshot(images, h) == odd_base[name]
        ok = ok and same
        if not same then said[#said + 1] = name end
    end
    T("M7_other_images_are_untouched", ok, #said == 0 and "" or table.concat(said, ", ") .. " changed")
    -- The one with no data is the one it found it can't use; removed, it is forgotten.
    pause = { unusable = next(work:get().bad) ~= nil }
    images:remove(odd.empty)

    -- A 2048x2048 black and white checkerboard of 2x2 squares, every level of it known: seconds of
    -- paced work, longer than a reload takes to land (about 0.3 s).
    local rows = {}
    for y = 0, 2047 do
        local row = {}
        local base = ((y // 2) % 2 == 0)
        for x = 0, 1023 do row[#row + 1] = ((x % 2 == 0) == base) and "\0\0\0\255\0\0\0\255" or "\255\255\255\255\255\255\255\255" end
        rows[y + 1] = table.concat(row)
    end
    big = images:add(Image.new({ width = 2048, height = 2048 }, "2d", table.concat(rows), "rgba8unorm", BOTH))
    spawn_textured(commands, meshes, materials, big, 2)
end)
-- Rewritten once it is in hand.
step(function(world, commands, assets, images, meshes, materials, work) return in_hand(work, big) end,
function(world, commands, assets, images, meshes, materials, work)
    T("M7_an_image_it_cannot_use_is_forgotten_once_removed", pause.unusable and next(work:get().bad) == nil, "")
    T("M8_a_large_texture_is_paced_over_frames", levels(images, big) == 1, "")
    local path = "assets/modules/texture/mipmaps/client/init.lua"
    write_file_bytes(path, read_file_bytes(path))
end)
step(function() quiet = math.min(quiet, 0) return reloads > 0 end,
function(world, commands, assets, images, meshes, materials, work)
    quiet = -27
    T("M8_the_reload_lands_while_it_is_in_hand", levels(images, big) == 1 and in_hand(work, big),
        string.format("%d levels", levels(images, big)))
end)
-- Once its change has been told, the frame after the write.
step(function(world, commands, assets, images) return levels(images, big) > 1 and #changed(big) > 0 end,
function(world, commands, assets, images)
    local image = images:get(big)
    local data = image.data
    -- Level 1 (1024 wide) is the 2x2 squares one pixel each; level 2 is grey, 128 everywhere.
    local l1 = 2048 * 2048 * 4
    local l2 = l1 + 1024 * 1024 * 4
    local ok = image.texture_descriptor.mip_level_count == 12 and #data == 4 * 5592405
        and data:byte(l1 + 1) == 0 and data:byte(l1 + 5) == 255 and data:byte(l2 + 1) == 128 and data:byte(#data - 3) == 128
    T("M8_a_reload_in_the_middle_ends_with_right_levels_written_once", ok and #changed(big) == 1,
        string.format("%d levels, %d bytes, %d changes", image.texture_descriptor.mip_level_count, #data, #changed(big)))

    -- M9: a second large texture, the carrier taken while it is being worked on.
    pause.image = images:add(Image.new({ width = 1024, height = 1024 }, "2d", string.rep("\40\40\40\255", 1024 * 1024), "rgba8unorm-srgb", BOTH))
end)
step(after(0.1), function(world, commands, assets, images, meshes, materials)
    spawn_textured(commands, meshes, materials, pause.image, 3)
end)
step(function(world, commands, assets, images, meshes, materials, work) return in_hand(work, pause.image) end,
function(world, commands)
    commands:entity(carrier):remove("texture/mipmaps")
end)
step(after(1.5), function(world, commands, assets, images, meshes, materials, work)
    local gone = world:query({ with = { "texture/mipmaps" } })[1] == nil
    T("M9_removed_the_work_stops_lets_its_texture_go_and_made_levels_stay",
        gone and work == nil and levels(images, pause.image) == 1 and levels(images, big) == 12 and #changed(pause.image) == 0
            and #changed(big) == 1,
        string.format("in hand %d levels, done %d levels and %d changes, work %s", levels(images, pause.image), levels(images, big),
            #changed(big), work and "kept" or "gone"))
    commands:entity(carrier):insert({ ["texture/mipmaps"] = { anisotropy = 4 } })
    pause.started = t
end)
step(function(world, commands, assets, images) return levels(images, pause.image) > 1 end,
function(world, commands, assets, images)
    local image = images:get(pause.image)
    T("M9_the_carrier_back_it_is_done", image.texture_descriptor.mip_level_count == 11
        and image.sampler.Descriptor.anisotropy_clamp == 4 and image.data:byte(#image.data - 3) == 40, "")
    -- Its levels below the first: 349,525 pixels, made in the frames' slices of the budget.
    local seconds = t - pause.started
    print(string.format("[texture/mipmaps] 1024x1024 done in %.2f s paced, %.0f output pixels a millisecond of that; longest frame %.1f ms",
        seconds, 349525 / (seconds * 1000), longest * 1000))
    print(string.format("[texture/mipmaps] the work system's longest run %.1f ms", work_longest * 1000))
    T("M10_no_run_of_the_work_is_long", work_longest < 0.04, string.format("%.1f ms", work_longest * 1000))

    -- M11: a third, its pixels changed while it is in hand.
    pause.changing = images:add(Image.new({ width = 1024, height = 1024 }, "2d", string.rep("\60\60\60\255", 1024 * 1024), "rgba8unorm", BOTH))
end)
step(after(0.1), function(world, commands, assets, images, meshes, materials)
    spawn_textured(commands, meshes, materials, pause.changing, 3)
end)
step(function(world, commands, assets, images, meshes, materials, work) return in_hand(work, pause.changing) end,
function(world, commands, assets, images)
    images:get_mut(pause.changing).data = string.rep("\200\200\200\255", 1024 * 1024)
end)
step(function(world, commands, assets, images) return levels(images, pause.changing) > 1 end,
function(world, commands, assets, images)
    local data = images:get(pause.changing).data
    T("M11_an_image_changed_while_in_hand_ends_with_the_levels_of_its_new_pixels",
        levels(images, pause.changing) == 11 and data:byte(#data - 3) == 200, string.format("last level %d", data:byte(#data - 3)))
end)

local done = false
app:add_systems(Update, { World, Commands, Res[AssetServer], ResMut[Assets[Image]], ResMut[Assets[Mesh]], ResMut[Assets[StandardMaterial]],
    Option[Res["texture/mipmaps/work"]] },
    function(world, commands, assets, images, meshes, materials, work)
        t = t + world:delta_time()
        if done then return end
        local s = steps[at]
        if s == nil then
            done = true
            suite.finish("TextureMipmapsSuite")
        elseif s.ready(world, commands, assets, images, meshes, materials, work) then
            s.act(world, commands, assets, images, meshes, materials, work)
            at, mark, quiet, started_at = at + 1, t, 0, true
        elseif t - mark > 40 then
            T("step_" .. at .. "_timed_out", false, "")
            done = true
            suite.finish("TextureMipmapsSuite")
        end
    end):in_set("zz/texture_mipmaps_steps"):before("zz/texture_mipmaps_work_begins")
