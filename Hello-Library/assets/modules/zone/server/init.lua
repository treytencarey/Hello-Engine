-- zone's server half: who stands in each zone. A box or a sphere that need not see is a sensor, a
-- `collision_trigger`, which says who came and went, so nothing runs while nobody crosses
-- its edge. A cone, and any zone that must see its players (`sight`), is tested each frame: each
-- player's position against its shape, and with `sight` a ray from its node. A player spawned
-- inside is found on arrival by the same test, before core first sends it, as its body reaches
-- Rapier only after it is sent.
--
-- zone/inside = { <player>, ... }                      server; synced where the zone is replicated
-- event zone/entered, zone/left = { entity = <the zone>, player }
--
-- Players are entities with `player` and `core/net/owner`: a mirror of another world's player is
-- that world's. A player is a root (`player/spawner`), so its Transform is its place in the world.

local Quat = require("bevy::math::Quat")
local ReadRapierContext = require("bevy_rapier3d::plugin::ReadRapierContext")
local TransformSystems = require("bevy::transform::TransformSystems")
local Vec3 = require("bevy::math::Vec3")

-- A cone, or a zone that must see: tested each frame. Any other is a sensor.
local function polled(cfg)
    return cfg.shape == "cone" or cfg.sight == true
end

-- Whether the world point `p` lies in the zone's shape; `place` is the zone's world transform.
local function in_shape(cfg, place, p)
    local d = Quat.mul_vec3(Quat.inverse(place.rotation), {
        x = p.x - place.translation.x, y = p.y - place.translation.y, z = p.z - place.translation.z,
    })
    local l = { x = d.x / place.scale.x, y = d.y / place.scale.y, z = d.z / place.scale.z }
    if cfg.shape == "sphere" then
        return Vec3.length(l) <= cfg.radius
    elseif cfg.shape == "cone" then
        local along = -l.z
        return along <= cfg.range and along >= Vec3.length(l) * math.cos(cfg.angle)
    end
    return math.abs(l.x) <= cfg.size.x / 2 and math.abs(l.y) <= cfg.size.y / 2 and math.abs(l.z) <= cfg.size.z / 2
end

-- The player carrying a zone: the zone's root, when that root is a player (`players` holds them). A
-- zone on a map's node has none.
local function carrier_of(players, z)
    local root = players:root_ancestor(z)
    return players:contains(root) and root or nil
end

-- In the shape, and with `sight`, nothing solid on the line from the zone's node to the player. The
-- line skips every collider under the player tested and under the zone's carrier, whose body a
-- carried zone's node starts inside; `players` walks the hierarchy.
local function holds(rapier, players, cfg, place, player, p, carrier)
    if not in_shape(cfg, place, p) then return false end
    if cfg.sight ~= true then return true end
    local from = place.translation
    local line = { x = p.x - from.x, y = p.y - from.y, z = p.z - from.z }
    local function solid(hit)
        local root = players:root_ancestor(hit)
        return root ~= player and root ~= carrier
    end
    return rapier:cast_ray(from, Vec3.normalize_or_zero(line), Vec3.length(line), true,
        { predicate = solid, flags = "EXCLUDE_SENSORS" }) == nil
end

local function listed(list, e)
    for _, x in ipairs(list) do
        if x == e then return true end
    end
    return false
end

