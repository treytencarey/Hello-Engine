-- avatar/look's client half: every player's neck and head turn toward where it looks, on every
-- client, on any skeleton.
--
-- The owner's client is the one whose own net owns the player (`core/net/owner` among this side's
-- nets). A `camera` alone does not say so: every client's copy may carry one, added with its
-- defaults as the base of the player's camera mod, though only the owner's is ever written. The
-- owner looks through `camera.yaw` and `camera.pitch` and sends them as `avatar/look/aim`, rounded
-- to a hundredth of a radian and at most `send_rate` times a second, so a still look sends nothing.
-- Every other client eases its copy (`avatar/look/shown`) toward what arrives.
--
-- The joints are found once the model's scene has spawned: the joint named last in `chain` and
-- those above it up to `from`, or with no `chain`, every skeleton's head and the necks above it
-- (`avatar/shared/head.lua`), so a model with a face of its own (a MetaHuman's) turns both.
--
-- After animation has posed the model and before transforms propagate, the look's turn from the
-- body (yaw within `yaw_limit`, pitch within `pitch_limit`) is shared down each chain, each joint
-- taking its share of it about the body's own up and right, over this frame's pose. A joint no clip
-- writes (a skeleton nothing animates) would keep each frame's turn and spin, so every turned joint
-- is put back to its rotation as found before the clips sample, and again when `avatar/look` goes.
-- The eye is the camera mod's: one that sits at the head joint sees the head turned.
--
-- avatar/look/aim = { yaw, pitch }        the owner's look, owner authority, synced to everyone
-- avatar/look/sent = { at }               owner's client: when it last sent
-- avatar/look/shown = { yaw, pitch }      another player's look as this client shows it, eased
-- avatar/look/joints = {                  each client: one chain per skeleton under the model, every
--     { { entity, share, rest }, ... },     joint below `from` down to the head, top down, with its
-- }                                         rotation as found; one the chain does not turn shares 0

local Quat = require("bevy::math::Quat")
local Time = require("bevy::time::Time")
local AnimationSystems = require("bevy::app::AnimationSystems")
local TransformSystems = require("bevy::transform::TransformSystems")
local Head = require("modules/avatar/shared/head.lua")

local function clean(n)
    local raw = type(n) == "table" and n.name or n
    return type(raw) == "string" and (raw:gsub('^"(.*)"$', '%1')) or nil
end

local function wrap(a)
    return (a + math.pi) % (2 * math.pi) - math.pi
end

local function clamp(v, limit)
    return math.max(-limit, math.min(limit, v))
end

local function round(v)
    return math.floor(v * 100 + 0.5) / 100
end

--- Whether this client owns the player: its owner is one of this side's own nets (`own`).
local function mine(e, own)
    return e:has("core/net/owner") and own:contains(e:get("core/net/owner"))
end

-- The owner's look, sent when it has moved and the last send is old enough.
app:add_systems(Update, {
    Res[Time],
    Query[{
        with = { "avatar/look", "camera", "core/net/owner" },
        optional = { "avatar/look/aim", "avatar/look/sent" },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(time, players, own, commands)
    local now = time:elapsed_secs()
    for _, e in ipairs(players:iter()) do
        local cam = e:get("camera")
        if mine(e, own) and cam.yaw ~= nil and cam.pitch ~= nil then
            local yaw, pitch = round(wrap(cam.yaw)), round(cam.pitch)
            local aim = e:has("avatar/look/aim") and e:get("avatar/look/aim") or {}
            local at = e:has("avatar/look/sent") and e:get("avatar/look/sent").at or -math.huge
            if (aim.yaw ~= yaw or aim.pitch ~= pitch) and now - at >= 1 / e:get("avatar/look").send_rate then
                commands:entity(e:id()):insert({
                    ["avatar/look/aim"] = { yaw = yaw, pitch = pitch },
                    ["avatar/look/sent"] = { at = now },
                })
            end
        end
    end
end):in_set("avatar/look/send")

-- Another player's look, eased toward what arrived, the yaw the short way round.
app:add_systems(Update, {
    Res[Time],
    Query[{
        with = { "avatar/look", "avatar/look/aim" },
        optional = { "avatar/look/shown", "core/net/owner" },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(time, players, own, commands)
    local dt = time:delta_secs()
    for _, e in ipairs(players:iter()) do
        local aim = e:get("avatar/look/aim")
        if not mine(e, own) and type(aim.yaw) == "number" and type(aim.pitch) == "number" then
            local shown = e:has("avatar/look/shown") and e:get("avatar/look/shown") or nil
            if shown == nil then
                commands:entity(e:id()):insert({ ["avatar/look/shown"] = { yaw = aim.yaw, pitch = aim.pitch } })
            else
                local dy, dp = wrap(aim.yaw - shown.yaw), aim.pitch - shown.pitch
                if math.abs(dy) > 1e-3 or math.abs(dp) > 1e-3 then
                    local k = math.min(1, dt * e:get("avatar/look").ease)
                    commands:entity(e:id()):insert({
                        ["avatar/look/shown"] = { yaw = wrap(shown.yaw + dy * k), pitch = shown.pitch + dp * k },
                    })
                end
            end
        end
    end
end):in_set("avatar/look/ease")

-- The chains, found again whenever they may have changed: nodes arrive (`Name` added), a skin
-- arrives (it says which nodes are joints), a joint's entity goes (the engine takes it out of the
-- list, a change), or `avatar/look` arrives or changes. Written only when they differ. After the
-- reset, so a joint turned last frame reads as found.
app:add_systems(Update, {
    Query[{ with = { "avatar/look" }, optional = { "avatar/look/joints" } }],
    Query[{ with = { "Transform" }, optional = { "Name" } }],
    Query[{ with = { "SkinnedMesh" } }],
    Commands,
}, function(players, nodes, skins, commands)
    for _, e in ipairs(players:iter()) do
        local cfg = e:get("avatar/look")
        local below = nodes:iter_descendants(e:id())
        local joints = {}
        for _, s in ipairs(skins:iter_many(below)) do
            for _, j in ipairs(s:get("SkinnedMesh").joints or {}) do joints[#joints + 1] = j end
        end
        local last = cfg.chain ~= nil and cfg.chain[#cfg.chain] or nil
        -- The heads: the nodes named as the chain's last joint, or, with no chain, the skin's
        -- joints named as a head. Each with the nodes above it up to the player, nearest first.
        local candidates = {}
        for _, n in ipairs(nodes:iter_many(below)) do
            local name = n:has("Name") and clean(n:get("Name")) or nil
            local fits = name ~= nil and (last ~= nil and name == last.joint or last == nil and Head.is_head(name))
            if fits and last == nil and #joints > 0 then
                fits = false
                for _, j in ipairs(joints) do
                    if j == n:id() then
                        fits = true
                        break
                    end
                end
            end
            if fits then
                local up, ids, rots = {}, {}, {}
                for _, a in ipairs(nodes:iter_many(nodes:iter_ancestors(n:id()))) do
                    if a:id() == e:id() then break end
                    up[#up + 1] = a:has("Name") and clean(a:get("Name")) or ""
                    ids[#ids + 1] = a:id()
                    rots[#rots + 1] = a:get("Transform").rotation
                end
                candidates[#candidates + 1] = {
                    id = n:id(), name = name, rot = n:get("Transform").rotation, up = up, ids = ids, rots = rots,
                }
            end
        end
        local picked = {}
        if last == nil then
            picked = Head.pick(candidates)
        else
            for i = 1, #candidates do picked[i] = i end
        end
        local found = {}
        for _, i in ipairs(picked) do
            local c = candidates[i]
            local whole, links = true, {}
            if last == nil then
                local k = Head.necks(c.up)
                local shares = Head.shares(k)
                for up = k, 1, -1 do
                    links[#links + 1] = { entity = c.ids[up], share = shares[k + 1 - up], rest = c.rots[up] }
                end
                links[#links + 1] = { entity = c.id, share = shares[k + 1], rest = c.rot }
            else
                -- Up from the head to `from`, or with none to the joint above the chain's highest:
                -- a joint between that the chain does not name is carried with no turn of its own.
                local share = {}
                for _, link in ipairs(cfg.chain) do share[link.joint] = link.share end
                local left, reached = #cfg.chain - 1, false
                links[1] = { entity = c.id, share = share[c.name], rest = c.rot }
                for k, name in ipairs(c.up) do
                    if (cfg.from ~= nil and name == cfg.from) or (cfg.from == nil and left == 0) then
                        reached = true
                        break
                    end
                    if share[name] ~= nil then left = left - 1 end
                    table.insert(links, 1, { entity = c.ids[k], share = share[name] or 0, rest = c.rots[k] })
                end
                whole = reached and left == 0
            end
            if whole then found[#found + 1] = links end
        end
        local held = e:has("avatar/look/joints") and e:get("avatar/look/joints") or nil
        local same = held ~= nil and #held == #found
        for i = 1, same and #found or 0 do
            same = same and #held[i] == #found[i]
            for j = 1, same and #found[i] or 0 do
                same = same and held[i][j].entity == found[i][j].entity and held[i][j].share == found[i][j].share
            end
        end
        if not same and #found > 0 then
            commands:entity(e:id()):insert({ ["avatar/look/joints"] = found })
        elseif not same and held ~= nil then
            commands:entity(e:id()):remove("avatar/look/joints")
        end
    end
end):in_set("avatar/look/find"):after("avatar/look/reset"):run_if({
    Query[{ added = { "Name" } }],
    Query[{ added = { "SkinnedMesh" } }],
    Query[{ ["or"] = { added = { "avatar/look" }, changed = { "avatar/look", "avatar/look/joints" } } }],
}, function(nodes, skins, players)
    return not (nodes:is_empty() and skins:is_empty() and players:is_empty())
end)

-- Each turned joint put back to its rotation as found, before the clips sample: a clip writes over
-- it, and a joint no clip writes starts from there, so the turn never builds up.
app:add_systems(Update, {
    Query[{ with = { "avatar/look", "avatar/look/joints" } }],
    Query[{ with = { Mut["Transform"] } }],
}, function(players, joints)
    for _, e in ipairs(players:iter()) do
        local chains = e:get("avatar/look/joints")
        for _, chain in ipairs(chains) do
            for _, link in ipairs(chain) do
                local j = link.share ~= 0 and link.entity ~= nil and joints:iter_many_mut({ link.entity })[1] or nil
                if j ~= nil then j:get_mut("Transform").rotation = link.rest end
            end
        end
    end
end):in_set("avatar/look/reset")

-- `avatar/look` taken off (its joints go with it), or the joints found no more: each turned joint
-- back to its rotation as found, for one no clip writes.
app:add_systems(First, {
    Query[{ ["or"] = { removed = { "avatar/look/joints" } }, optional = { "avatar/look/joints" } }],
    Query[{ with = { Mut["Transform"] } }],
}, function(removed, joints)
    for _, e in ipairs(removed:iter()) do
        local chains = e:has("avatar/look/joints") and e:get("avatar/look/joints") or {}
        for _, chain in ipairs(chains) do
            for _, link in ipairs(chain) do
                local j = link.share ~= 0 and link.entity ~= nil and joints:iter_many_mut({ link.entity })[1] or nil
                if j ~= nil then j:get_mut("Transform").rotation = link.rest end
            end
        end
    end
end):in_set("avatar/look/removed")

-- The turn, laid over this frame's pose. Down each chain, a joint's world turn so far starts at
-- the first joint's parent's (`from`, as last propagated) and takes on each joint's rotation. A joint with a share is turned:
-- its parent's world turn undone, its share of the look about the body's axes, then the parent's
-- again, over the clip's own rotation.
app:add_systems(PostUpdate, {
    Query[{
        with = { "avatar/look", "avatar/look/joints", "GlobalTransform" },
        optional = { "camera", "avatar/look/shown", "core/net/owner" },
    }],
    Query[{ with = { "GlobalTransform" } }],
    Query[{ with = { "ChildOf" } }],
    Query[{ with = { Mut["Transform"] } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
}, function(players, placed, children, joints, own)
    for _, e in ipairs(players:iter()) do
        local cfg, chains = e:get("avatar/look"), e:get("avatar/look/joints")
        local yaw, pitch
        if mine(e, own) and e:has("camera") then
            local cam = e:get("camera")
            yaw, pitch = cam.yaw, cam.pitch
        elseif e:has("avatar/look/shown") then
            local shown = e:get("avatar/look/shown")
            yaw, pitch = shown.yaw, shown.pitch
        end
        if yaw ~= nil and pitch ~= nil then
            local body = e.GlobalTransform:compute_transform().rotation
            local front = Quat.mul_vec3(body, { x = 0, y = 0, z = 1 })
            -- A look's front is -Z and a body's +Z, hence the half turn.
            local turn = clamp(wrap(yaw + math.pi - math.atan2(front.x, front.z)), cfg.yaw_limit)
            local tip = clamp(pitch, cfg.pitch_limit)
            local undo = Quat.inverse(body)
            for _, chain in ipairs(chains) do
                local first = chain[1] ~= nil and chain[1].entity ~= nil and children:iter_many({ chain[1].entity })[1] or nil
                local from = first ~= nil and placed:iter_many({ first:get("ChildOf") })[1] or nil
                local parent = from ~= nil and from.GlobalTransform:compute_transform().rotation or nil
                for _, link in ipairs(parent ~= nil and chain or {}) do
                    local j = link.entity ~= nil and joints:iter_many_mut({ link.entity })[1] or nil
                    if j == nil then break end
                    local rot = j:get("Transform").rotation
                    if link.share ~= 0 then
                        local delta = Quat.mul_quat(Quat.from_rotation_y(turn * link.share),
                            Quat.from_rotation_x(-tip * link.share))
                        local world = Quat.mul_quat(body, Quat.mul_quat(delta, undo))
                        rot = Quat.normalize(Quat.mul_quat(Quat.inverse(parent),
                            Quat.mul_quat(world, Quat.mul_quat(parent, rot))))
                        j:get_mut("Transform").rotation = rot
                    end
                    parent = Quat.mul_quat(parent, rot)
                end
            end
        end
    end
end):in_set("avatar/look/pose"):after(AnimationSystems):before(TransformSystems.Propagate)

return {}
