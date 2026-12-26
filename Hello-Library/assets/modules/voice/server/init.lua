-- The server's half: who is sent each player's voice, as this mod's entry in their
-- `voip/listeners`. Those within reach, and everyone sharing a channel with the speaker.

local Time = require("bevy::time::Time")
local Vec3 = require("bevy::math::Vec3")
local shares = require("modules/voice/shared/channels.lua")

-- Players move all the time, so it looks again every `every` seconds; at once when a player
-- arrives, before the relay passes on a frame of theirs, and when a player's channels change.
app:add_systems(Update, {
    Res[Time],
    Query[{ with = { "voice" }, without = { "WorldMirror" } }],
    Query[{
        with = { "voip/participant" },
        without = { "WorldMirror" },
        optional = { "GlobalTransform", "voice/channels" },
    }],
    Commands,
}, function(time, carriers, participants, commands)
    local carrier = carriers:iter()[1]
    local reach = carrier:get("voice").far + carrier:get("voice").margin
    local people = {}
    for _, p in ipairs(participants:iter()) do
        people[#people + 1] = {
            id = p:id(),
            at = p:has("GlobalTransform") and p.GlobalTransform:compute_transform().translation or nil,
            channels = p:has("voice/channels") and p:get("voice/channels") or nil,
        }
    end
    for _, speaker in ipairs(people) do
        local list = {}
        for _, other in ipairs(people) do
            local close = speaker.at ~= nil and other.at ~= nil and Vec3.distance(speaker.at, other.at) <= reach
            if other ~= speaker and (close or shares(speaker.channels, other.channels)) then
                list[#list + 1] = other.id
            end
        end
        -- The same list as before marks nothing changed.
        commands:entity(speaker.id):entry("voip/listeners"):or_default():and_modify(function(lists)
            lists.voice = list
        end)
    end
    commands:entity(carrier:id()):insert({ ["voice/looked"] = { at = time:elapsed_secs() } })
end):in_set("voice/listeners"):before("voip/server"):run_if({
    Res[Time],
    Query[{ with = { "voice" }, without = { "WorldMirror" }, optional = { "voice/looked" } }],
    Query[{
        ["or"] = {
            added = { "voip/participant", "voice/channels" },
            changed = { "voice/channels" },
            removed = { "voice/channels" },
        },
    }],
}, function(time, carriers, touched)
    local carrier = carriers:iter()[1]
    if carrier == nil then return false end
    return not touched:is_empty() or not carrier:has("voice/looked")
        or time:elapsed_secs() - carrier:get("voice/looked").at >= carrier:get("voice").every
end)

-- A player's channels reach every client, which plays a shared channel at full volume: the entry
-- in the player's `core/net/sync`, while it has channels.
app:add_systems(First, {
    Query[{
        ["or"] = { added = { "voice/channels" }, changed = { "core/net/sync" } },
        with = { "voice/channels", "core/net/sync" },
    }],
    Commands,
}, function(players, commands)
    for _, p in ipairs(players:iter()) do
        local sync = p:get("core/net/sync")
        if type(sync) == "table" and sync["voice/channels"] == nil then
            commands:entity(p:id()):entry("core/net/sync"):and_modify(function(s)
                if type(s) == "table" then s["voice/channels"] = { authority = "server" } end
            end)
        end
    end
end):in_set("voice/sync")

app:add_systems(First, {
    Query[{ removed = { "voice/channels" } }],
    Query[{ with = { "core/net/sync" } }],
    Commands,
}, function(removed, players, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do gone[#gone + 1] = e:id() end
    for _, p in ipairs(players:iter_many(gone)) do
        commands:entity(p:id()):entry("core/net/sync"):and_modify(function(s)
            if type(s) == "table" then s["voice/channels"] = nil end
        end)
    end
end):in_set("voice/sync")

-- The last carrier left: every entry goes, and everyone hears everyone, as `voip` has it alone.
app:add_systems(First, {
    Query[{ with = { Mut["voip/listeners"] } }],
}, function(speakers)
    for _, p in ipairs(speakers:iter_mut()) do
        if p:get("voip/listeners").voice ~= nil then p:get_mut("voip/listeners").voice = nil end
    end
end):in_set("voice/removed"):run_if({
    Query[{ removed = { "voice" } }],
    Query[{ with = { "voice" }, without = { "WorldMirror" } }],
}, function(removed, carriers)
    return not removed:is_empty() and carriers:is_empty()
end)

return {
    ["core/net/sync"] = { authority = "server" },
}
