-- A ragdoll's bodies, chosen and shaped from a skinned model: plain math on plain values, for
-- `client/init.lua` and the suites. Nothing here touches the world.
--
-- Plan.from_mesh(model, tune) = <the plan, or nil when no vertex is skinned>, with
-- model = {
--     joints = { [j] = { name, parent = <j of the nearest joint above, nil at a top> } },
--     meshes = { {
--         positions = { { x, y, z } } = <each vertex at bind, in the mesh's space>,
--         indices = { { a, b, c, d } } = <each vertex's four joints, 0-based in the mesh's skin>,
--         weights = { { a, b, c, d } },
--         joints = { [k] = <j of the skin's k-th joint, 1-based> },
--         poses = { [k] = <the skin's k-th inverse bind pose, a Mat4 as Lua reads one> },
--     } },
-- }
--
-- Plan.from_skeleton(joints, tune) = the plan with no mesh to read, each joint also carrying
-- `world` = { translation, rotation, scale } as it stands: a body to each child, a quarter as thick
-- as it is long.
--
-- A plan = {
--     bodies = { {
--         joint = <j>, name = <the bone's name>, up = <the body above, an index into bodies; nil at
--             a top>,
--         tip = <the far end of the span its capsule fills, in the bone's own space, from the bone's
--             head; the capsule's rounded ends meet the head and the tip>,
--         radius = <in the bone's own units>,
--         shapes = { { head, tip, radius } } = <more capsules on the same body, in the bone's own
--             space from its head: a merged branch lying outside the body's capsule (a thumb)>,
--         count = <the vertices it carries, its own and those of the bones merged into it>,
--         rest = <the bone's rotation at bind, in the model's space; nil from the skeleton or where
--             no skin binds it>,
--     } } = <a body after the one above it>,
--     size = <the model's longest extent at bind>, vertices = <all of them>, source = "mesh" | "skeleton",
-- }
--
-- Which bones get a body: a bone holding at least `tune.share` of the model's vertices, and at least
-- `tune.min_length` of its size long, from its head to the next joint it continues to (at a leaf,
-- the far end of its vertices). Otherwise its vertices join the bone above, so fingers lengthen a
-- forearm. A bone half that long keeps a body too when it turns from the bone above by more than
-- `tune.turn` (a foot under a shin), as its vertices would lie far off the line of the body above.
-- A bone long enough that runs on to a bone with a body keeps one whatever its share (an upper arm
-- whose skin is mostly on its twist bones), so the body above it never reaches past the joint.
-- Past `tune.max_bodies`, the body carrying fewest vertices joins the one above, again and
-- again. A bone with no vertex of its own or merged gets none; the bodies below it hang from the body
-- above it, or are tops.
--
-- The capsule: from the bone's head to the body below it that it continues straightest to (at a
-- top, the heaviest), its radius the `tune.percentile` of its vertices' distances from that
-- segment. A body with none below it runs toward the joint it continues to (or its vertices' middle)
-- and as far as its vertices go. Its vertices are those of its bone and of the merged bones it runs
-- straight on through; a merged branch off that line (a thumb, the other fingers) joins them when
-- its vertices lie within the capsule, and otherwise gets a capsule of its own on the same body,
-- from its head as far as its vertices go.

local Plan = {}

local function sub(a, b) return { x = a.x - b.x, y = a.y - b.y, z = a.z - b.z } end
local function add(a, b) return { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z } end
local function scale(a, k) return { x = a.x * k, y = a.y * k, z = a.z * k } end
local function dot(a, b) return a.x * b.x + a.y * b.y + a.z * b.z end
local function length(a) return math.sqrt(dot(a, a)) end
local function unit(a)
    local l = length(a)
    if l < 1e-9 then return nil end
    return scale(a, 1 / l)
end

-- An affine Mat4 (columns `x_axis` .. `w_axis`) applied to a point.
local function apply(m, x, y, z)
    local cx, cy, cz, cw = m.x_axis, m.y_axis, m.z_axis, m.w_axis
    return cx.x * x + cy.x * y + cz.x * z + cw.x,
        cx.y * x + cy.y * y + cz.y * z + cw.y,
        cx.z * x + cy.z * y + cz.z * z + cw.z
end

-- An affine Mat4's inverse, as columns.
local function invert(m)
    local a, b, c = m.x_axis.x, m.y_axis.x, m.z_axis.x
    local d, e, f = m.x_axis.y, m.y_axis.y, m.z_axis.y
    local g, h, i = m.x_axis.z, m.y_axis.z, m.z_axis.z
    local A, B, C = e * i - f * h, -(d * i - f * g), d * h - e * g
    local det = a * A + b * B + c * C
    if math.abs(det) < 1e-20 then return nil end
    local k = 1 / det
    -- the inverse's rows
    local r1 = { A * k, -(b * i - c * h) * k, (b * f - c * e) * k }
    local r2 = { B * k, (a * i - c * g) * k, -(a * f - c * d) * k }
    local r3 = { C * k, -(a * h - b * g) * k, (a * e - b * d) * k }
    local t = m.w_axis
    local tx = -(r1[1] * t.x + r1[2] * t.y + r1[3] * t.z)
    local ty = -(r2[1] * t.x + r2[2] * t.y + r2[3] * t.z)
    local tz = -(r3[1] * t.x + r3[2] * t.y + r3[3] * t.z)
    return {
        x_axis = { x = r1[1], y = r2[1], z = r3[1], w = 0 },
        y_axis = { x = r1[2], y = r2[2], z = r3[2], w = 0 },
        z_axis = { x = r1[3], y = r2[3], z = r3[3], w = 0 },
        w_axis = { x = tx, y = ty, z = tz, w = 1 },
    }
end

-- How much a Mat4 scales a length (taken as even on every axis).
local function stretch(m)
    local function l(c) return math.sqrt(c.x * c.x + c.y * c.y + c.z * c.z) end
    return (l(m.x_axis) + l(m.y_axis) + l(m.z_axis)) / 3
end

-- A rotation, scale and translation as a Mat4's columns.
local function matrix(t)
    local q, s, p = t.rotation, t.scale or { x = 1, y = 1, z = 1 }, t.translation
    local x, y, z, w = q.x, q.y, q.z, q.w
    return {
        x_axis = { x = (1 - 2 * (y * y + z * z)) * s.x, y = (2 * (x * y + w * z)) * s.x, z = (2 * (x * z - w * y)) * s.x, w = 0 },
        y_axis = { x = (2 * (x * y - w * z)) * s.y, y = (1 - 2 * (x * x + z * z)) * s.y, z = (2 * (y * z + w * x)) * s.y, w = 0 },
        z_axis = { x = (2 * (x * z + w * y)) * s.z, y = (2 * (y * z - w * x)) * s.z, z = (1 - 2 * (x * x + y * y)) * s.z, w = 0 },
        w_axis = { x = p.x, y = p.y, z = p.z, w = 1 },
    }
end

-- An affine Mat4's rotation as a quaternion, its scale taken out.
local function rotation_of(m)
    local function u(c)
        local l = math.sqrt(c.x * c.x + c.y * c.y + c.z * c.z)
        if l < 1e-12 then return nil end
        return c.x / l, c.y / l, c.z / l
    end
    local m00, m10, m20 = u(m.x_axis)
    local m01, m11, m21 = u(m.y_axis)
    local m02, m12, m22 = u(m.z_axis)
    if m00 == nil or m01 == nil or m02 == nil then return nil end
    local x, y, z, w
    local trace = m00 + m11 + m22
    if trace > 0 then
        local s = math.sqrt(trace + 1) * 2
        w, x, y, z = 0.25 * s, (m21 - m12) / s, (m02 - m20) / s, (m10 - m01) / s
    elseif m00 > m11 and m00 > m22 then
        local s = math.sqrt(1 + m00 - m11 - m22) * 2
        w, x, y, z = (m21 - m12) / s, 0.25 * s, (m01 + m10) / s, (m02 + m20) / s
    elseif m11 > m22 then
        local s = math.sqrt(1 + m11 - m00 - m22) * 2
        w, x, y, z = (m02 - m20) / s, (m01 + m10) / s, 0.25 * s, (m12 + m21) / s
    else
        local s = math.sqrt(1 + m22 - m00 - m11) * 2
        w, x, y, z = (m10 - m01) / s, (m02 + m20) / s, (m12 + m21) / s, 0.25 * s
    end
    local l = math.sqrt(x * x + y * y + z * z + w * w)
    return { x = x / l, y = y / l, z = z / l, w = w / l }
end

local function qmul(a, b)
    return {
        x = a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
        y = a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
        z = a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
        w = a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
    }
end
local function qinv(q) return { x = -q.x, y = -q.y, z = -q.z, w = q.w } end

-- How far a bone has turned about `axis` (in its own space, a unit vector) from its rest, measured
-- against the bone above it: `rest_up` and `rest` the two bones' rotations at rest, `now_up` and
-- `now` as they stand, all in any one space each pair shares. Radians in (-pi, pi], right-handed
-- about the axis.
function Plan.fold(rest_up, rest, now_up, now, axis)
    local delta = qmul(qinv(qmul(qinv(rest_up), rest)), qmul(qinv(now_up), now))
    local along = delta.x * axis.x + delta.y * axis.y + delta.z * axis.z
    local angle = 2 * math.atan(along, delta.w)
    if angle > math.pi then angle = angle - 2 * math.pi end
    if angle <= -math.pi then angle = angle + 2 * math.pi end
    return angle
end

-- A joint's limits as a game or a model writes them, in the one form the ragdoll reads, or nil when
-- they are neither: `{ axis, limits = { min, max } }` (a hinge; `axis` as `{ x = .., y = .., z = .. }`
-- or a list of three, as a Blender custom property gives it) or `{ x, y, z }`, each `{ min, max }`
-- (a ball; an axis left out is the cone's).
function Plan.joint(spec)
    if type(spec) ~= "table" then return nil end
    local function pair(v)
        if type(v) == "table" and type(v[1]) == "number" and type(v[2]) == "number" and v[1] <= v[2] then
            return { v[1], v[2] }
        end
    end
    if spec.axis ~= nil then
        local a = spec.axis
        if type(a) ~= "table" then return nil end
        local x, y, z = a.x or a[1], a.y or a[2], a.z or a[3]
        if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then return nil end
        local axis = unit({ x = x, y = y, z = z })
        local limits = pair(spec.limits)
        if axis == nil or limits == nil then return nil end
        return { axis = axis, limits = limits }
    end
    local ball, any = {}, false
    for _, k in ipairs({ "x", "y", "z" }) do
        if spec[k] ~= nil then
            ball[k] = pair(spec[k])
            if ball[k] == nil then return nil end
            any = true
        end
    end
    return any and ball or nil
end

-- A point's distance from the segment a..b, in plain numbers (it runs once per vertex).
local function from_segment(p, a, b)
    local abx, aby, abz = b.x - a.x, b.y - a.y, b.z - a.z
    local px, py, pz = p.x - a.x, p.y - a.y, p.z - a.z
    local l2 = abx * abx + aby * aby + abz * abz
    local k = 0
    if l2 > 1e-12 then
        k = (px * abx + py * aby + pz * abz) / l2
        if k < 0 then k = 0 elseif k > 1 then k = 1 end
    end
    local dx, dy, dz = px - abx * k, py - aby * k, pz - abz * k
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function percentile(list, q)
    if #list == 0 then return 0 end
    table.sort(list)
    return list[math.max(1, math.min(#list, math.ceil(q * #list)))]
end

-- The joints parents first, and each joint's children, by `parent[j]` (nil at a top; false for a
-- joint left out).
local function tree(joints, parent)
    local children, order, tops = {}, {}, {}
    for j = 1, #joints do children[j] = {} end
    for j = 1, #joints do
        if parent[j] then
            local list = children[parent[j]]
            list[#list + 1] = j
        elseif parent[j] == nil then
            tops[#tops + 1] = j
        end
    end
    local function walk(j)
        order[#order + 1] = j
        for _, c in ipairs(children[j]) do walk(c) end
    end
    for _, j in ipairs(tops) do walk(j) end
    return children, order
end

-- The choice and shape shared by both sources. `origin[j]` is each joint's head in the common space,
-- `points[j]` its vertices there, `local_of[j]` the Mat4 from the common space into the joint's own.
local function shape(joints, origin, points, local_of, total, size, tune, source)
    local parent = {}
    for j, joint in ipairs(joints) do parent[j] = joint.parent and joints[joint.parent] and joint.parent or nil end
    -- a top carrying less than the share with one bone below (an Unreal `root` on the floor) is
    -- left out, its vertices and the top passed to that bone
    local children = tree(joints, parent)
    if source == "mesh" then
        for j = 1, #joints do
            local k = j
            while parent[k] == nil and #points[k] < tune.share * total and #children[k] == 1 do
                parent[k] = false
                local below = children[k][1]
                for _, p in ipairs(points[k]) do points[below][#points[below] + 1] = p end
                points[k] = {}
                k = below
                parent[k] = nil
            end
        end
    end
    local order
    children, order = tree(joints, parent)

    local weight = {}
    for i = #order, 1, -1 do
        local j = order[i]
        local w = #points[j]
        for _, c in ipairs(children[j]) do w = w + weight[c] end
        weight[j] = w
    end

    -- the one of `among` the bone continues straightest to from the bone above (of those about as
    -- straight, the heaviest: a forearm over a twist bone halfway along), or at a top the heaviest
    local function next_of(j, among)
        local from = parent[j] and unit(sub(origin[j], origin[parent[j]]))
        local straightest = -math.huge
        if from then
            for _, c in ipairs(among) do
                local way = unit(sub(origin[c], origin[j]))
                if way then straightest = math.max(straightest, dot(way, from)) end
            end
        end
        local best
        for _, c in ipairs(among) do
            local way = unit(sub(origin[c], origin[j]))
            if way and (not from or dot(way, from) >= straightest - 0.02) and (best == nil or weight[c] > weight[best]) then
                best = c
            end
        end
        return best
    end

    -- the way a bone with no joint ahead points: toward its vertices' middle, else on from above
    local function onward(j, list)
        if #list > 0 then
            local mx, my, mz = 0, 0, 0
            for _, p in ipairs(list) do mx, my, mz = mx + p.x, my + p.y, mz + p.z end
            local n = #list
            local way = unit(sub({ x = mx / n, y = my / n, z = mz / n }, origin[j]))
            if way then return way end
        end
        return parent[j] and unit(sub(origin[j], origin[parent[j]])) or { x = 0, y = 1, z = 0 }
    end

    local function reach(j, way, list)
        local o, far = origin[j], 0
        local wx, wy, wz = way.x, way.y, way.z
        for _, p in ipairs(list) do
            local d = (p.x - o.x) * wx + (p.y - o.y) * wy + (p.z - o.z) * wz
            if d > far then far = d end
        end
        return far
    end

    -- each bone's length, and how far it turns from the bone above (radians)
    local long, turn, ahead = {}, {}, {}
    for j = 1, #joints do
        local c = next_of(j, children[j])
        ahead[j] = c
        local way
        if c then
            long[j] = length(sub(origin[c], origin[j]))
            way = unit(sub(origin[c], origin[j]))
        else
            way = onward(j, points[j])
            long[j] = reach(j, way, points[j])
        end
        local from = parent[j] and unit(sub(origin[j], origin[parent[j]]))
        turn[j] = from and way and math.acos(math.max(-1, math.min(1, dot(from, way)))) or 0
    end

    -- which bones keep a body, children first, so a merged bone's vertices count toward the one above;
    -- a long bone that runs on to a body keeps one at any share, or the body above would reach past
    -- the joint between them
    local count, body = {}, {}
    for j = 1, #joints do count[j] = #points[j] end
    for i = #order, 1, -1 do
        local j = order[i]
        local n = count[j]
        local p = parent[j]
        if p == nil then
            body[j] = n > 0 or source == "skeleton"
        elseif source == "skeleton" then
            body[j] = long[j] >= tune.min_length * size and #children[j] > 0
        elseif n > 0 and ((n >= tune.share * total and (long[j] >= tune.min_length * size
            or (long[j] >= tune.min_length * size / 2 and turn[j] > tune.turn)))
            or (long[j] >= tune.min_length * size and ahead[j] and body[ahead[j]])) then
            body[j] = true
        else
            count[p] = count[p] + n
        end
    end
    local function body_above(j)
        local p = parent[j]
        while p and not body[p] do p = parent[p] end
        return p
    end
    -- past the cap, the body carrying fewest joins the one above
    while true do
        local n, least = 0, nil
        for j = 1, #joints do
            if body[j] then
                n = n + 1
                if body_above(j) and (least == nil or count[j] < count[least]) then least = j end
            end
        end
        if n <= tune.max_bodies or least == nil then break end
        body[least] = false
        local up = body_above(least)
        count[up] = count[up] + count[least]
    end

    local function spread(list, a, b)
        local d = {}
        for k, p in ipairs(list) do d[k] = from_segment(p, a, b) end
        return percentile(d, tune.percentile)
    end
    local function outside(list, a, b, r)
        local n = 0
        for _, p in ipairs(list) do
            if from_segment(p, a, b) > r then n = n + 1 end
        end
        return #list > 0 and n / #list or 0
    end
    -- a bone's vertices and those of the bones below it that have no body
    local function gather(j, into)
        for _, p in ipairs(points[j]) do into[#into + 1] = p end
        for _, c in ipairs(children[j]) do
            if not body[c] then gather(c, into) end
        end
        return into
    end
    local function merged(k)
        local list = {}
        for _, c in ipairs(children[k]) do
            if not body[c] then list[#list + 1] = c end
        end
        return list
    end
    -- a stretch from a head along the way it goes, as far as its vertices go
    local function span(j, list, ahead)
        local way = ahead and unit(sub(origin[ahead], origin[j])) or onward(j, list)
        return add(origin[j], scale(way, reach(j, way, list)))
    end

    local bodies, index = {}, {}
    for _, j in ipairs(order) do
        if body[j] then
            local m = local_of[j]
            local ax, ay, az = apply(m, origin[j].x, origin[j].y, origin[j].z)
            local function here(p)
                local x, y, z = apply(m, p.x, p.y, p.z)
                return { x = x - ax, y = y - ay, z = z - az }
            end
            local kids = {}
            for _, c in ipairs(order) do
                if body[c] and body_above(c) == j then kids[#kids + 1] = c end
            end
            -- the line: the bone and the merged bones it runs straight on through (a hand and its
            -- middle finger past a forearm); the merged bones off it are branches
            local line, on = { j }, { [j] = true }
            local k = j
            while true do
                local c = next_of(k, merged(k))
                if c == nil or turn[c] > tune.turn then break end
                line[#line + 1], on[c] = c, true
                k = c
            end
            local main, branches = {}, {}
            for _, l in ipairs(line) do
                for _, p in ipairs(points[l]) do main[#main + 1] = p end
                for _, c in ipairs(merged(l)) do
                    if not on[c] then branches[#branches + 1] = { root = c, list = gather(c, {}) } end
                end
            end
            local a = origin[j]
            local ahead = next_of(j, kids)
            local leaf = not (ahead and length(sub(origin[ahead], a)) > 1e-6)
            local b = leaf and span(j, main, line[2] or next_of(j, children[j])) or origin[ahead]
            local radius
            local shapes = {}
            if source == "skeleton" then
                radius = leaf and 0.05 * size or 0.25 * length(sub(b, a))
            else
                -- a branch lying within the line's capsule joins it (fingers alongside the middle
                -- one); one lying outside it (a thumb) gets a capsule of its own on the same body
                radius = #main > 0 and spread(main, a, b) or nil
                for _, branch in ipairs(branches) do
                    if radius and outside(branch.list, a, b, radius) > 1 - tune.percentile then
                        local head = origin[branch.root]
                        local tip = span(branch.root, branch.list, next_of(branch.root, merged(branch.root)))
                        local r = math.max(spread(branch.list, head, tip), 0.005 * size)
                        shapes[#shapes + 1] = { head = here(head), tip = here(tip), radius = r * stretch(m) }
                    else
                        for _, p in ipairs(branch.list) do main[#main + 1] = p end
                    end
                end
                if leaf then b = span(j, main, line[2] or next_of(j, children[j])) end
                radius = #main > 0 and spread(main, a, b) or 0.05 * size
            end
            radius = math.max(radius, 0.005 * size)
            bodies[#bodies + 1] = {
                joint = j,
                name = joints[j].name,
                up = body_above(j) and index[body_above(j)],
                tip = here(b),
                radius = radius * stretch(m),
                shapes = shapes,
                count = count[j],
            }
            index[j] = #bodies
        end
    end
    return { bodies = bodies, size = size, vertices = total, source = source }
end

function Plan.from_mesh(model, tune)
    local joints = model.joints
    local bind, unbind = {}, {}
    for _, m in ipairs(model.meshes) do
        for k, j in pairs(m.joints) do
            if bind[j] == nil and m.poses[k] then
                local inverse = invert(m.poses[k])
                if inverse then bind[j], unbind[j] = inverse, m.poses[k] end
            end
        end
    end
    local points, origin = {}, {}
    for j = 1, #joints do
        points[j] = {}
        local b = bind[j]
        origin[j] = b and { x = b.w_axis.x, y = b.w_axis.y, z = b.w_axis.z }
    end
    local lo = { x = math.huge, y = math.huge, z = math.huge }
    local hi = { x = -math.huge, y = -math.huge, z = -math.huge }
    local total = 0
    for _, m in ipairs(model.meshes) do
        local positions, indices, weights, poses = m.positions, m.indices, m.weights, m.poses
        for v = 1, #positions do
            local w, ji = weights[v], indices[v]
            local best, most = 1, -1
            for k = 1, 4 do
                if w[k] > most then best, most = k, w[k] end
            end
            local k = ji[best] + 1
            local j = m.joints[k]
            if j and poses[k] and bind[j] then
                local p = positions[v]
                local x, y, z = apply(poses[k], p[1], p[2], p[3])
                x, y, z = apply(bind[j], x, y, z)
                local list = points[j]
                list[#list + 1] = { x = x, y = y, z = z }
                total = total + 1
                if x < lo.x then lo.x = x end
                if y < lo.y then lo.y = y end
                if z < lo.z then lo.z = z end
                if x > hi.x then hi.x = x end
                if y > hi.y then hi.y = y end
                if z > hi.z then hi.z = z end
            end
        end
    end
    if total == 0 then return nil end
    -- a joint no skin binds sits at its parent's head, carrying nothing
    local up = {}
    for j, joint in ipairs(joints) do up[j] = joint.parent end
    for _, j in ipairs(select(2, tree(joints, up))) do
        if origin[j] == nil then
            local p = joints[j].parent
            origin[j] = p and origin[p] or { x = 0, y = 0, z = 0 }
            unbind[j] = p and unbind[p] or { x_axis = { x = 1, y = 0, z = 0 }, y_axis = { x = 0, y = 1, z = 0 },
                z_axis = { x = 0, y = 0, z = 1 }, w_axis = { x = 0, y = 0, z = 0 } }
        end
    end
    local size = math.max(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z)
    local plan = shape(joints, origin, points, unbind, total, size, tune, "mesh")
    for _, body in ipairs(plan.bodies) do
        body.rest = bind[body.joint] and rotation_of(bind[body.joint])
    end
    return plan
end

function Plan.from_skeleton(joints, tune)
    local origin, points, local_of = {}, {}, {}
    local lo = { x = math.huge, y = math.huge, z = math.huge }
    local hi = { x = -math.huge, y = -math.huge, z = -math.huge }
    for j, joint in ipairs(joints) do
        local p = joint.world.translation
        origin[j] = { x = p.x, y = p.y, z = p.z }
        points[j] = {}
        local_of[j] = invert(matrix(joint.world)) or matrix({ translation = { x = -p.x, y = -p.y, z = -p.z },
            rotation = { x = 0, y = 0, z = 0, w = 1 } })
        lo = { x = math.min(lo.x, p.x), y = math.min(lo.y, p.y), z = math.min(lo.z, p.z) }
        hi = { x = math.max(hi.x, p.x), y = math.max(hi.y, p.y), z = math.max(hi.z, p.z) }
    end
    if #joints == 0 then return nil end
    local size = math.max(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z, 1e-3)
    return shape(joints, origin, points, local_of, 0, size, tune, "skeleton")
end

return Plan
