-- Simpler versions of a triangle mesh, by collapsing the edge that changes the shape least, over and
-- over (quadric error). Plain functions on plain data, no engine calls, so the work can be paced
-- and its state kept anywhere.
--
-- The geometry is written on numbers, not Bevy's `Vec3`: the mod standard's exception for a loop over
-- every vertex or triangle, where `Vec3` calls were about 35 times slower.
--
-- local s = Simplify.new(positions, indices, { 0.5, 0.25, 0.1 }, { uvs, colours })
-- repeat until Simplify.step(s, 2000)   -- the setup too: `new` does no work
-- s.levels: { { indices, vertices, normals, triangles, error }, ... }, one for each fraction reached
-- Simplify.distances(errors, pixel, merge): where each level is drawn from, and which are kept
--
-- `positions` is a list of { x, y, z }, or flat (below); `indices` a flat list of 0-based vertex
-- indices, three to a triangle. A level's `vertices` lists, 0-based, the original vertex each of its vertices takes its
-- position and attributes from, `normals` the one it takes its normal and tangent from (the same
-- but for a vertex the level made), and its `indices` index those lists: a level reuses the mesh's
-- own values and nothing is interpolated. `error` is in the mesh's units: the largest distance from
-- an original corner to the level.
--
-- `looks`, optional, lists per-vertex lists of values (texture coordinates, colours): two vertices
-- at one place with the same values in all of them differ only in normal, a hard edge, and not in
-- look. Without it every vertex is its own look.
--
-- A list of values may be flat instead: `{ width = k, n = vertices, v1a, v1b, .., v2a, .. }`, k
-- numbers to a vertex one after another (width 0: one number each, the list itself). A mesh's
-- attributes kept this way are a few tables, not one for each vertex, which every garbage
-- collection would walk while the mesh is in hand.
--
-- Corners at one place are one point for the shape; each vertex keeps its own attributes, so a
-- point with several vertices sits on a seam (texture or hard edge). A collapse moves a point onto
-- a neighbour, and each of its vertices onto that neighbour's vertex on its own side of the seam.
-- A vertex with none there, on a hard edge (a flat-shaded mesh has one at every corner), becomes a
-- new vertex: the neighbour's position and look on its own side, and its own normal, so the edge
-- stays hard. Without `looks`, or with no vertex of its look on the neighbour, the collapse is
-- refused. An open border point moves only along its border, onto a
-- neighbour in line with it, so a border shared with another mesh never opens. A collapse that
-- would turn a triangle more than 60 degrees, or lay it on another, is refused.

local Simplify = {}

-- The quadric of the plane through `(x, y, z)` with unit normal `(a, b, c)`, times `w`, added to
-- point `p`'s ten coefficients.
local function add_plane(q, p, a, b, c, x, y, z, w)
    local d = -(a * x + b * y + c * z)
    local o = 10 * p
    q[o + 1] = q[o + 1] + w * a * a
    q[o + 2] = q[o + 2] + w * a * b
    q[o + 3] = q[o + 3] + w * a * c
    q[o + 4] = q[o + 4] + w * a * d
    q[o + 5] = q[o + 5] + w * b * b
    q[o + 6] = q[o + 6] + w * b * c
    q[o + 7] = q[o + 7] + w * b * d
    q[o + 8] = q[o + 8] + w * c * c
    q[o + 9] = q[o + 9] + w * c * d
    q[o + 10] = q[o + 10] + w * d * d
end

-- The error of points `p` and `r` together at `(x, y, z)`.
local function error_at(q, p, r, x, y, z)
    local o, u = 10 * p, 10 * r
    local a2, ab, ac, ad = q[o + 1] + q[u + 1], q[o + 2] + q[u + 2], q[o + 3] + q[u + 3], q[o + 4] + q[u + 4]
    local b2, bc, bd = q[o + 5] + q[u + 5], q[o + 6] + q[u + 6], q[o + 7] + q[u + 7]
    local c2, cd, d2 = q[o + 8] + q[u + 8], q[o + 9] + q[u + 9], q[o + 10] + q[u + 10]
    local e = a2 * x * x + 2 * ab * x * y + 2 * ac * x * z + 2 * ad * x
        + b2 * y * y + 2 * bc * y * z + 2 * bd * y
        + c2 * z * z + 2 * cd * z + d2
    return e > 0 and e or 0
