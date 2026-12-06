-- The server half: only the owner can track its body and measure its player, so `vr/avatar/pose` and
-- `vr/avatar/calibration` cross from the owner, and the server passes on only a pose that is numbers
-- within reach of the body and a calibration within a person's range.

-- A body the net does not sync (`core/net/sync = false`) has no owner to send a pose.
app:add_systems(First, {
    Query[{
        added = { "vr/avatar" },
        without = { "WorldMirror" },
        optional = { "core/net/sync" },
    }],
    Commands,
}, function(added, commands)
    for _, e in ipairs(added:iter()) do
        local sync = e:get("core/net/sync")
        if sync == nil or type(sync) == "table" then
            commands:entity(e:id()):entry("core/net/sync"):or_default():and_modify(function(entries)
                entries["vr/avatar/pose"] = { authority = "client" }
                entries["vr/avatar/calibration"] = { authority = "client" }
            end)
        end
    end
end):in_set("vr/avatar/sync")

-- `vr/avatar` was taken off an entity that stays; a despawned player has no row in `synced`.
app:add_systems(First, {
    Query[{ removed = { "vr/avatar" } }],
    Query[{ with = { "core/net/sync" } }],
    Commands,
}, function(removed, synced, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do
        gone[#gone + 1] = e:id()
    end
    for _, e in ipairs(synced:iter_many(gone)) do
        if type(e:get("core/net/sync")) == "table" then
            commands:entity(e:id()):entry("core/net/sync"):and_modify(function(entries)
                entries["vr/avatar/pose"] = nil
                entries["vr/avatar/calibration"] = nil
            end)
        end
    end
end):in_set("vr/avatar/unsync")

-- Not anti-cheat: a pose drives nothing but the picture. This keeps a NaN or a point across the map
-- out of every other client's solver. `v ~= v` holds only for NaN.
app:add_systems(Update, {
    Query[{
        changed = { "vr/avatar/pose" },
        with = { "vr/avatar" },
    }],
    Commands,
}, function(poses, commands)
    for _, e in ipairs(poses:iter()) do
        local reach = e:get("vr/avatar").max_reach
        local pose = e:get("vr/avatar/pose")
        local ok = type(pose.by) == "number" and pose.by == pose.by
        for _, key in ipairs({ "h", "cl", "cr" }) do
            local t = pose[key]
            if not ok or type(t) ~= "table" or type(t.p) ~= "table" or type(t.r) ~= "table" then
                ok = false
                break
            end
            -- a list may hold nils, so it is walked by count, not `ipairs`
            local values = { t.p.x, t.p.y, t.p.z, t.r.x, t.r.y, t.r.z, t.r.w }
            for i = 1, 7 do
                local v = values[i]
                ok = ok and type(v) == "number" and v == v and (i > 3 or math.abs(v) <= reach)
            end
        end
        if not ok then
            print(string.format("[vr/avatar] refused a pose from %s", e:id()))
            commands:entity(e:id()):remove("vr/avatar/pose")
        end
    end
end):in_set("vr/avatar/check")

-- A calibration grows the body on every client: a height or scale no person has stays off them.
app:add_systems(Update, {
    Query[{
        changed = { "vr/avatar/calibration" },
        with = { "vr/avatar" },
    }],
    Commands,
}, function(calibrated, commands)
    for _, e in ipairs(calibrated:iter()) do
        local c = e:get("vr/avatar/calibration")
        local height, scale = c.height, c.scale
        local ok = type(height) == "number" and height == height and height >= 0.5 and height <= 2.5
            and type(scale) == "number" and scale == scale and scale >= 0.5 and scale <= 2
        if not ok then
            print(string.format("[vr/avatar] refused a calibration from %s", e:id()))
            commands:entity(e:id()):remove("vr/avatar/calibration")
        end
    end
end):in_set("vr/avatar/check")

return {
    ["core/net/sync"] = {
        authority = "server",
    },
}
