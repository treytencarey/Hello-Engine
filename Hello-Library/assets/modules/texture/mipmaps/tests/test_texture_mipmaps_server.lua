-- --host
-- `texture/mipmaps` on a server, headless: a server has no renderer, so the mod, a client half only,
-- makes no levels there.
--
--   S1 the fixture's textures, loaded on the server with the component in the world, keep one level
--      each, and none of them is changed
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local AssetServer = require("bevy::asset::AssetServer")
local AssetEvent = require("bevy::asset::AssetEvent")
local Assets = require("bevy::asset::Assets")
local Image = require("bevy::image::Image")
local StandardMaterial = require("bevy::pbr::StandardMaterial")
local MessageReader = require("bevy::prelude").MessageReader

local suite = helpers.create_suite("TextureMipmapsServerSuite")
local T = suite.assert_test

app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
end)

local changed = 0
app:add_systems(Update, { MessageReader[AssetEvent[Image]] }, function(events)
    for _, event in ipairs(events:read()) do
        if event.Modified then changed = changed + 1 end
    end
end):in_set("zz/texture_mipmaps_server_changes")

local t, root, done = 0, nil, false
app:add_systems(Update, {
    World, Commands, Res[AssetServer], Res[Assets[Image]], Res[Assets[StandardMaterial]],
}, function(world, commands, assets, images, materials)
    t = t + world:delta_time()
    if done then return end
    -- Loaded once core has set up the library's paths, which it has not in Startup.
    if root == nil and t > 0.5 then
        commands:spawn({ ["texture/mipmaps"] = {}, ["core/net/sync"] = false })
        root = commands:spawn({
            SceneRoot = assets:load("modules/texture/mipmaps/tests/fixtures/zz_mipmaps.gltf#Scene0"),
            Transform = {},
            ["core/net/sync"] = false,
        }):id()
    elseif root ~= nil and t > 4 then
        done = true
        local textures, one = 0, 0
        for _, e in ipairs(world:query({ iter_many = world:descendants(root), with = { "MeshMaterial3d<StandardMaterial>" } })) do
            local image = images:get(materials:get(e:get("MeshMaterial3d<StandardMaterial>")).base_color_texture)
            if image ~= nil then
                textures = textures + 1
                if image.texture_descriptor.mip_level_count == 1 then one = one + 1 end
            end
        end
        T("S1_a_server_makes_no_levels", textures == 6 and one == textures and changed == 0,
            string.format("%d of %d textures with one level, %d changed", one, textures, changed))
        suite.finish("TextureMipmapsServerSuite")
    end
end)
