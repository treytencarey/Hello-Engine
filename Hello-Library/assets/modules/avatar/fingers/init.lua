-- The fingers of a posable body, closed as its winning request asks (`avatar/solver`'s
-- `left.fingers`, `right.fingers`): five curls, 0 to 1, each turning each segment of a finger about
-- its own axis from its rotation as found, so a rig whose fingers rest half closed curls from there;
-- or a hand pose, a posed model of the body's own skeleton whose bones below the hand give each
-- finger segment its rotation. A segment the pose does not name keeps the clip's. Reads the bones
-- through the body's rig handles (`avatar/rig`). Client only, never synced: `avatar` adds it with the
-- rig and takes it off with itself.
--
-- avatar/fingers = {
--     curl_angles = { <thumb|index|middle|ring|pinky> = { <radians a full curl turns each segment,
--         base to tip; a longer finger repeats the last> } },
--     within = <metres from this client's nearest camera (`lod`) within which another player's
--         fingers are closed; farther, or out of view, the clip's>,
-- }
--
-- avatar/fingers/pose = {
--     path = <the pose's model>,
--     frames_left = <tries left>, last_count = <its nodes last try>, stable = <tries the count held>,
-- }: an entity of this mod's own holding a pose's scene, hidden, until its bones are read
--
-- avatar/fingers/poses = {
--     [<path>] = { state = "loading" | "ready" | "failed", bones = { [<bone name>] = <its rotation> } },
-- }: a Lua resource, each pose's bones read once, as they stand in its scene

local AnimationSystems = require("bevy::app::AnimationSystems")
local AssetServer = require("bevy::asset::AssetServer")
local Option = require("std::option::Option")
local Quat = require("bevy::math::Quat")
local TransformSystems = require("bevy::transform::TransformSystems")

local FINGERS = { thumb = 1, index = 2, middle = 3, ring = 4, pinky = 5 }

local function mine(own, e)
    return e:has("core/net/owner") and own:contains(e:get("core/net/owner"))
end

-- A model's path is its file; its scene is the file's first, unless the path names one.
local function scene_of(path)
    return string.find(path, "#", 1, true) and path or (path .. "#Scene0")
end

