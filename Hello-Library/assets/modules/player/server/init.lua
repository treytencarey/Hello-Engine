-- The server half of a player: what every player has, who it is, and its Transform following
-- the owner's. The owning client drives the Transform, as there is no client prediction
-- yet; it arrives in `core/net/sync/Transform`, seeded by the
-- spawner, and the server eases its own toward it. Missing fields get defaults when it is
-- added.
--
-- player = {
--     client_id = <the owning client>,
--     spawn_point = <the Name of the player/spawner/point it claims; absent while no point is ready>,
--     user_id = <who the player is, from its join ticket; "" until known>,
--     name = <the display name its join ticket gives; absent without one>,
--     smoothing = <how fast the server's Transform follows the owner's, per second>,
-- }

local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")
local Time = require("bevy::time::Time")

-- A player another world's server shares here is that world's (`core/net/peer/mirror`), and is
-- not set up as one of this world's.
app:add_systems(First, {
    Query[{
        added = { "player" },
        without = { "WorldMirror", "core/net/peer/mirror" },
    }],
    Commands,
}, function(added, commands)
    for _, e in ipairs(added:iter()) do
        commands:entity(e:id()):insert_if_new({
            ["camera/third_person"] = {},
            movement = {},
            ["facing/velocity"] = {},
            animation = {},
            ["abilities/fireball"] = {},
            ["abilities/grenade"] = {},
            ["ai/perception/target"] = {},
            ["ai/noisemaker"] = {},
            ["sidebar/file_browser"] = {},
            ["git/panel"] = {},
            ["player/vr"] = {},
            avatar = {},
            ["scope/portal/console/user"] = {},
        })
    end
end):in_set("player/init")

-- Such a player casts here too: its press arrives with the mirror, and the ability runs from the
-- mirror's own place and look as this world's own projectile, which flies and explodes here.
app:add_systems(First, {
    Query[{
        added = { "player" },
        with = { "core/net/peer/mirror" },
        without = { "WorldMirror" },
    }],
    Commands,
}, function(added, commands)
    for _, e in ipairs(added:iter()) do
        commands:entity(e:id()):insert_if_new({
            ["abilities/fireball"] = {},
            ["abilities/grenade"] = {},
        })
    end
end):in_set("player/init")

-- Who the player is, from the join ticket its client presented: `core/player/attest` on the
-- server's `core/net/connection` with the player's `client_id`. It lives on the connection, so a
-- player spawned again for the same connection is who it was. A client sees only the replica, so the
-- display name is copied too.
app:add_systems(Update, {
    Query[{
        changed = { "core/player/attest" },
        with = { "core/net/connection" },
    }],
    Query[{
        added = { "player" },
        without = { "WorldMirror" },
    }],
    Query[{ with = { "core/net/connection", "core/player/attest" } }],
    Query[{
        with = { Mut["player"] },
        without = { "WorldMirror" },
    }],
}, function(attested, arrived, connections, players)
    local changed = {}
    for _, c in ipairs(attested:iter()) do
        changed[#changed + 1] = c:get("core/net/connection").client_id
    end
    for _, p in ipairs(arrived:iter()) do
        changed[#changed + 1] = p:get("player").client_id
    end
    for _, client_id in ipairs(changed) do
        local user_id, name = "", nil
        for _, c in ipairs(connections:iter()) do
            local a = c:get("core/player/attest")
            if c:get("core/net/connection").client_id == client_id and a.state == "attested" then
                user_id, name = a.user, a.name
            end
        end
        for _, p in ipairs(players:iter_mut()) do
            local player = p:get_mut("player")
            if player.client_id == client_id then
                if player.user_id ~= user_id then player.user_id = user_id end
                if player.name ~= name then player.name = name end
            end
        end
    end
end):in_set("player/identity")

-- Follows, so it polls: the server's Transform eases toward the owner's. A player handed to
-- another world stays here as that world's mirror, moved by its peer, and its shadow goes stale.
app:add_systems(Update, {
    Res[Time],
    Query[{
        with = { "player", "core/net/sync/Transform", Mut["Transform"] },
        without = { "WorldMirror", "core/net/peer/mirror" },
    }],
}, function(time, players)
    local dt = time:delta_secs()
    for _, e in ipairs(players:iter_mut()) do
        local target = e:get("core/net/sync/Transform")
        local player = e:get("player")
        local t = math.min(1, player.smoothing * dt)
        local current = e:get_mut("Transform")
        current.translation = Vec3.lerp(current.translation, target.translation, t)
        current.rotation = Quat.slerp(current.rotation, target.rotation, t)
    end
end):in_set("player/follow")

-- `player` was taken off an entity that stays: take off what this half added. A despawned
-- entity has no row in `parts`.
app:add_systems(First, {
    Query[{ removed = { "player" } }],
    Query[{
        any_of = {
            "camera/third_person",
            "movement",
            "facing/velocity",
            "facing/camera",
            "animation",
            "abilities/fireball",
            "abilities/grenade",
            "ai/perception/target",
            "ai/noisemaker",
            "sidebar/file_browser",
            "git/panel",
            "player/vr",
            "avatar",
            "scope/portal/console/user",
        },
    }],
    Commands,
}, function(removed, parts, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do
        gone[#gone + 1] = e:id()
    end
    for _, e in ipairs(parts:iter_many(gone)) do
        commands:entity(e:id()):remove(
            "camera/third_person",
            "movement",
            "facing/velocity",
            "facing/camera",
            "animation",
            "abilities/fireball",
            "abilities/grenade",
            "ai/perception/target",
            "ai/noisemaker",
            "sidebar/file_browser",
            "git/panel",
            "player/vr",
            "avatar",
            "scope/portal/console/user")
    end
end):in_set("player/removed")

return {
    defaults = {
        player = {
            user_id = "",
            smoothing = 15,
        },
    },
    ["core/net/sync"] = {
        authority = "server",
    },
}
