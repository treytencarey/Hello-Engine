-- A skinned model's boxes, which Bevy culls it by, grown to hold its skeleton in any pose. Bevy culls
-- a mesh by the box the loader gave it, the bind pose's, and a clip or another mod moving the bones
-- takes the skin out of it. Bones keep their lengths, so no joint gets farther from its skeleton's
-- root joint than the longest chain of bones from it; the skin reaches past the joints by as much as
-- the bind box reaches past the farthest one. Measured once the mesh arrives, in the mesh's own
-- space: a node above both the skeleton and the mesh scaled (a calibration) scales the box with them.
--
-- animation/bounds = {}: on a model, on this client (`animation` puts it on each model it spawns)
--
-- animation/bounds/rest = { center, half_extents }: on each skinned mesh of the model, its box as the
--     loader gave it; its `Aabb` is grown from it

local TransformHelper = require("bevy::transform::helper::TransformHelper")
local Vec3 = require("bevy::math::Vec3")

-- A world point in the space of a transform `TransformHelper` answered.
local function into(g, p)
    local d = Vec3.sub(p, g.translation)
    local m = g.matrix3
    return {
        x = Vec3.dot(d, m.x_axis) / Vec3.length_squared(m.x_axis),
        y = Vec3.dot(d, m.y_axis) / Vec3.length_squared(m.y_axis),
        z = Vec3.dot(d, m.z_axis) / Vec3.length_squared(m.z_axis),
    }
end

local function out_of(g, p)
    local m = g.matrix3
    return Vec3.add(g.translation, Vec3.add(Vec3.mul(m.x_axis, { x = p.x, y = p.x, z = p.x }),
        Vec3.add(Vec3.mul(m.y_axis, { x = p.y, y = p.y, z = p.y }), Vec3.mul(m.z_axis, { x = p.z, y = p.z, z = p.z }))))
end

-- The joints' world places, each one's parent among them, and the longest chain from each root:
-- `{ at, parent, reach }` by the joints' order. Nil while a joint is missing.
local function skeleton(helper, joints, rows)
    if #rows ~= #joints then
        return nil
    end
    local list = {}
    for i, row in ipairs(rows) do
        local g = helper:compute_global_transform(row:id())
        if g == nil or g[1] == nil then
            return nil
        end
        list[i] = { at = g[1].translation, up = row:get("ChildOf") }
    end
    for i, j in ipairs(list) do
        for k, other in ipairs(rows) do
            if k ~= i and j.up ~= nil and other:id() == j.up then
                j.parent = k
                break
            end
        end
    end
    local function reach(i)
        local j = list[i]
        if j.reach == nil then
            if j.parent == nil then
                j.reach, j.root = 0, i
            else
                local up = reach(j.parent)
                j.reach, j.root = up + Vec3.distance(j.at, list[j.parent].at), list[j.parent].root
            end
        end
        return j.reach
    end
    for i in ipairs(list) do
        reach(i)
    end
    return list
end

-- The box: the bind box joined with, around each root joint, the longest chain from it and the skin,
-- measured in the bind pose.
local function grow(mesh, rest, list)
    local longest = {}
    for _, j in ipairs(list) do
        longest[j.root] = math.max(longest[j.root] or 0, j.reach)
    end
    local skin = 0
    for root in pairs(longest) do
        local far = 0
        for _, j in ipairs(list) do
            if j.root == root then far = math.max(far, Vec3.distance(j.at, list[root].at)) end
        end
        for _, sx in ipairs({ -1, 1 }) do
            for _, sy in ipairs({ -1, 1 }) do
                for _, sz in ipairs({ -1, 1 }) do
                    local corner = out_of(mesh, {
                        x = rest.center.x + sx * rest.half_extents.x,
                        y = rest.center.y + sy * rest.half_extents.y,
                        z = rest.center.z + sz * rest.half_extents.z,
                    })
                    skin = math.max(skin, Vec3.distance(corner, list[root].at) - far)
                end
            end
        end
    end
    local lo = Vec3.sub(rest.center, rest.half_extents)
    local hi = Vec3.add(rest.center, rest.half_extents)
    local m = mesh.matrix3
    local unit = { x = Vec3.length(m.x_axis), y = Vec3.length(m.y_axis), z = Vec3.length(m.z_axis) }
    for root, chain in pairs(longest) do
        local c = into(mesh, list[root].at)
        local r = chain + skin
        local h = { x = r / unit.x, y = r / unit.y, z = r / unit.z }
        lo = Vec3.min(lo, Vec3.sub(c, h))
        hi = Vec3.max(hi, Vec3.add(c, h))
    end
    return { center = Vec3.mul(Vec3.add(lo, hi), { x = 0.5, y = 0.5, z = 0.5 }),
        half_extents = Vec3.mul(Vec3.sub(hi, lo), { x = 0.5, y = 0.5, z = 0.5 }) }
end

local function grow_mesh(m, nodes, helper, commands)
    local joints = m:get("SkinnedMesh").joints
    local list = skeleton(helper, joints, nodes:iter_many(joints))
    local g = helper:compute_global_transform(m:id())
    if list == nil or g == nil or g[1] == nil then
        print(string.format("[animation/bounds] %s: its skeleton is not all there, so its box stays the bind pose's", tostring(m:id())))
        return
    end
    local rest = m:get("Aabb")
    commands:entity(m:id()):insert({
        Aabb = grow(g[1], rest, list),
        ["animation/bounds/rest"] = { center = rest.center, half_extents = rest.half_extents },
    })
end

-- A mesh arriving under a model, and a model's meshes not yet grown when the model gets its carrier
-- (this mod loaded or reloaded after they came).
app:add_systems(Update, {
    Query[{ added = { "SkinnedMesh" }, with = { "Aabb" }, without = { "animation/bounds/rest" } }],
    Query[{ added = { "animation/bounds" } }],
    Query[{ with = { "animation/bounds" } }],
    Query[{ with = { "SkinnedMesh", "Aabb" }, without = { "animation/bounds/rest" } }],
    Query[{ with = { "Transform" }, optional = { "ChildOf" } }],
    TransformHelper,
    Commands,
}, function(arrived, carried, models, bare, nodes, helper, commands)
    for _, m in ipairs(arrived:iter()) do
        if models:iter_many(models:iter_ancestors(m:id()))[1] ~= nil then
            grow_mesh(m, nodes, helper, commands)
        end
    end
    for _, model in ipairs(carried:iter()) do
        for _, m in ipairs(bare:iter_many(bare:iter_descendants(model:id()))) do
            grow_mesh(m, nodes, helper, commands)
        end
    end
end):in_set("animation/bounds/grow")

-- The carrier taken off a model that stays: its meshes get back the boxes the loader gave them.
app:add_systems(First, {
    Query[{ removed = { "animation/bounds" } }],
    Query[{ with = { "animation/bounds/rest" } }],
    Commands,
}, function(removed, grown, commands)
    for _, model in ipairs(removed:iter()) do
        for _, m in ipairs(grown:iter_many(grown:iter_descendants(model:id()))) do
            local rest = m:get("animation/bounds/rest")
            commands:entity(m:id()):try_insert({ Aabb = { center = rest.center, half_extents = rest.half_extents } })
            commands:entity(m:id()):try_remove("animation/bounds/rest")
        end
    end
end):in_set("animation/bounds/removed")
