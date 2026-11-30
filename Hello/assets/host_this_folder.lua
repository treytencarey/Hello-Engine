-- TEMPORARY, until this repository has its own example Gateway. The process entry for a local run:
-- it does what the engine's `core/main.lua` does, but spawns no Gateway. It hosts this folder as a
-- world and joins it, so nothing contacts a Gateway or the registry. The folder's own `world/boot`
-- runs in that world as usual, and the player works on these files directly.
--
-- From this folder, with an engine build:
--   hello --script host_this_folder.lua --host

require("modules/core/init.lua")
require("modules/core/root_setup.lua")

-- The world, and what puts a world on screen, as the engine's boot does: the compositor claim, the
-- active world, and history (which names the active world).
app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({
        ["core/world/instance"] = {
            mode = "server",
            scope_key = "github:treytencarey/hello-engine/Hello:main",
            asset_root = "",
        },
        ["core/script/owner"] = false,
        ["core/net/sync"] = false,
    })
    commands:spawn({ ["core/compositor/active"] = {}, WorldShared = {} })
    commands:spawn({ ["core/world/active"] = {}, WorldShared = {} })
    commands:spawn({ ["core/world/history"] = {}, ["core/script/owner"] = false, ["core/net/sync"] = false })
end)

-- Join once the hosted world is ready.
app:add_systems(Update, {
    Query[{ with = { "core/world/status" } }],
    Query[{ with = { "core/world/instance" } }],
    Commands,
}, function(statuses, pins, commands)
    local key = "github:treytencarey/hello-engine/Hello:main"
    for _, p in ipairs(pins:iter()) do
        if p:get("core/world/instance").mode == "client" then return end
    end
    for _, s in ipairs(statuses:iter()) do
        local row = s:get("core/world/status")
        if row.scope_key == key and row.mode == "server" and row.status == "ready" and row.port then
            local ip = (row.ports and row.ports.ip) or "127.0.0.1"
            commands:spawn({
                ["core/world/scope/home"] = { scope_key = key, home = "" },
                WorldShared = {},
                ["core/script/owner"] = false,
                ["core/net/sync"] = false,
            })
            commands:spawn({
                ["core/world/instance"] = {
                    mode = "client",
                    scope_key = key,
                    endpoint = ip .. ":" .. tostring(row.port),
                    ip = ip,
                    port = row.port,
                },
                ["core/script/owner"] = false,
                ["core/net/sync"] = false,
            })
            print("[HOST_THIS_FOLDER] joining " .. key .. " at " .. ip .. ":" .. tostring(row.port))
            return
        end
    end
end)