-- A segment's rotation from one side of a blend: a pose's bone, or a curl from rest; nil is the clip.
local function wanted(source, seg, link, angles, poses)
    if source == nil then
        return nil
    end
    if source.pose ~= nil then
        local read = poses[source.pose]
        if read and read.state == "ready" then
            return read.bones[link.name]
        end
        -- a pose not yet read falls back to the request's curls, if it gives any
    end
    if source.curl ~= nil then
        local each = angles[seg.finger]
        local curl = source.curl[FINGERS[seg.finger]] or 0
        return Quat.normalize(Quat.mul_quat(link.rest, Quat.from_axis_angle(seg.curl_axis, each[math.min(seg.segment, #each)] * curl)))
    end
    return nil
end

app:add_systems(First, {
    Query[{ added = { "avatar/fingers" } }],
    Commands,
}, function(added, commands)
    if not added:is_empty() then
        commands:init_resource("avatar/fingers/poses", {})
    end
end):in_set("avatar/fingers/init")

-- A pose a request names, not yet read, is loaded once: its scene spawned hidden on this client.
app:add_systems(Update, {
    Query[{ with = { "avatar/fingers", "avatar/solver" } }],
    Option[Res["avatar/fingers/poses"]],
    Res[AssetServer],
    Commands,
}, function(bodies, poses, asset_server, commands)
    if poses == nil then
        return
    end
    local known = poses:get()
    local wanted_paths = {}
    for _, body in ipairs(bodies:iter()) do
        local memo = body:get("avatar/solver")
        for _, side in ipairs({ "left", "right" }) do
            local f = memo[side] and memo[side].fingers
            for _, source in ipairs({ f, f and f.from }) do
                local path = source and source.pose
                if type(path) == "string" and known[path] == nil then
                    wanted_paths[path] = true
                end
            end
        end
    end
    if next(wanted_paths) == nil then
        return
    end
    local next_known = {}
    for k, v in pairs(known) do next_known[k] = v end
    for path in pairs(wanted_paths) do
        next_known[path] = { state = "loading", bones = {} }
        commands:spawn({
            ["avatar/fingers/pose"] = { path = path, frames_left = 240, last_count = -1, stable = 0 },
            SceneRoot = asset_server:load(scene_of(path)),
            Transform = {},
            Visibility = "Hidden",
            ["core/net/sync"] = false,
        })
    end
    commands:insert_resource("avatar/fingers/poses", next_known)
end):in_set("avatar/fingers/load")

-- A bounded retry, so it polls: a scene's nodes arrive over frames after it is ready, so the pose is
-- read once the count of its nodes has held for three tries, then its entity goes.
app:add_systems(Update, {
    Query[{ with = { Mut["avatar/fingers/pose"] } }],
    Query[{ with = { "Transform" }, optional = { "Name" } }],
    Option[Res["avatar/fingers/poses"]],
    Commands,
}, function(loaders, nodes, poses, commands)
    local known, changed = nil, false
    for _, e in ipairs(loaders:iter_mut()) do
        local load = e:get_mut("avatar/fingers/pose")
        load.frames_left = load.frames_left - 1
        local list = nodes:iter_descendants_depth_first(e:id())
        local rows = nodes:iter_many(list)
        local count = #rows == #list and #rows or -1
        if count > 1 and count == load.last_count then
            load.stable = load.stable + 1
        else
            load.last_count, load.stable = count, 0
        end
        local done
        if load.stable >= 3 then
            local bones = {}
            for _, row in ipairs(rows) do
                local name = row:get("Name")
                if name then
                    bones[name.name] = row:get("Transform").rotation
                end
            end
            done = { state = "ready", bones = bones }
        elseif load.frames_left <= 0 then
            print(string.format("[avatar/fingers] the pose %s never loaded", load.path))
            done = { state = "failed", bones = {} }
        end
        if done then
            if known == nil then
                known = {}
                for k, v in pairs(poses and poses:get() or {}) do known[k] = v end
            end
            known[load.path] = done
            changed = true
            commands:entity(e:id()):despawn()
        end
    end
    if changed then
        commands:insert_resource("avatar/fingers/poses", known)
    end
end):in_set("avatar/fingers/read")

-- Motion, so it polls: the clip rewrites every finger each frame. After `avatar`'s solve has picked
-- and faded each hand's fingers this frame, before propagation.
app:add_systems(PostUpdate, {
    Query[{
        with = { "avatar/fingers", "avatar", "avatar/rig/bones", "avatar/solver" },
        without = { "avatar/rig/settle" },
        optional = { "core/net/owner", "lod/view" },
    }],
    Query[{ with = { "avatar/rig/bone", "avatar/rig/finger" } }],
    Query[{ with = { Mut["Transform"] }, without = { "avatar", "animation/model" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Option[Res["avatar/fingers/poses"]],
}, function(bodies, handles, bones, own, poses)
    -- no pose read yet: curls alone
    local read = poses and poses:get() or {}
    for _, body in ipairs(bodies:iter()) do
        local memo = body:get("avatar/solver")
        if not memo.posed or ((memo.w_fingers_l or 0) <= 0.01 and (memo.w_fingers_r or 0) <= 0.01) then
            goto next_body
        end
        -- another player's fingers only within `within` of a camera and seen last frame (`lod`)
        local view = body:get("lod/view")
        if view and not mine(own, body) and (view.distance > body:get("avatar/fingers").within or not view.seen) then
            goto next_body
        end
        do
            local angles = body:get("avatar/fingers").curl_angles
            local list = handles:iter_many(body:get("avatar/rig/bones"))
            local links, ids = {}, {}
            for i, h in ipairs(list) do
                links[i] = h:get("avatar/rig/bone")
                ids[i] = links[i].entity
            end
            local rows = bones:iter_many_mut(ids)
            if #rows ~= #list then
                goto next_body
            end
            for i, h in ipairs(list) do
                local seg = h:get("avatar/rig/finger")
                local left = seg.side == "left"
                local weight = (left and memo.w_fingers_l or memo.w_fingers_r) or 0
                local f = memo[seg.side] and memo[seg.side].fingers
                if weight > 0.01 and f then
                    local t = rows[i]:get("Transform")
                    local clip = t.rotation
                    local to = wanted(f, seg, links[i], angles, read) or clip
                    if f.from and (f.blend or 1) < 1 then
                        to = Quat.slerp(wanted(f.from, seg, links[i], angles, read) or clip, to, f.blend)
                    end
                    local rotation = weight >= 1 and to or Quat.slerp(clip, to, weight)
                    rows[i]:get_mut("Transform").rotation = Quat.normalize(rotation)
                end
            end
        end
        ::next_body::
    end
end):in_set("avatar/fingers"):after("avatar/solve"):after(AnimationSystems):before(TransformSystems.Propagate)

return {
    defaults = {
        ["avatar/fingers"] = {
            curl_angles = {
                thumb = { math.rad(35), math.rad(45), math.rad(45) },
                index = { math.rad(80), math.rad(90), math.rad(70) },
                middle = { math.rad(80), math.rad(90), math.rad(70) },
                ring = { math.rad(80), math.rad(90), math.rad(70) },
                pinky = { math.rad(80), math.rad(90), math.rad(70) },
            },
            within = 6,
        },
    },
}