end

-- The squared distance from `(x, y, z)` to the triangle `a b c`, each a point index into `px`,
-- `py`, `pz` (Ericson, Real-Time Collision Detection, 5.1.5).
local function distance2(px, py, pz, x, y, z, a, b, c)
    local ax, ay, az = px[a], py[a], pz[a]
    local abx, aby, abz = px[b] - ax, py[b] - ay, pz[b] - az
    local acx, acy, acz = px[c] - ax, py[c] - ay, pz[c] - az
    local apx, apy, apz = x - ax, y - ay, z - az
    local d1 = abx * apx + aby * apy + abz * apz
    local d2 = acx * apx + acy * apy + acz * apz
    local qx, qy, qz
    if d1 <= 0 and d2 <= 0 then
        qx, qy, qz = ax, ay, az
    else
        local bpx, bpy, bpz = x - px[b], y - py[b], z - pz[b]
        local d3 = abx * bpx + aby * bpy + abz * bpz
        local d4 = acx * bpx + acy * bpy + acz * bpz
        local cpx, cpy, cpz = x - px[c], y - py[c], z - pz[c]
        local d5 = abx * cpx + aby * cpy + abz * cpz
        local d6 = acx * cpx + acy * cpy + acz * cpz
        local vc, vb, va = d1 * d4 - d3 * d2, d5 * d2 - d1 * d6, d3 * d6 - d5 * d4
        if d3 >= 0 and d4 <= d3 then
            qx, qy, qz = px[b], py[b], pz[b]
        elseif d6 >= 0 and d5 <= d6 then
            qx, qy, qz = px[c], py[c], pz[c]
        elseif vc <= 0 and d1 >= 0 and d3 <= 0 then
            local v = d1 / (d1 - d3)
            qx, qy, qz = ax + v * abx, ay + v * aby, az + v * abz
        elseif vb <= 0 and d2 >= 0 and d6 <= 0 then
            local w = d2 / (d2 - d6)
            qx, qy, qz = ax + w * acx, ay + w * acy, az + w * acz
        elseif va <= 0 and d4 - d3 >= 0 and d5 - d6 >= 0 then
            local w = (d4 - d3) / ((d4 - d3) + (d5 - d6))
            qx, qy, qz = px[b] + w * (px[c] - px[b]), py[b] + w * (py[c] - py[b]), pz[b] + w * (pz[c] - pz[b])
        else
            local denom = 1 / (va + vb + vc)
            local v, w = vb * denom, vc * denom
            qx, qy, qz = ax + abx * v + acx * w, ay + aby * v + acy * w, az + abz * v + acz * w
        end
    end
    local dx, dy, dz = x - qx, y - qy, z - qz
    return dx * dx + dy * dy + dz * dz
end

-- A binary heap of candidate collapses, ordered by cost, in parallel arrays.
local function push(s, cost, from, to)
    local n = s.heap_n + 1
    s.heap_n = n
    local hc, hf, ht, hv, hw = s.hc, s.hf, s.ht, s.hv, s.hw
    local vf, vt = s.ver[from], s.ver[to]
    while n > 1 do
        local up = n // 2
        if hc[up] <= cost then break end
        hc[n], hf[n], ht[n], hv[n], hw[n] = hc[up], hf[up], ht[up], hv[up], hw[up]
        n = up
    end
    hc[n], hf[n], ht[n], hv[n], hw[n] = cost, from, to, vf, vt
end

local function pop(s)
    local hc, hf, ht, hv, hw = s.hc, s.hf, s.ht, s.hv, s.hw
    local cost, from, to, vf, vt = hc[1], hf[1], ht[1], hv[1], hw[1]
    local n = s.heap_n
    local lc, lf, lt, lv, lw = hc[n], hf[n], ht[n], hv[n], hw[n]
    hc[n], hf[n], ht[n], hv[n], hw[n] = nil, nil, nil, nil, nil
    n = n - 1
    s.heap_n = n
    if n > 0 then
        local i = 1
        while true do
            local l = 2 * i
            if l > n then break end
            if l < n and hc[l + 1] < hc[l] then l = l + 1 end
            if hc[l] >= lc then break end
            hc[i], hf[i], ht[i], hv[i], hw[i] = hc[l], hf[l], ht[l], hv[l], hw[l]
            i = l
        end
        hc[i], hf[i], ht[i], hv[i], hw[i] = lc, lf, lt, lv, lw
    end
    return cost, from, to, vf, vt