-- A zone's `zone/inside` made `want`, written when it differs or is missing; then who came and went.
-- Those still inside keep their order, and those who came follow.
local function settle(commands, z, want)
    local had = z:get("zone/inside")
    local now, came, went = {}, {}, {}
    for _, p in ipairs(had or {}) do
        if listed(want, p) then now[#now + 1] = p else went[#went + 1] = p end
    end
    for _, p in ipairs(want) do
        if not listed(now, p) then
            now[#now + 1] = p
            came[#came + 1] = p
        end
    end
    if had ~= nil and #came == 0 and #went == 0 then return end
    commands:entity(z:id()):insert({ ["zone/inside"] = now })
    for _, p in ipairs(came) do commands:trigger("zone/entered", { entity = z:id(), player = p }) end
    for _, p in ipairs(went) do commands:trigger("zone/left", { entity = z:id(), player = p }) end
end

-- The sensor of a box or a sphere that need not see, sized whenever the zone changes; none on a zone
-- that is tested each frame. Its trigger always, and its shape only once the entity is a sensor
-- (`Sensor3d`, which `collision_trigger`'s mod adds and owns): a shape without it is solid, and
-- shoves a body standing inside. Not by schedule order alone, which a mod required again on a
-- scene's re-spawn breaks (its systems skip a frame); so a fresh zone counts from the frame after
-- its trigger becomes a sensor. A collider with no body of its own: Rapier places it from its
-- node's GlobalTransform, follows it, and writes nothing back, where a body built before a fresh
-- node's place has propagated would take its offset for a world place and rewrite its Transform. Under a body (a carrier's) it joins that body: weightless, so it moves nothing, and
-- seeing kinematic bodies, as a kinematic carrier's sensor meets kinematic players.
local SENSOR_TYPES = "DYNAMIC_DYNAMIC|DYNAMIC_KINEMATIC|DYNAMIC_STATIC|KINEMATIC_STATIC|KINEMATIC_KINEMATIC"
-- What goes when it stops being a sensor; `collision_trigger`'s mod takes `ActiveCollisionTypes3d` with
-- the trigger.
local SENSOR_PARTS = { "collision_trigger", "Collider3d", "ColliderMassProperties3d" }
app:add_systems(First, {
    Query[{ ["or"] = { changed = { "zone" }, added = { "Sensor3d" } }, with = { "zone" }, optional = { "collision_trigger", "Sensor3d" } }],
    Commands,
}, function(zones, commands)
    for _, z in ipairs(zones:iter()) do
        local cfg = z:get("zone")
        if polled(cfg) then
            if z:has("collision_trigger") then
                commands:entity(z:id()):try_remove(table.unpack(SENSOR_PARTS))
            end
        else
            commands:entity(z:id()):insert_if_new({ collision_trigger = {} })
            if z:has("Sensor3d") then
                commands:entity(z:id()):insert({
                    Collider3d = cfg.shape == "sphere" and { ball = { radius = cfg.radius } }
                        or { cuboid = { hx = cfg.size.x / 2, hy = cfg.size.y / 2, hz = cfg.size.z / 2 } },
                    ColliderMassProperties3d = { Density = 0 },
                    ActiveCollisionTypes3d = SENSOR_TYPES,
                })
            end
        end
    end
end):in_set("zone/shape"):before("collision_trigger/init")

-- A replicated zone (one with a `core/net/sync` table) syncs `zone` and `zone/inside` from the
-- server. A map's node is each side's own copy, and has none.
app:add_systems(First, {
    Query[{
        ["or"] = { added = { "zone" }, changed = { "core/net/sync" } },
        with = { "zone", "core/net/sync" },
    }],
    Commands,
}, function(zones, commands)
    for _, z in ipairs(zones:iter()) do
        local sync = z:get("core/net/sync")
        if type(sync) == "table" and (sync.zone == nil or sync["zone/inside"] == nil) then
            commands:entity(z:id()):entry("core/net/sync"):and_modify(function(s)
                if type(s) == "table" then
                    s.zone = s.zone or { authority = "server" }
                    s["zone/inside"] = s["zone/inside"] or { authority = "server" }
                end
            end)
        end
    end
end):in_set("zone/sync")

-- Every arrival, a new player and one handed back from another world alike, before core first
-- sends it: a player arriving inside a zone is in its list, and its kinds act, in the spawn.
app:add_systems(First, {
    Query[{ added = { "core/net/owner" }, with = { "player", "Transform" } }],
    Query[{ with = { "zone", "GlobalTransform" }, optional = { "zone/inside" } }],
    Query[{ with = { "player", "core/net/owner" } }],
    ReadRapierContext,
    Commands,
}, function(arrived, zones, players, rapier, commands)
    for _, z in ipairs(zones:iter()) do
        local cfg, place = z:get("zone"), z.GlobalTransform:compute_transform()
        local carrier = carrier_of(players, z:id())
        local want = {}
        for _, p in ipairs(z:get("zone/inside") or {}) do want[#want + 1] = p end
        for _, p in ipairs(arrived:iter()) do
            if not listed(want, p:id()) and holds(rapier, players, cfg, place, p:id(), p:get("Transform").translation, carrier) then
                want[#want + 1] = p:id()
            end
        end
        settle(commands, z, want)
    end
end):in_set("zone/arrive"):before("core/net/sync_track"):run_if({
    Query[{ added = { "core/net/owner" }, with = { "player", "Transform" } }],
    Query[{ with = { "zone" } }],
}, function(arrived, zones)
    return not arrived:is_empty() and not zones:is_empty()
end)

-- A sensor's crossings, read after `collision_trigger` writes them: players that came are added,
-- and those that went are taken out.
app:add_systems(Update, {
    Query[{ changed = { "collision_trigger" }, with = { "zone" }, optional = { "zone/inside" } }],
    Query[{ with = { "player", "core/net/owner" } }],
    Commands,
}, function(zones, players, commands)
    for _, z in ipairs(zones:iter()) do
        local trigger = z:get("collision_trigger")
        local want = {}
        for _, p in ipairs(z:get("zone/inside") or {}) do
            if not listed(trigger.exited or {}, p) then want[#want + 1] = p end
        end
        for _, p in ipairs(players:iter_many(trigger.entered or {})) do
            if not listed(want, p:id()) then want[#want + 1] = p:id() end
        end
        settle(commands, z, want)
    end
end):in_set("zone/sensed")

-- A cone, or a zone that must see: every player tested, each frame.
app:add_systems(Update, {
    Query[{ with = { "zone", "GlobalTransform" }, optional = { "zone/inside" } }],
    Query[{ with = { "player", "core/net/owner", "Transform" } }],
    ReadRapierContext,
    Commands,
}, function(zones, players, rapier, commands)
    for _, z in ipairs(zones:iter()) do
        local cfg = z:get("zone")
        if polled(cfg) then
            local place, want = z.GlobalTransform:compute_transform(), {}
            local carrier = carrier_of(players, z:id())
            for _, p in ipairs(players:iter()) do
                if holds(rapier, players, cfg, place, p:id(), p:get("Transform").translation, carrier) then
                    want[#want + 1] = p:id()
                end
            end
            settle(commands, z, want)
        end
    end
end):in_set("zone/polled"):run_if({
    Query[{ with = { "zone" } }],
}, function(zones)
    for _, z in ipairs(zones:iter()) do
        if polled(z:get("zone")) then return true end
    end
    return false
end)

-- A zone added or changed, from where it stands once transforms have propagated: its players by its
-- test, with a sensor's own list beside them (a body touching a sensor's edge is in it).
app:add_systems(PostUpdate, {
    Query[{ changed = { "zone" }, with = { "GlobalTransform" }, optional = { "zone/inside", "collision_trigger" } }],
    Query[{ with = { "player", "core/net/owner", "Transform" } }],
    ReadRapierContext,
    Commands,
}, function(zones, players, rapier, commands)
    for _, z in ipairs(zones:iter()) do
        local cfg, place = z:get("zone"), z.GlobalTransform:compute_transform()
        local carrier = carrier_of(players, z:id())
        local want = {}
        if not polled(cfg) and z:has("collision_trigger") then
            for _, p in ipairs(players:iter_many(z:get("collision_trigger").inside or {})) do want[#want + 1] = p:id() end
        end
        for _, p in ipairs(players:iter()) do
            if not listed(want, p:id()) and holds(rapier, players, cfg, place, p:id(), p:get("Transform").translation, carrier) then
                want[#want + 1] = p:id()
            end
        end
        settle(commands, z, want)
    end
end):in_set("zone/found"):after(TransformSystems.Propagate)

-- `zone` taken off an entity that stays: its sensor and its sync entries go (its list goes with
-- `zone`, as the registry takes a mod's own components with it). No one is said to leave: a kind of
-- zone that gave players something takes it back when its zone goes.
app:add_systems(First, {
    Query[{ removed = { "zone" } }],
    Query[{ with = { "GlobalTransform" }, optional = { "collision_trigger", "core/net/sync" } }],
    Commands,
}, function(removed, zones, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do gone[#gone + 1] = e:id() end
    for _, z in ipairs(zones:iter_many(gone)) do
        if z:has("collision_trigger") then
            commands:entity(z:id()):try_remove(table.unpack(SENSOR_PARTS))
        end
        if type(z:get("core/net/sync")) == "table" then
            commands:entity(z:id()):entry("core/net/sync"):and_modify(function(s)
                if type(s) == "table" then
                    s.zone = nil
                    s["zone/inside"] = nil
                end
            end)
        end
    end
end):in_set("zone/removed")

-- `player` taken off an entity that stays: out of every zone, which says it left. A player that
-- despawns drops out of each list by itself (the engine closes it up), and no one says it left.
app:add_systems(First, {
    Query[{ removed = { "player" } }],
    Query[{ with = { "zone", "zone/inside" } }],
    Commands,
}, function(removed, zones, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do gone[#gone + 1] = e:id() end
    for _, z in ipairs(zones:iter()) do
        local want = {}
        for _, p in ipairs(z:get("zone/inside")) do
            if not listed(gone, p) then want[#want + 1] = p end
        end
        settle(commands, z, want)
    end
end):in_set("zone/removed"):run_if({
    Query[{ removed = { "player" } }],
}, function(removed)
    return not removed:is_empty()
end)
