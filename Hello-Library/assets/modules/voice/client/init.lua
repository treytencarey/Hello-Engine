-- The client's half: how loud each other player's voice is in each ear here, as this mod's entry in
-- their `voip/volume`. Full up close, falling away with distance, and quieter in the ear turned
-- away; full in both between two players sharing a channel (`voice/channels`).

local Quat = require("bevy::math::Quat")
local Vec3 = require("bevy::math::Vec3")
local shares = require("modules/voice/shared/channels.lua")

-- Both players walk and the listener turns, so it looks every frame, in hundredths: a
-- still pair, or a step too small to hear, changes nothing. `voip/volume` is on the others alone, never on this client's player.
-- The side comes from the listener's lens (`camera/lens`), so in VR it is the headset's; with none,
-- a voice has no side.
app:add_systems(Update, {
    Query[{ with = { "voice" }, without = { "WorldMirror" } }],
    Query[{
        with = { "voip/participant", "core/net/owner", "GlobalTransform" },
        optional = { "camera/lenses", "voice/channels" },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Query[{ with = { "camera/lens", "GlobalTransform" } }],
    Query[{
        with = { "voip/participant", Mut["voip/volume"], "GlobalTransform" },
        optional = { "voice/channels" },
    }],
}, function(carriers, players, own, lenses, others)
    local me = nil
    for _, p in ipairs(players:iter()) do
        if own:contains(p:get("core/net/owner")) then
            me = p
            break
        end
    end
    if me == nil then return end
    local cfg = carriers:iter()[1]:get("voice")
    local here = me.GlobalTransform:compute_transform().translation
    local lens = lenses:iter_many(me:has("camera/lenses") and me:get("camera/lenses") or {})[1]
    local right = lens
        and Quat.mul_vec3(lens.GlobalTransform:compute_transform().rotation, { x = 1, y = 0, z = 0 })
        or { x = 0, y = 0, z = 0 }
    local mine = me:has("voice/channels") and me:get("voice/channels") or nil
    for _, p in ipairs(others:iter_mut()) do
        local volume = { left = 1, right = 1 }
        if not shares(mine, p:has("voice/channels") and p:get("voice/channels") or nil) then
            local to = Vec3.sub(p.GlobalTransform:compute_transform().translation, here)
            local far = Vec3.length(to)
            -- Squared, as loudness falls faster at first than a straight line and ends softly.
            local fade = math.max(0, math.min(1, (cfg.far - far) / (cfg.far - cfg.near))) ^ 2
            -- -1 straight to the left, 1 to the right, 0 ahead, behind, above and below. Eased
            -- within half a metre, where the direction means little.
            local turn = Vec3.dot(right, to) / math.max(far, 0.5)
            volume.left = math.floor(fade * (1 - cfg.side * math.max(turn, 0)) * 100 + 0.5) / 100
            volume.right = math.floor(fade * (1 - cfg.side * math.max(-turn, 0)) * 100 + 0.5) / 100
        end
        p:get_mut("voip/volume").voice = volume
    end
end):in_set("voice/volume"):before("voip/client"):run_if({
    Query[{ with = { "voice" }, without = { "WorldMirror" } }],
    Query[{ with = { "voip/participant", "voip/volume" } }],
}, function(carriers, others)
    return not (carriers:is_empty() or others:is_empty())
end)

-- The last carrier left: every entry goes, and everyone plays at full volume, as `voip` has it alone.
app:add_systems(First, {
    Query[{ with = { Mut["voip/volume"] } }],
}, function(others)
    for _, p in ipairs(others:iter_mut()) do
        if p:get("voip/volume").voice ~= nil then p:get_mut("voip/volume").voice = nil end
    end
end):in_set("voice/removed"):run_if({
    Query[{ removed = { "voice" } }],
    Query[{ with = { "voice" }, without = { "WorldMirror" } }],
}, function(removed, carriers)
    return not removed:is_empty() and carriers:is_empty()
end)