end

-- Collapsing makes no garbage: the tables a candidate needs are kept in the state and emptied
-- for the next, as a mesh's state is large and every garbage collection walks all of it.
local function clear(t)
    for k in pairs(t) do t[k] = nil end
    return t
end

-- The state only: every part of the work, the setup too, is done by `step`, so a large mesh is
-- spread over frames from the start.
function Simplify.new(positions, indices, fractions, looks)
    return {
        positions = positions, indices = indices, fractions = fractions,
        looks = looks, look = looks and {} or nil, interned = {}, buf = {},
        nv = positions.n or #positions, made = {},
        phase = "weld", at = 0,
        np = 0, nt = 0, live = 0,
        vp = {}, px = {}, py = {}, pz = {}, pverts = {}, welded = {},
        tv = {}, alive = {}, ptris = {}, q = {},
        parent = {}, ver = {}, palive = {},
        edges = {}, edge_keys = {},
        seen = {}, onto = {}, side = {}, near = {}, border = {},
        hc = {}, hf = {}, ht = {}, hv = {}, hw = {}, heap_n = 0,
        next_target = 1, levels = {},
    }
end

-- The original vertices vertex `v` takes its position and look, and its normal, from.
local function source(s, v)
    local m = s.made[v]
    if m then return m[1], m[2] end
    return v, v
end

-- Vertex `v`'s look: equal for two vertices at one place that differ only in normal.
local function look_of(s, v)
    local m = s.made[v]
    if m then v = m[1] end
    local look = s.look
    return look and look[v] or v
end

-- Setting up, a vertex, triangle or edge at a time; answers the units left.
local setup = {}

