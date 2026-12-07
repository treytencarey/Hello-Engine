-- The server half of the "GitHub" panel: what the owner asks of this world's server, on a slot only
-- the owner writes, and the answer, which only the owner hears. A portal it opens is the world's, and
-- everyone sees it, and it starts 3 m ahead of the owner: `portal` gives the owner it to place,
-- `drop_portal` stands it there, placed. It builds no UI.
--
-- git/panel = {}
--
-- git/panel/request = {
--     op = "portal" | "drop_portal",
--     target_sk = <the scope key of the world the portal leads to>,
-- }
--
-- git/panel/response = {
--     op = <the op answered>,
--     scope = <the target asked for>,
--     status = "opened" | "failed",
--     message = <why, when failed>,
-- }

local Quat = require("bevy::math::Quat")

-- `git/panel` is on the player, which everyone sees: the slot and its answer reach the owner alone.
app:add_systems(First, {
    Query[{
        added = { "git/panel" },
        with = { "core/net/sync" },
    }],
    Commands,
}, function(carriers, commands)
    for _, e in ipairs(carriers:iter()) do
        if type(e:get("core/net/sync")) == "table" then
            commands:entity(e:id()):entry("core/net/sync"):and_modify(function(sync)
                sync["git/panel/request"] = { authority = "client", target = "owner" }
                sync["git/panel/response"] = { authority = "server", target = "owner" }
            end)
        end
    end
end):in_set("git/panel/server")

-- `git/panel` taken off an entity that stays: the sync this half added goes. A despawned carrier has
-- no row in `synced`.
app:add_systems(First, {
    Query[{ removed = { "git/panel" } }],
    Query[{ with = { "core/net/sync" } }],
    Commands,
}, function(removed, synced, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do
        gone[#gone + 1] = e:id()
    end
    for _, e in ipairs(synced:iter_many(gone)) do
        if type(e:get("core/net/sync")) == "table" then
            commands:entity(e:id()):entry("core/net/sync"):and_modify(function(sync)
                sync["git/panel/request"] = nil
                sync["git/panel/response"] = nil
            end)
        end
    end
end):in_set("git/panel/server")

-- The ask is the owner's word: only the target is taken from it, and only a string of bounded length
-- naming another world than this one. Root canonicalizes the target when a client's view observes
-- it, so a target root refuses ends as a locked portal with root's reason. The cap counts the portals
-- the owner holds here, and those this run opened. The answer stands until the owner takes its ask
-- back, and then goes. An ask the standing answer already answers (its op and target) is not
-- answered again: a reload of this file runs the system over every standing ask.
app:add_systems(Update, {
    Query[{
        changed = { "git/panel/request" },
        with = { "git/panel", "core/net/owner" },
        without = { "WorldMirror", "core/net/peer/mirror" },
        optional = { "git/panel/response", "Transform", "camera" },
    }],
    -- A return end has its portal's owner, and is not another portal of theirs.
    Query[{ with = { "scope/portal", "core/net/owner" }, without = { "scope/portal/return" } }],
    Query[{
        with = { "core/world/status", "WorldShared" },
        without = { "WorldMirror" },
    }],
    Commands,
}, function(asking, portals, rows, commands)
    local me = rows:iter()[1]
    local mine = me and me:get("core/world/status").scope_key
    local held = {}
    for _, p in ipairs(portals:iter()) do
        local owner = p:get("core/net/owner")
        held[owner] = (held[owner] or 0) + 1
    end
    for _, e in ipairs(asking:iter()) do
        local ask = e:get("git/panel/request")
        local said = e:has("git/panel/response") and e:get("git/panel/response") or {}
        local owner = e:get("core/net/owner")
        local op = type(ask) == "table" and ask.op or nil
        if op == nil then
            if said.op ~= nil then
                commands:entity(e:id()):insert({ ["git/panel/response"] = {} })
            end
        elseif (op == "portal" or op == "drop_portal") and not (said.op == op and said.scope == ask.target_sk) then
            local target = ask.target_sk
            local named = type(target) == "string" and target ~= "" and #target <= 512
            local why = (not named and "not a scope key")
                or (target == mine and "this world's own scope")
                or ((held[owner] or 0) >= 8 and "8 portals already")
                or nil
            if why ~= nil then
                commands:entity(e:id()):insert({
                    ["git/panel/response"] = {
                        op = op,
                        scope = named and target or nil,
                        status = "failed",
                        message = why,
                    },
                })
                print(string.format("[GIT/PANEL] %s's portal refused: %s", tostring(owner), why))
            else
                held[owner] = (held[owner] or 0) + 1
                -- Both stand 3 m ahead of the carrier on the ground plane: a portal to place starts in
                -- view, and placed where it started it holds nobody who asked for it. A player's body
                -- never turns, only its camera's yaw does, so the look decides where ahead is; a
                -- carrier with no camera uses its rotation applied to +Z, its back().
                local t = e:has("Transform") and e:get("Transform") or nil
                local at = t and t.translation or { x = 0, y = 0, z = 0 }
                local camera = e:has("camera") and e:get("camera") or nil
                local ahead = { x = 0, y = 0, z = 0 }
                if camera ~= nil and camera.yaw ~= nil then
                    ahead = Quat.mul_vec3(Quat.from_rotation_y(camera.yaw), { x = 0, y = 0, z = -1 })
                elseif t ~= nil then
                    ahead = Quat.mul_vec3(t.rotation, { x = 0, y = 0, z = 1 })
                end
                if op == "drop_portal" then
                    commands:spawn({
                        ["scope/portal"] = { target = target },
                        ["scope/portal/view"] = { mode = "3d" },
                        Transform = { translation = { x = at.x + ahead.x * 3, y = at.y, z = at.z + ahead.z * 3 } },
                        ["core/net/owner"] = owner,
                        ["core/net/sync"] = {
                            Transform = { authority = "server" },
                            ["scope/portal"] = { authority = "server" },
                            ["scope/portal/view"] = { authority = "server" },
                            ["scope/portal/hosted"] = { authority = "server" },
                        },
                        ["core/script/owner"] = false,
                    })
                else
                    commands:spawn({
                        ["scope/portal"] = { target = target },
                        ["scope/portal/view"] = { mode = "3d" },
                        placement = {},
                        Transform = { translation = { x = at.x + ahead.x * 3, y = at.y, z = at.z + ahead.z * 3 } },
                        ["core/net/owner"] = owner,
                        ["core/net/sync"] = {
                            placement = { authority = "client" },
                            Transform = { authority = "client", reliable = false },
                            ["scope/portal"] = { authority = "server" },
                            ["scope/portal/view"] = { authority = "server" },
                            ["scope/portal/hosted"] = { authority = "server" },
                        },
                        ["core/script/owner"] = false,
                    })
                end
                commands:entity(e:id()):insert({
                    ["git/panel/response"] = { op = op, scope = target, status = "opened" },
                })
                print(string.format("[GIT/PANEL] %s opened a portal to %s", tostring(owner), target))
            end
        end
    end
end):in_set("git/panel/server")

return {
    ["core/net/sync"] = {
        authority = "server",
        target = "owner",
    },
}