-- A point for each place; `vp` maps each vertex (1-based) to its point.
function setup.weld(s, units)
    local positions, vp, px, py, pz, pverts, welded, q = s.positions, s.vp, s.px, s.py, s.pz, s.pverts, s.welded, s.q
    local v, nv = s.at, positions.n or #positions
    local flat = positions.width ~= nil
    while units > 0 and v < nv do
        v = v + 1
        units = units - 1
        local x, y, z
        if flat then
            local o = 3 * (v - 1)
            x, y, z = positions[o + 1], positions[o + 2], positions[o + 3]
        else
            local p = positions[v]
            x, y, z = p[1], p[2], p[3]
        end
        local key = string.pack("ddd", x, y, z)
        local id = welded[key]
        if id == nil then
            id = s.np + 1
            s.np = id
            welded[key] = id
            px[id], py[id], pz[id] = x, y, z
            pverts[id] = {}
            s.ptris[id] = {}
            s.parent[id], s.ver[id], s.palive[id] = id, 0, true
            for k = 10 * id + 1, 10 * id + 10 do q[k] = 0 end
        end
        vp[v] = id
        local list = pverts[id]
        list[#list + 1] = v
        if s.looks then
            local buf = clear(s.buf)
            for _, values in ipairs(s.looks) do
                local width = values.width
                if width == nil then
                    for _, c in ipairs(values[v] or {}) do buf[#buf + 1] = c end
                elseif width == 0 then
                    if values[v] ~= nil then buf[#buf + 1] = values[v] end
                else
                    local o = width * (v - 1)
                    for c = o + 1, o + width do
                        if values[c] ~= nil then buf[#buf + 1] = values[c] end
                    end
                end
            end
            local key = string.pack(string.rep("d", #buf), table.unpack(buf))
            local look = s.interned[key]
            if look == nil then look = v s.interned[key] = v end
            s.look[v] = look
        end
    end
    s.at = v
    if v >= nv then
        s.phase, s.at, s.welded, s.positions, s.looks, s.interned = "triangles", 0, nil, nil, nil, nil
    end
    return units
end

-- Each triangle's area-weighted plane on its three points.
function setup.triangles(s, units)
    local indices, vp, px, py, pz, tv, alive, ptris, q = s.indices, s.vp, s.px, s.py, s.pz, s.tv, s.alive, s.ptris, s.q
    local i, ni = s.at, #indices
    while units > 0 and i + 3 <= ni do
        units = units - 1
        local a, b, c = indices[i + 1] + 1, indices[i + 2] + 1, indices[i + 3] + 1
        i = i + 3
        local pa, pb, pc = vp[a], vp[b], vp[c]
        if pa ~= pb and pb ~= pc and pa ~= pc then
            local nt = s.nt + 1
            s.nt = nt
            local o = 3 * nt
            tv[o + 1], tv[o + 2], tv[o + 3] = a, b, c
            alive[nt] = true
            local l = ptris[pa]; l[#l + 1] = nt
            l = ptris[pb]; l[#l + 1] = nt
            l = ptris[pc]; l[#l + 1] = nt
            local ux, uy, uz = px[pb] - px[pa], py[pb] - py[pa], pz[pb] - pz[pa]
            local wx, wy, wz = px[pc] - px[pa], py[pc] - py[pa], pz[pc] - pz[pa]
            local nx, ny, nz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
            local len = math.sqrt(nx * nx + ny * ny + nz * nz)
            if len > 0 then
                local area = len / 2
                nx, ny, nz = nx / len, ny / len, nz / len
                add_plane(q, pa, nx, ny, nz, px[pa], py[pa], pz[pa], area)
                add_plane(q, pb, nx, ny, nz, px[pa], py[pa], pz[pa], area)
                add_plane(q, pc, nx, ny, nz, px[pa], py[pa], pz[pa], area)
            end
        end
    end
    s.at = i
    if i + 3 > ni then
        s.phase, s.at, s.indices, s.live = "edges", 0, nil, s.nt
        s.targets = {}
        for k, f in ipairs(s.fractions) do s.targets[k] = math.floor(s.nt * f) end
    end
    return units
end

-- Every edge once, with its triangle count; an edge is a seam where its two triangles hold
-- vertices of different looks at either end (with no `looks`, different vertices).
function setup.edges(s, units)
    local tv, vp, np, edges, keys = s.tv, s.vp, s.np, s.edges, s.edge_keys
    local t = s.at
    while units > 0 and t < s.nt do
        t = t + 1
        units = units - 1
        local o = 3 * t
        for k = 1, 3 do
            local va, vb = tv[o + k], tv[o + k % 3 + 1]
            local pa, pb = vp[va], vp[vb]
            local key = pa < pb and pa * (np + 1) + pb or pb * (np + 1) + pa
            local e = edges[key]
            if e == nil then
                edges[key] = { t, va, vb, 1 }
                keys[#keys + 1] = key
            else
                e[4] = e[4] + 1
                local a, b = e[2], e[3]
                if vp[a] ~= pa then a, b = b, a end
                if look_of(s, a) ~= look_of(s, va) or look_of(s, b) ~= look_of(s, vb) then e[5] = true end
            end
        end
    end
    s.at = t
    if t >= s.nt then s.phase, s.at = "borders", 0 end
    return units
end

-- Borders and seams resist moving across themselves: a plane along each such edge, standing on its
-- triangle. An edge is a border with one triangle.
function setup.borders(s, units)
    local tv, vp, px, py, pz, q, edges, keys = s.tv, s.vp, s.px, s.py, s.pz, s.q, s.edges, s.edge_keys
    local i = s.at
    while units > 0 and i < #keys do
        i = i + 1
        units = units - 1
        local e = edges[keys[i]]
        if e[4] == 1 or e[5] then
            local o = 3 * e[1]
            local pa, pb, pc = vp[tv[o + 1]], vp[tv[o + 2]], vp[tv[o + 3]]
            local ux, uy, uz = px[pb] - px[pa], py[pb] - py[pa], pz[pb] - pz[pa]
            local wx, wy, wz = px[pc] - px[pa], py[pc] - py[pa], pz[pc] - pz[pa]
            local nx, ny, nz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
            local e1, e2 = vp[e[2]], vp[e[3]]
            local ex, ey, ez = px[e2] - px[e1], py[e2] - py[e1], pz[e2] - pz[e1]
            local cx, cy, cz = ey * nz - ez * ny, ez * nx - ex * nz, ex * ny - ey * nx
            local len = math.sqrt(cx * cx + cy * cy + cz * cz)
            if len > 0 then
                local w = 10 * (ex * ex + ey * ey + ez * ez)
                cx, cy, cz = cx / len, cy / len, cz / len
                add_plane(q, e1, cx, cy, cz, px[e1], py[e1], pz[e1], w)
                add_plane(q, e2, cx, cy, cz, px[e1], py[e1], pz[e1], w)
            end
        end
    end
    s.at = i
    if i >= #keys then s.phase, s.at, s.edges = "candidates", 0, nil end
    return units
end

-- Both directions of every edge, as candidates.
function setup.candidates(s, units)
    local px, py, pz, q, keys, np = s.px, s.py, s.pz, s.q, s.edge_keys, s.np
    local i = s.at
    while units > 0 and i < #keys do
        i = i + 1
        units = units - 1
        local key = keys[i]
        local a, b = key // (np + 1), key % (np + 1)
        push(s, error_at(q, a, b, px[b], py[b], pz[b]), a, b)
        push(s, error_at(q, a, b, px[a], py[a], pz[a]), b, a)
    end
    s.at = i
    if i >= #keys then s.phase, s.at, s.edge_keys = "collapse", 0, nil end
    return units
end

-- Drops the dead triangles from a point's list, in place and in order; one that dies after is
-- skipped where the list is read.
local function compact(list, alive)
    local n = 0
    for i = 1, #list do
        local t = list[i]
        if alive[t] then
            n = n + 1
            list[n] = t
        end
    end
    for i = #list, n + 1, -1 do list[i] = nil end
end

-- The level as it stands: its triangles, the vertices they use, and its error, the largest distance
-- from an original corner to the level. The triangles round the point a corner went into give a
-- first answer, and a grid of the level's triangles finds any nearer within it. In four passes, a
-- triangle or a point at a time; each answers the units left.
local snapshot = {}

-- The level's bounds and area, which size the grid.
function snapshot.bounds(s, units)
    local m = s.snap
    if m == nil then
        m = { minx = math.huge, miny = math.huge, minz = math.huge,
            maxx = -math.huge, maxy = -math.huge, maxz = -math.huge, area = 0 }
        s.snap = m
    end
    local tv, vp, alive, px, py, pz = s.tv, s.vp, s.alive, s.px, s.py, s.pz
    local t = s.at
    while units > 0 and t < s.nt do
        t = t + 1
        units = units - 1
        if alive[t] then
            local o = 3 * t
            local a, b, c = vp[tv[o + 1]], vp[tv[o + 2]], vp[tv[o + 3]]
            m.minx = math.min(m.minx, px[a], px[b], px[c])
            m.miny = math.min(m.miny, py[a], py[b], py[c])
            m.minz = math.min(m.minz, pz[a], pz[b], pz[c])
            m.maxx = math.max(m.maxx, px[a], px[b], px[c])
            m.maxy = math.max(m.maxy, py[a], py[b], py[c])
            m.maxz = math.max(m.maxz, pz[a], pz[b], pz[c])
            local ux, uy, uz = px[b] - px[a], py[b] - py[a], pz[b] - pz[a]
            local wx, wy, wz = px[c] - px[a], py[c] - py[a], pz[c] - pz[a]
            local nx, ny, nz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
            m.area = m.area + math.sqrt(nx * nx + ny * ny + nz * nz) / 2
        end
    end
    s.at = t
    if t >= s.nt then
        m.h = math.max(math.sqrt(m.area / math.max(s.live, 1)) * 2, 1e-9)
        m.nx = math.floor((m.maxx - m.minx) / m.h) + 1
        m.ny = math.floor((m.maxy - m.miny) / m.h) + 1
        m.nz = math.floor((m.maxz - m.minz) / m.h) + 1
        m.cells, m.worst = {}, 0
        s.phase, s.at = "cells", 0
    end
    return units
end

local function cell(v, lo, n, h) return math.max(0, math.min(n - 1, math.floor((v - lo) / h))) end

-- Each live triangle in the grid cells its bounds cover.
function snapshot.cells(s, units)
    local m = s.snap
    local tv, vp, alive, px, py, pz = s.tv, s.vp, s.alive, s.px, s.py, s.pz
    local h, nx, ny, nz, cells = m.h, m.nx, m.ny, m.nz, m.cells
    local t = s.at
    while units > 0 and t < s.nt do
        t = t + 1
        units = units - 1
        if alive[t] then
            local o = 3 * t
            local a, b, c = vp[tv[o + 1]], vp[tv[o + 2]], vp[tv[o + 3]]
            local x0, x1 = cell(math.min(px[a], px[b], px[c]), m.minx, nx, h), cell(math.max(px[a], px[b], px[c]), m.minx, nx, h)
            local y0, y1 = cell(math.min(py[a], py[b], py[c]), m.miny, ny, h), cell(math.max(py[a], py[b], py[c]), m.miny, ny, h)
            local z0, z1 = cell(math.min(pz[a], pz[b], pz[c]), m.minz, nz, h), cell(math.max(pz[a], pz[b], pz[c]), m.minz, nz, h)
            for iz = z0, z1 do
                for iy = y0, y1 do
                    for ix = x0, x1 do
                        local k = ix + nx * (iy + ny * iz)
                        local l = cells[k]
                        if l == nil then l = {} cells[k] = l end
                        l[#l + 1] = t
                    end
                end
            end
        end
    end
    s.at = t
    if t >= s.nt then s.phase, s.at = "measure", 0 end
    return units
end

-- The distance from each original corner that moved to the level.
function snapshot.measure(s, units)
    local m = s.snap
    local tv, vp, alive, px, py, pz = s.tv, s.vp, s.alive, s.px, s.py, s.pz
    local h, nx, ny, nz, cells = m.h, m.nx, m.ny, m.nz, m.cells
    local p = s.at
    while units > 0 and p < s.np do
        p = p + 1
        units = units - 1
        -- The point it has collapsed into, by now, each point on the way pointed straight at it.
        local parent, r = s.parent, p
        while parent[r] ~= r do r = parent[r] end
        local walk = p
        while parent[walk] ~= r do
            local next_walk = parent[walk]
            parent[walk] = r
            walk = next_walk
        end
        if r ~= p then
            local best = math.huge
            local x, y, z = px[p], py[p], pz[p]
            for _, t in ipairs(s.ptris[r]) do
                if alive[t] then
                    local o = 3 * t
                    local d = distance2(px, py, pz, x, y, z, vp[tv[o + 1]], vp[tv[o + 2]], vp[tv[o + 3]])
                    if d < best then best = d end
                end
            end
            if best > m.worst then
                local reach = math.sqrt(best)
                local x0, x1 = cell(x - reach, m.minx, nx, h), cell(x + reach, m.minx, nx, h)
                local y0, y1 = cell(y - reach, m.miny, ny, h), cell(y + reach, m.miny, ny, h)
                local z0, z1 = cell(z - reach, m.minz, nz, h), cell(z + reach, m.minz, nz, h)
                for iz = z0, z1 do
                    for iy = y0, y1 do
                        for ix = x0, x1 do
                            local list = cells[ix + nx * (iy + ny * iz)]
                            if list ~= nil then
                                for _, t in ipairs(list) do
                                    local o = 3 * t
                                    local d = distance2(px, py, pz, x, y, z, vp[tv[o + 1]], vp[tv[o + 2]], vp[tv[o + 3]])
                                    if d < best then best = d end
                                end
                            end
                        end
                    end
                end
                if best > m.worst then m.worst = best end
            end
        end
    end
    s.at = p
    if p >= s.np then
        m.cells, m.slot, m.vertices, m.normals, m.indices = nil, {}, {}, {}, {}
        s.phase, s.at = "compact", 0
    end
    return units
end

-- The vertices the level uses, renumbered; then the level is done and collapsing goes on.
function snapshot.compact(s, units)
    local m = s.snap
    local tv, alive, slot, vertices, normals, indices = s.tv, s.alive, m.slot, m.vertices, m.normals, m.indices
    local t = s.at
    while units > 0 and t < s.nt do
        t = t + 1
        units = units - 1
        if alive[t] then
            local o = 3 * t
            for k = 1, 3 do
                local v = tv[o + k]
                local i = slot[v]
                if i == nil then
                    local from, normal = source(s, v)
                    vertices[#vertices + 1] = from - 1
                    normals[#normals + 1] = normal - 1
                    i = #vertices - 1
                    slot[v] = i
                end
                indices[#indices + 1] = i
            end
        end
    end
    s.at = t
    if t >= s.nt then
        s.error = math.sqrt(m.worst)
        s.levels[#s.levels + 1] = { indices = indices, vertices = vertices, normals = normals, triangles = s.live, error = s.error }
        s.snap = nil
        s.next_target = s.next_target + 1
        s.phase, s.at = "collapse", 0
    end
    return units
end

-- Collapsing until the live count reaches the next target, a candidate at a time. A candidate,
-- point `p` onto point `r`, is planned first: whether `p` may move, and if so the vertex each of
-- `p`'s vertices becomes, one of `r`'s, or, negative, the one of `r`'s a new vertex is made from.
-- The triangles the two share pair each look on `p` with `r`'s vertex on that side; a vertex with
-- no partner takes its look's, so a corner slides along a seam and never across it.
local function collapsing(s, units)
    local tv, vp, alive, q = s.tv, s.vp, s.alive, s.q
    local px, py, pz = s.px, s.py, s.pz
    while units > 0 do
        local target = s.targets[s.next_target]
        if target == nil then
            s.phase = "done"
            return units
        end
        if s.live <= target then
            s.phase, s.at = "bounds", 0
            return units
        end
        if s.heap_n == 0 then
            s.phase = "done"
            return units
        end
        units = units - 1
        local _, p, r, vf, vt = pop(s)
        if not (s.palive[p] and s.palive[r] and s.ver[p] == vf and s.ver[r] == vt) then goto next_candidate end

        local onto = clear(s.onto)
        local side = clear(s.side)
        -- How many live triangles each neighbour of `p` shares with it.
        local near_p = clear(s.near)
        for _, t in ipairs(s.ptris[p]) do
            if alive[t] then
                local o = 3 * t
                local mine, theirs
                for k = 1, 3 do
                    local v = tv[o + k]
                    local x = vp[v]
                    if x == p then mine = v
                    elseif x == r then theirs = v end
                    if x ~= p then near_p[x] = (near_p[x] or 0) + 1 end
                end
                if theirs then
                    local was = onto[mine]
                    if was ~= nil and was ~= theirs then goto next_candidate end
                    onto[mine] = theirs
                    -- One look on `p` meeting two on `r` would tear a texture.
                    local look = look_of(s, mine)
                    local w = side[look]
                    if w ~= nil and look_of(s, w) ~= look_of(s, theirs) then goto next_candidate end
                    side[look] = theirs
                end
            end
        end
        for _, t in ipairs(s.ptris[p]) do
            if alive[t] then
                local o = 3 * t
                for k = 1, 3 do
                    local v = tv[o + k]
                    if vp[v] == p and onto[v] == nil then
                        local w = side[look_of(s, v)]
                        if w == nil then goto next_candidate end
                        onto[v] = -w
                    end
                end
            end
        end
        -- An open border point moves only along its border, onto a neighbour in line with it.
        local border = clear(s.border)
        for x, n in pairs(near_p) do
            if n == 1 then border[#border + 1] = x end
        end
        if #border > 0 then
            if #border ~= 2 or (border[1] ~= r and border[2] ~= r) then goto next_candidate end
            local a, b = border[1], border[2]
            local ux, uy, uz = px[a] - px[p], py[a] - py[p], pz[a] - pz[p]
            local wx, wy, wz = px[b] - px[p], py[b] - py[p], pz[b] - pz[p]
            local cx, cy, cz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
            if cx * cx + cy * cy + cz * cz > 1e-12 * (ux * ux + uy * uy + uz * uz) * (wx * wx + wy * wy + wz * wz) then
                goto next_candidate
            end
        end
        -- No triangle left turned over, nearly on edge, or flat.
        do
            local rx, ry, rz = px[r], py[r], pz[r]
            for _, t in ipairs(s.ptris[p]) do
                if alive[t] then
                    local o = 3 * t
                    local a, b, c = vp[tv[o + 1]], vp[tv[o + 2]], vp[tv[o + 3]]
                    if a ~= r and b ~= r and c ~= r then
                        local ax, ay, az, bx, by, bz, cx, cy, cz = px[a], py[a], pz[a], px[b], py[b], pz[b], px[c], py[c], pz[c]
                        local ox, oy, oz = (by - ay) * (cz - az) - (bz - az) * (cy - ay), (bz - az) * (cx - ax) - (bx - ax) * (cz - az), (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
                        if a == p then ax, ay, az = rx, ry, rz elseif b == p then bx, by, bz = rx, ry, rz else cx, cy, cz = rx, ry, rz end
                        local nx, ny, nz = (by - ay) * (cz - az) - (bz - az) * (cy - ay), (bz - az) * (cx - ax) - (bx - ax) * (cz - az), (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
                        local dot = ox * nx + oy * ny + oz * nz
                        local nn, oo = nx * nx + ny * ny + nz * nz, ox * ox + oy * oy + oz * oz
                        -- Turned more than 60 degrees: past that, a few collapses in a row can fold a
                        -- triangle over or stand it on edge.
                        if dot <= 0 or nn <= 1e-12 * oo or dot * dot < 0.25 * nn * oo then goto next_candidate end
                        -- Nor laid on a triangle `r` already has: a closed mesh would end as two faces
                        -- back to back.
                        local x, y = a, b
                        if a == p then x = c elseif b == p then y = c end
                        for _, u in ipairs(s.ptris[r]) do
                            if alive[u] then
                                local w = 3 * u
                                local ua, ub, uc = vp[tv[w + 1]], vp[tv[w + 2]], vp[tv[w + 3]]
                                if (ua == x or ub == x or uc == x) and (ua == y or ub == y or uc == y) then goto next_candidate end
                            end
                        end
                    end
                end
            end
        end

        -- The collapse: `p`'s triangles go to `r`, those the two shared die, and `p` is gone.
        do
            local keep = s.ptris[r]
            compact(keep, alive)
            local from = s.ptris[p]
            for _, t in ipairs(from) do
                if alive[t] then
                    local o = 3 * t
                    local dies = false
                    for k = 1, 3 do
                        if vp[tv[o + k]] == r then dies = true end
                    end
                    if dies then
                        alive[t] = false
                        s.live = s.live - 1
                    else
                        for k = 1, 3 do
                            local v = tv[o + k]
                            if vp[v] == p then
                                local u = onto[v]
                                if u < 0 then
                                    -- A new vertex: `r`'s position and look, `v`'s normal.
                                    local id = s.nv + 1
                                    s.nv = id
                                    local _, normal = source(s, v)
                                    s.made[id] = { (source(s, -u)), normal }
                                    vp[id] = r
                                    onto[v], u = id, id
                                end
                                tv[o + k] = u
                            end
                        end
                        keep[#keep + 1] = t
                    end
                end
            end
            for i = #from, 1, -1 do from[i] = nil end
            local a, b = 10 * p, 10 * r
            for k = 1, 10 do q[b + k] = q[b + k] + q[a + k] end
            s.palive[p] = false
            s.parent[p] = r
            s.ver[r] = s.ver[r] + 1
        end
        -- Both directions of every edge of `r`, as it now stands, become candidates.
        do
            local seen = clear(s.seen)
            for _, t in ipairs(s.ptris[r]) do
                if alive[t] then
                    local o = 3 * t
                    for k = 1, 3 do
                        local x = vp[tv[o + k]]
                        if x ~= r and not seen[x] then
                            seen[x] = true
                            push(s, error_at(q, r, x, px[x], py[x], pz[x]), r, x)
                            push(s, error_at(q, r, x, px[r], py[r], pz[r]), x, r)
                        end
                    end
                end
            end
        end
        ::next_candidate::
    end
    return units
end

local phases = {
    weld = setup.weld, triangles = setup.triangles, edges = setup.edges,
    borders = setup.borders, candidates = setup.candidates,
    collapse = collapsing,
    bounds = snapshot.bounds, cells = snapshot.cells, measure = snapshot.measure, compact = snapshot.compact,
}

-- Where each level starts to be drawn, from the levels' errors: the largest error so far over
-- `pixel`, the size of a pixel seen at one metre, so distances never shrink even where a later
-- level's measured error does. A level drawn over less than `merge` times its own distance is
-- skipped: the one before it stays until the next. Answers the levels kept, in order, and every
-- level's distance.
function Simplify.distances(errors, pixel, merge)
    local d, worst = {}, 0
    for i, e in ipairs(errors) do
        worst = math.max(worst, e)
        d[i] = worst / pixel
    end
    local kept = {}
    for i = 1, #d do
        if i == #d or d[i + 1] > d[i] * merge then kept[#kept + 1] = i end
    end
    return kept, d
end

-- Up to `units` units of work (a vertex, triangle, edge, point or candidate collapse each); true once
-- every level is made or no collapse is left. Each call makes progress, so a caller pacing by time
-- can stop after any call and resume with the same state.
function Simplify.step(s, units)
    while units > 0 and s.phase ~= "done" do
        units = phases[s.phase](s, units)
    end
    return s.phase == "done"
end

return Simplify
