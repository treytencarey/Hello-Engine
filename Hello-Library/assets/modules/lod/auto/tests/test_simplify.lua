-- --host
-- `lod/auto`'s simplifier on meshes built here, headless: plain functions, no engine calls.
--
--   S1 a flat grid collapses to every level with no error, every triangle still facing up
--   S2 a cube with hard edges (each face its own vertices) and a texture seam down one face keeps
--      all eight corners and both: no triangle mixes vertices of two faces, or of the seam's sides
--   S3 an open border stays: every original border corner of a bumpy patch is still on the
--      level's border, and every triangle still faces up
--   S4 two halves of a surface that share a border, each simplified alone, still meet at every
--      level: every border corner of one lies on the other's border
--   S5 no triangle is turned over, or stood on edge: on a true sphere, where the radius is the
--      surface's normal, every level's triangles face outward, within 78 degrees of it
--   S6 the reported error is never less than the measured one (each original corner to the
--      nearest triangle of the level), on a wobbly sphere
--   S7 a level keeps only the vertices it uses, and reuses them: each is an original vertex
--   S9 a texture seam on a curved surface is kept: on a UV sphere, its seam and each pole doubled,
--      no triangle of any level spans the seam (the poles, never collapsed, stop it short of the
--      last level)
--   S10 a seam's line stays where it was: on a flat grid, where moving a corner costs no shape, a
--      staircase seam keeps every corner at every level
--   S11 the levels are as good as measured: the error of each level of a wobbly sphere and of a
--      bumpy patch stays within a few percent of what this simplifier gives today
--   S12 a seam that stops partway across a surface: no triangle on one side takes a vertex of the
--      other, though the seam's last corner touches both
--   S13 a closed mesh stays closed: on thin, flat tubes, where folding the top onto the bottom
--      turns no triangle over, every edge of every level still has two triangles, and no two
--      triangles lie on the same three corners (a short tube would end as two faces back to back)
--   S14 switch distances: the largest error so far over a pixel, so they never shrink where a
--      later error does, and a level drawn over less than a quarter of its distance skipped
--   S15 a flat-shaded mesh (every triangle its own three vertices) given its looks: a cube of one
--      look collapses with no error, keeps its eight corners, and every triangle of every level
--      takes all three normals from a face of its own facing; a cube textured face by face reaches
--      every level, its seams sliding along the creases, and keeps each triangle's vertices and
--      normals on one face; a flat-shaded bumpy ball gets every
--      level, within the error the smooth one gets, and none without its looks; on a flat sheet,
--      where moving a corner costs no shape, a texture seam down its middle is never crossed; S12's
--      seam that stops, flat shaded: its last corner, of one look, meets two on the corner below
--      and stays, and no triangle takes the other side's texture
-- Prints triangles a millisecond, on a sphere of about 45,000 triangles.
require("modules/core/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Simplify = require("modules/lod/auto/client/simplify.lua")

local suite = helpers.create_suite("SimplifySuite")
local T = suite.assert_test

local function run(positions, indices)
    local s = Simplify.new(positions, indices, { 0.5, 0.25, 0.1 })
    repeat until Simplify.step(s, 100000)
    return s.levels
end

-- A grid of n by n quads over [0, 1] in x and y, z from `height(x, y)`, vertex `id(i, j)` 0-based.
local function grid(n, height, positions)
    positions = positions or {}
    local base = #positions
    for j = 0, n do
        for i = 0, n do
            local x, y = i / n, j / n
            positions[#positions + 1] = { x, y, height(x, y) }
        end
    end
    local indices = {}
    local function id(i, j) return base + j * (n + 1) + i end
    for j = 0, n - 1 do
        for i = 0, n - 1 do
            local a, b, c, d = id(i, j), id(i + 1, j), id(i + 1, j + 1), id(i, j + 1)
            for _, k in ipairs({ a, b, c, a, c, d }) do indices[#indices + 1] = k end
        end
    end
    return positions, indices
end

local function pos(positions, v) local p = positions[v + 1] return p[1], p[2], p[3] end

-- Squared distance from a point to segment a b.
local function seg2(x, y, z, ax, ay, az, bx, by, bz)
    local ux, uy, uz = bx - ax, by - ay, bz - az
    local len = ux * ux + uy * uy + uz * uz
    local t = len > 0 and math.max(0, math.min(1, ((x - ax) * ux + (y - ay) * uy + (z - az) * uz) / len)) or 0
    local dx, dy, dz = x - (ax + t * ux), y - (ay + t * uy), z - (az + t * uz)
    return dx * dx + dy * dy + dz * dz
end

-- Squared distance from a point to a triangle, sampled finely enough for a test: its edges and a
-- projection onto its plane when that falls inside.
local function tri2(x, y, z, a, b, c)
    local best = math.min(seg2(x, y, z, a[1], a[2], a[3], b[1], b[2], b[3]),
        seg2(x, y, z, b[1], b[2], b[3], c[1], c[2], c[3]), seg2(x, y, z, c[1], c[2], c[3], a[1], a[2], a[3]))
    local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
    local wx, wy, wz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
    local nx, ny, nz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
    local nn = nx * nx + ny * ny + nz * nz
    if nn > 0 then
        local d = ((x - a[1]) * nx + (y - a[2]) * ny + (z - a[3]) * nz) / nn
        local qx, qy, qz = x - d * nx, y - d * ny, z - d * nz
        -- inside when the three sub-triangles all face the same way as the triangle
        local inside = true
        for _, e in ipairs({ { a, b }, { b, c }, { c, a } }) do
            local p0, p1 = e[1], e[2]
            local ex, ey, ez = p1[1] - p0[1], p1[2] - p0[2], p1[3] - p0[3]
            local rx, ry, rz = qx - p0[1], qy - p0[2], qz - p0[3]
            local cx, cy, cz = ey * rz - ez * ry, ez * rx - ex * rz, ex * ry - ey * rx
            if cx * nx + cy * ny + cz * nz < 0 then inside = false end
        end
        if inside then best = math.min(best, d * d * nn) end
    end
    return best
end

-- The level's triangles as lists of original vertex indices (0-based).
local function triangles(level)
    local out = {}
    for i = 1, #level.indices, 3 do
        out[#out + 1] = { level.vertices[level.indices[i] + 1], level.vertices[level.indices[i + 1] + 1], level.vertices[level.indices[i + 2] + 1] }
    end
    return out
end

local function measured(positions, level)
    local worst = 0
    local tris = triangles(level)
    for v = 1, #positions do
        local p = positions[v]
        local best = math.huge
        for _, t in ipairs(tris) do
            best = math.min(best, tri2(p[1], p[2], p[3], positions[t[1] + 1], positions[t[2] + 1], positions[t[3] + 1]))
        end
        worst = math.max(worst, best)
    end
    return math.sqrt(worst)
end

-- The border segments of a level: edges of one triangle, by position.
local function border_segments(positions, tris)
    local count, seg = {}, {}
    local function key(a, b)
        local ka = string.format("%.6f,%.6f,%.6f", pos(positions, a))
        local kb = string.format("%.6f,%.6f,%.6f", pos(positions, b))
        if ka < kb then return ka .. "|" .. kb end
        return kb .. "|" .. ka
    end
    for _, t in ipairs(tris) do
        for k = 1, 3 do
            local a, b = t[k], t[k % 3 + 1]
            local kk = key(a, b)
            count[kk] = (count[kk] or 0) + 1
            seg[kk] = { a, b }
        end
    end
    local out = {}
    for kk, n in pairs(count) do
        if n == 1 then out[#out + 1] = seg[kk] end
    end
    return out
end

local function on_border(positions, x, y, z, segs)
    for _, sg in ipairs(segs) do
        local ax, ay, az = pos(positions, sg[1])
        local bx, by, bz = pos(positions, sg[2])
        if seg2(x, y, z, ax, ay, az, bx, by, bz) < 1e-10 then return true end
    end
    return false
end

-- How many triangles of the levels face down (-z) or are flat.
local function facing_down(positions, levels)
    local n = 0
    for _, l in ipairs(levels) do
        for _, t in ipairs(triangles(l)) do
            local a, b, c = positions[t[1] + 1], positions[t[2] + 1], positions[t[3] + 1]
            if (b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1]) <= 0 then n = n + 1 end
        end
    end
    return n
end

local function counts(levels)
    local out = {}
    for _, l in ipairs(levels) do out[#out + 1] = tostring(l.triangles) end
    return table.concat(out, "/")
end

-- S1
do
    local positions, indices = grid(20, function() return 0 end)
    local levels = run(positions, indices)
    local ok = #levels == 3
    local said = {}
    for i, l in ipairs(levels) do
        ok = ok and l.error < 1e-9 and l.triangles <= math.floor(800 * ({ 0.5, 0.25, 0.1 })[i])
        said[#said + 1] = string.format("%d tris err %.3g", l.triangles, l.error)
    end
    local down = facing_down(positions, levels)
    T("S1_a_flat_grid_collapses_with_no_error", ok and down == 0, table.concat(said, ", ") .. ", " .. down .. " facing down")
end

-- S2: each face of a cube from -1 to 1 is a 6 by 6 grid with its own vertices; the +z face is two
-- 3 by 6 halves with their own vertices along x = 0, a texture seam.
do
    local positions, indices, owner = {}, {}, {}
    local function face(n, place, tag)
        local p, ix = grid(n, function() return 0 end, {})
        local base = #positions
        for _, v in ipairs(p) do
            positions[#positions + 1] = place(v[1], v[2])
            owner[#positions] = tag
        end
        for _, k in ipairs(ix) do indices[#indices + 1] = base + k end
    end
    local function half(place, tag, x0)
        -- a 3 by 6 grid over x in [x0, x0 + 1], y in [0, 1] of the face's own [-1, 1] square
        local base = #positions
        for j = 0, 6 do
            for i = 0, 3 do
                positions[#positions + 1] = place(x0 + i / 6, j / 6)
                owner[#positions] = tag
            end
        end
        for j = 0, 5 do
            for i = 0, 2 do
                local a, b = base + j * 4 + i, base + j * 4 + i + 1
                local c, d = base + (j + 1) * 4 + i + 1, base + (j + 1) * 4 + i
                for _, k in ipairs({ a, b, c, a, c, d }) do indices[#indices + 1] = k end
            end
        end
    end
    local function m(u) return 2 * u - 1 end
    half(function(u, v) return { m(u), m(v), 1 } end, "+z left", 0)
    half(function(u, v) return { m(u), m(v), 1 } end, "+z right", 0.5)
    face(6, function(u, v) return { m(v), m(u), -1 } end, "-z")
    face(6, function(u, v) return { 1, m(u), m(v) } end, "+x")
    face(6, function(u, v) return { -1, m(v), m(u) } end, "-x")
    face(6, function(u, v) return { m(v), 1, m(u) } end, "+y")
    face(6, function(u, v) return { m(u), -1, m(v) } end, "-y")
    local levels = run(positions, indices)
    local kept, mixed, corners = true, 0, true
    for _, l in ipairs(levels) do
        local seen = {}
        for _, t in ipairs(triangles(l)) do
            if owner[t[1] + 1] ~= owner[t[2] + 1] or owner[t[2] + 1] ~= owner[t[3] + 1] then mixed = mixed + 1 end
            for _, v in ipairs(t) do
                local x, y, z = pos(positions, v)
                if math.abs(x) == 1 and math.abs(y) == 1 and math.abs(z) == 1 then seen[string.format("%d%d%d", x, y, z)] = true end
            end
        end
        local n = 0
        for _ in pairs(seen) do n = n + 1 end
        corners = corners and n == 8
        kept = kept and l.error < 1e-9
    end
    T("S2_a_cube_keeps_its_corners_hard_edges_and_seam", #levels >= 1 and mixed == 0 and corners and kept,
        string.format("levels %s, mixed %d, corners %s, flat %s", counts(levels), mixed, tostring(corners), tostring(kept)))
end

-- S3
local function bumpy(x, y) return 0.05 * math.sin(7 * x) * math.cos(5 * y) end
do
    local positions, indices = grid(24, bumpy)
    local levels = run(positions, indices)
    local original = border_segments(positions, triangles({ indices = indices, vertices = (function()
        local v = {} for i = 1, #positions do v[i] = i - 1 end return v end)() }))
    local ok = #levels >= 1
    local stray = 0
    for _, l in ipairs(levels) do
        local segs = border_segments(positions, triangles(l))
        for _, sg in ipairs(original) do
            for _, v in ipairs(sg) do
                local x, y, z = pos(positions, v)
                if not on_border(positions, x, y, z, segs) then stray = stray + 1 end
            end
        end
    end
    local down = facing_down(positions, levels)
    T("S3_an_open_border_stays", ok and stray == 0 and down == 0,
        string.format("levels %s, %d border corners off the border, %d facing down", counts(levels), stray, down))
end

-- S4: x in [0, 1] and [1, 2], the surface curving in x, so the shared border is the line x = 1.
do
    local function curve(x) return 0.2 * math.sin(3 * x) end
    local function half(x0)
        local p, ix = grid(16, function(x) return curve(x0 + x) end, {})
        for _, v in ipairs(p) do v[1] = v[1] + x0 end
        return p, ix
    end
    local pa, ia = half(0)
    local pb, ib = half(1)
    local la, lb = run(pa, ia), run(pb, ib)
    local apart = 0
    for i = 1, math.max(#la, #lb) do
        local a, b = la[math.min(i, #la)], lb[math.min(i, #lb)]
        local sa, sb = border_segments(pa, triangles(a)), border_segments(pb, triangles(b))
        for _, pair in ipairs({ { pa, sa, pb, sb }, { pb, sb, pa, sa } }) do
            for _, sg in ipairs(pair[2]) do
                for _, v in ipairs(sg) do
                    local x, y, z = pos(pair[1], v)
                    if math.abs(x - 1) < 1e-9 then
                        local found = false
                        for _, other in ipairs(pair[4]) do
                            local ax, ay, az = pos(pair[3], other[1])
                            local bx, by, bz = pos(pair[3], other[2])
                            if seg2(x, y, z, ax, ay, az, bx, by, bz) < 1e-10 then found = true break end
                        end
                        if not found then apart = apart + 1 end
                    end
                end
            end
        end
    end
    T("S4_two_halves_still_meet_at_every_level", #la >= 1 and #lb >= 1 and apart == 0,
        string.format("levels %s and %s, %d shared-border corners apart", counts(la), counts(lb), apart))
end

-- A sphere of radius 1, `rings` by `segments`, one vertex at each pole and none doubled.
local function sphere(rings, segments, wobble)
    local positions, indices = { { 0, 1, 0 } }, {}
    for r = 1, rings - 1 do
        local phi = math.pi * r / rings
        for s = 0, segments - 1 do
            local theta = 2 * math.pi * s / segments
            local k = 1 + (wobble or 0) * math.sin(5 * theta) * math.sin(3 * phi)
            positions[#positions + 1] = { k * math.sin(phi) * math.cos(theta), k * math.cos(phi), k * math.sin(phi) * math.sin(theta) }
        end
    end
    positions[#positions + 1] = { 0, -1, 0 }
    local south = #positions - 1
    local function id(r, s) return 1 + (r - 1) * segments + (s % segments) end
    for s = 0, segments - 1 do
        for _, k in ipairs({ 0, id(1, s + 1), id(1, s) }) do indices[#indices + 1] = k end
        for _, k in ipairs({ south, id(rings - 1, s), id(rings - 1, s + 1) }) do indices[#indices + 1] = k end
    end
    for r = 1, rings - 2 do
        for s = 0, segments - 1 do
            local a, b, c, d = id(r, s), id(r, s + 1), id(r + 1, s + 1), id(r + 1, s)
            for _, k in ipairs({ a, b, c, a, c, d }) do indices[#indices + 1] = k end
        end
    end
    return positions, indices
end

-- S5
do
    local positions, indices = sphere(16, 24, 0)
    local levels = run(positions, indices)
    local inward = 0
    for _, l in ipairs(levels) do
        for _, t in ipairs(triangles(l)) do
            local a, b, c = positions[t[1] + 1], positions[t[2] + 1], positions[t[3] + 1]
            local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
            local wx, wy, wz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
            local nx, ny, nz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
            local cx, cy, cz = a[1] + b[1] + c[1], a[2] + b[2] + c[2], a[3] + b[3] + c[3]
            local dot = nx * cx + ny * cy + nz * cz
            if dot <= 0 or dot * dot < 0.04 * (nx * nx + ny * ny + nz * nz) * (cx * cx + cy * cy + cz * cz) then inward = inward + 1 end
        end
    end
    T("S5_no_triangle_turned_over", #levels == 3 and inward == 0, string.format("levels %s, %d facing in", counts(levels), inward))
end

-- S6, S7
do
    local positions, indices = sphere(16, 24, 0.15)
    local levels = run(positions, indices)
    local under, unused, foreign = {}, 0, 0
    for _, l in ipairs(levels) do
        local m = measured(positions, l)
        under[#under + 1] = string.format("%d tris reported %.4f measured %.4f", l.triangles, l.error, m)
        if l.error < m - 1e-9 then under.bad = true end
        local used = {}
        for _, i in ipairs(l.indices) do used[i] = true end
        for i = 0, #l.vertices - 1 do if not used[i] then unused = unused + 1 end end
        for _, v in ipairs(l.vertices) do if v < 0 or v >= #positions then foreign = foreign + 1 end end
    end
    T("S6_reported_error_never_less_than_measured", #levels == 3 and not under.bad, table.concat(under, "; "))
    T("S7_a_level_keeps_only_the_vertices_it_uses", #levels == 3 and unused == 0 and foreign == 0,
        string.format("%d unused, %d not original", unused, foreign))
end

-- S9: rings by segments + 1 columns, u = s / segments, so column 0 and column `segments` meet at
-- the seam, and each pole is one vertex a column.
do
    local rings, segments = 12, 16
    local positions, us, indices = {}, {}, {}
    for r = 0, rings do
        local phi = math.pi * r / rings
        for s = 0, segments do
            local theta = 2 * math.pi * s / segments
            positions[#positions + 1] = { math.sin(phi) * math.cos(theta), math.cos(phi), math.sin(phi) * math.sin(theta) }
            us[#positions] = s / segments
        end
    end
    local function id(r, s) return r * (segments + 1) + s end
    for r = 0, rings - 1 do
        for s = 0, segments - 1 do
            local a, b, c, d = id(r, s), id(r, s + 1), id(r + 1, s + 1), id(r + 1, s)
            for _, k in ipairs({ a, b, c, a, c, d }) do indices[#indices + 1] = k end
        end
    end
    local levels = run(positions, indices)
    local across = 0
    for _, l in ipairs(levels) do
        for _, t in ipairs(triangles(l)) do
            local lo, hi = math.huge, -math.huge
            for _, v in ipairs(t) do lo, hi = math.min(lo, us[v + 1]), math.max(hi, us[v + 1]) end
            if hi - lo > 0.5 then across = across + 1 end
        end
    end
    T("S9_a_texture_seam_on_a_curved_surface_is_kept", #levels >= 2 and across == 0,
        string.format("levels %s, %d triangles across the seam", counts(levels), across))
end

-- S10: a 24 by 24 grid; a quad is on the right of the seam from column 12 on even rows and 13 on
-- odd ones, and each side has its own vertices, so the seam is a staircase with a corner at every
-- point.
do
    local n = 24
    local positions, indices, id_of, both = {}, {}, {}, {}
    local function vertex(i, j, side)
        local key = i .. "," .. j .. "," .. side
        local v = id_of[key]
        if v == nil then
            positions[#positions + 1] = { i / n, j / n, 0 }
            v = #positions - 1
            id_of[key] = v
            local k = i .. "," .. j
            both[k] = (both[k] or 0) + 1
        end
        return v
    end
    for j = 0, n - 1 do
        for i = 0, n - 1 do
            local side = i >= 12 + j % 2 and "r" or "l"
            local a, b = vertex(i, j, side), vertex(i + 1, j, side)
            local c, d = vertex(i + 1, j + 1, side), vertex(i, j + 1, side)
            for _, k in ipairs({ a, b, c, a, c, d }) do indices[#indices + 1] = k end
        end
    end
    local levels = run(positions, indices)
    local seam, said, lost = 0, {}, 0
    for _, count in pairs(both) do
        if count > 1 then seam = seam + 1 end
    end
    for _, level in ipairs(levels) do
        local kept, gone = {}, 0
        for _, v in ipairs(level.vertices) do
            local p = positions[v + 1]
            kept[math.floor(p[1] * n + 0.5) .. "," .. math.floor(p[2] * n + 0.5)] = true
        end
        for k, count in pairs(both) do
            if count > 1 and not kept[k] then gone = gone + 1 end
        end
        lost = lost + gone
        said[#said + 1] = string.format("%d triangles %d gone", level.triangles, gone)
    end
    T("S10_a_seam_line_stays_where_it_was", #levels == 3 and seam > 40 and lost == 0,
        seam .. " seam corners; " .. table.concat(said, ", "))
end

-- S11: what this simplifier gives today, measured: wobbly sphere 0.0290, 0.0410, 0.0998; bumpy
-- patch 0.00081, 0.00242, 0.00705.
do
    local wp, wi = sphere(24, 32, 0.15)
    local bp, bi = grid(30, bumpy)
    local wl, bl = run(wp, wi), run(bp, bi)
    local limits = { { wl, { 0.031, 0.043, 0.104 } }, { bl, { 0.00085, 0.0026, 0.0074 } } }
    local ok, said = #wl == 3 and #bl == 3, {}
    for _, pair in ipairs(limits) do
        for i, l in ipairs(pair[1]) do
            ok = ok and l.error <= pair[2][i]
            said[#said + 1] = string.format("%.5f (limit %g)", l.error, pair[2][i])
        end
    end
    T("S11_the_levels_are_as_good_as_measured", ok, table.concat(said, ", "))
end

-- S12: a 24 by 24 bumpy grid with a seam along x = 0.5 from the bottom edge to halfway up. Only the
-- seam's corners below its end are doubled, so its last corner is one vertex.
do
    local n = 24
    local positions, indices, id_of, side_of = {}, {}, {}, {}
    local function vertex(i, j, side)
        local split = i == 12 and j < 12
        local key = i .. "," .. j .. (split and side or "")
        local v = id_of[key]
        if v == nil then
            positions[#positions + 1] = { i / n, j / n, bumpy(i / n, j / n) }
            v = #positions - 1
            id_of[key] = v
            side_of[v] = split and side or nil
        end
        return v
    end
    for j = 0, n - 1 do
        for i = 0, n - 1 do
            local side = i < 12 and "l" or "r"
            local a, b = vertex(i, j, side), vertex(i + 1, j, side)
            local c, d = vertex(i + 1, j + 1, side), vertex(i, j + 1, side)
            for _, k in ipairs({ a, b, c, a, c, d }) do indices[#indices + 1] = k end
        end
    end
    local levels = run(positions, indices)
    local wrong = 0
    for _, l in ipairs(levels) do
        for _, t in ipairs(triangles(l)) do
            local x = (positions[t[1] + 1][1] + positions[t[2] + 1][1] + positions[t[3] + 1][1]) / 3
            local here = x < 0.5 and "l" or "r"
            for _, v in ipairs(t) do
                if side_of[v] ~= nil and side_of[v] ~= here then wrong = wrong + 1 end
            end
        end
    end
    T("S12_a_seam_that_stops_keeps_its_sides", #levels == 3 and wrong == 0,
        string.format("levels %s, %d corners from the other side", counts(levels), wrong))
end

-- S13: tubes along z, 2 and 21 rings of a flat triangle (0, 0.05), (-1, 0), (1, 0), capped at
-- both ends.
local open, doubled, reached = 0, 0, {}
for _, m in ipairs({ 1, 20 }) do
    local cross = { { 0, 0.05 }, { -1, 0 }, { 1, 0 } }
    local positions, indices = {}, {}
    for k = 0, m do
        for _, c in ipairs(cross) do positions[#positions + 1] = { c[1], c[2], k * 0.5 } end
    end
    local function id(k, c) return 3 * k + c - 1 end
    for k = 0, m - 1 do
        for c = 1, 3 do
            local d = c % 3 + 1
            for _, v in ipairs({ id(k, c), id(k, d), id(k + 1, d), id(k, c), id(k + 1, d), id(k + 1, c) }) do indices[#indices + 1] = v end
        end
    end
    for _, v in ipairs({ id(0, 1), id(0, 3), id(0, 2), id(m, 1), id(m, 2), id(m, 3) }) do indices[#indices + 1] = v end
    local levels = run(positions, indices)
    reached[#reached + 1] = counts(levels)
    for _, l in ipairs(levels) do
        local edges, faces = {}, {}
        for _, t in ipairs(triangles(l)) do
            local sorted = { t[1], t[2], t[3] }
            table.sort(sorted)
            local key = table.concat(sorted, ",")
            if faces[key] then doubled = doubled + 1 end
            faces[key] = true
            for k = 1, 3 do
                local a, b = t[k], t[k % 3 + 1]
                local e = math.min(a, b) .. "," .. math.max(a, b)
                edges[e] = (edges[e] or 0) + 1
            end
        end
        for _, count in pairs(edges) do
            if count ~= 2 then open = open + 1 end
        end
    end
end
T("S13_a_closed_mesh_stays_closed", open == 0 and doubled == 0,
    string.format("levels %s, %d edges without two triangles, %d triangles doubled", table.concat(reached, " and "), open, doubled))

-- S15: flat shading. Each face of a cube from -1 to 1 is an 8 by 8 grid; every triangle has its
-- own three vertices, so every edge is a hard edge. `face[v]` is the face of vertex v (1-based),
-- `uvs[v]` its texture coordinate, each face on its own stretch, so every crease is a texture seam.
local function flat_cube(n)
    local positions, indices, face, uvs = {}, {}, {}, {}
    local normals = { { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 } }
    for f, nrm in ipairs(normals) do
        -- Two axes across the face, ordered so the triangles face outward.
        local u = nrm[1] ~= 0 and { 0, 1, 0 } or { 1, 0, 0 }
        local w = { nrm[2] * u[3] - nrm[3] * u[2], nrm[3] * u[1] - nrm[1] * u[3], nrm[1] * u[2] - nrm[2] * u[1] }
        local function at(i, j)
            local a, b = -1 + 2 * i / n, -1 + 2 * j / n
            return { nrm[1] + a * u[1] + b * w[1], nrm[2] + a * u[2] + b * w[2], nrm[3] + a * u[3] + b * w[3] }, { 2 * f + i / n, j / n }
        end
        for j = 0, n - 1 do
            for i = 0, n - 1 do
                for _, c in ipairs({ { i, j }, { i + 1, j }, { i + 1, j + 1 }, { i, j }, { i + 1, j + 1 }, { i, j + 1 } }) do
                    local p, uv = at(c[1], c[2])
                    positions[#positions + 1] = p
                    uvs[#uvs + 1] = uv
                    face[#face + 1] = f
                    indices[#indices + 1] = #positions - 1
                end
            end
        end
    end
    return positions, indices, face, uvs, normals
end

local function run_looks(positions, indices, looks, fractions)
    local s = Simplify.new(positions, indices, fractions or { 0.5, 0.25, 0.1 }, looks)
    repeat until Simplify.step(s, 100000)
    return s.levels
end

-- The unit normal of the triangle at three positions.
local function normal_of(a, b, c)
    local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
    local wx, wy, wz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
    local nx, ny, nz = uy * wz - uz * wy, uz * wx - ux * wz, ux * wy - uy * wx
    local len = math.sqrt(nx * nx + ny * ny + nz * nz)
    return { nx / len, ny / len, nz / len }
end

do
    local positions, indices, face, uvs, normals = flat_cube(8)
    -- One look: no texture, so creases may slide along themselves, but not lose their hard edges.
    local levels = run_looks(positions, indices, {})
    local wrong, worst, corners_lost, reached = 0, 0, 0, {}
    for _, level in ipairs(levels) do
        reached[#reached + 1] = level.triangles
        worst = math.max(worst, level.error)
        local have = {}
        for _, v in ipairs(level.vertices) do
            local p = positions[v + 1]
            if math.abs(p[1]) == 1 and math.abs(p[2]) == 1 and math.abs(p[3]) == 1 then have[p[1] .. p[2] .. p[3]] = true end
        end
        local n = 0
        for _ in pairs(have) do n = n + 1 end
        corners_lost = corners_lost + (8 - n)
        for i = 1, #level.indices, 3 do
            local k = { level.indices[i] + 1, level.indices[i + 1] + 1, level.indices[i + 2] + 1 }
            local own = normal_of(positions[level.vertices[k[1]] + 1], positions[level.vertices[k[2]] + 1], positions[level.vertices[k[3]] + 1])
            for _, x in ipairs(k) do
                local fn = normals[face[level.normals[x] + 1]]
                if own[1] * fn[1] + own[2] * fn[2] + own[3] * fn[3] < 0.9999 then wrong = wrong + 1 end
            end
        end
    end
    T("S15_a_flat_cube_collapses_and_keeps_its_hard_edges", #levels == 3 and levels[1].triangles <= #indices // 6
        and worst < 1e-9 and corners_lost == 0 and wrong == 0,
        string.format("levels %s, error %g, %d corners lost, %d corners with another face's normal", table.concat(reached, "/"), worst, corners_lost, wrong))

    -- Textured face by face: a texture seam along every crease, which a corner slides along, each
    -- face's vertices taking the next corner's on their own face, and nothing crosses.
    levels = run_looks(positions, indices, { uvs })
    local mixed = 0
    reached = {}
    for _, level in ipairs(levels) do
        reached[#reached + 1] = level.triangles
        for i = 1, #level.indices, 3 do
            local f = face[level.vertices[level.indices[i] + 1] + 1]
            for k = 0, 2 do
                local x = level.indices[i + k] + 1
                if face[level.vertices[x] + 1] ~= f or face[level.normals[x] + 1] ~= f then mixed = mixed + 1 end
            end
        end
    end
    T("S15_a_flat_cube_textured_face_by_face_keeps_its_faces", #levels == 3 and mixed == 0,
        string.format("levels %s, %d corners off their face", table.concat(reached, "/"), mixed))
end

-- S15: a flat sheet, flat shaded, 24 by 24, textured from two stretches that meet at x = 0.5: a
-- corner on the seam has vertices of both looks, so it may not move off the seam. The seam's planes
-- make that dear, so it is the last move left: down to 2%, where nothing else is.
do
    local gp, gi = grid(24, function() return 0 end)
    local positions, indices, uvs, side = {}, {}, {}, {}
    for i = 1, #gi, 3 do
        local a, b, c = gp[gi[i] + 1], gp[gi[i + 1] + 1], gp[gi[i + 2] + 1]
        local right = (a[1] + b[1] + c[1]) / 3 > 0.5
        for _, p in ipairs({ a, b, c }) do
            positions[#positions + 1] = { p[1], p[2], p[3] }
            uvs[#uvs + 1] = { right and p[1] + 10 or p[1], p[2] }
            side[#side + 1] = right
            indices[#indices + 1] = #positions - 1
        end
    end
    local levels = run_looks(positions, indices, { uvs }, { 0.5, 0.25, 0.1, 0.02 })
    local mixed, reached = 0, {}
    for _, level in ipairs(levels) do
        reached[#reached + 1] = level.triangles
        for i = 1, #level.indices, 3 do
            local s = side[level.vertices[level.indices[i] + 1] + 1]
            for k = 0, 2 do
                local x = level.indices[i + k] + 1
                if side[level.vertices[x] + 1] ~= s or side[level.normals[x] + 1] ~= s then mixed = mixed + 1 end
            end
        end
    end
    T("S15_a_texture_seam_on_a_flat_shaded_sheet_is_never_crossed", #levels >= 3 and mixed == 0,
        string.format("levels %s, %d corners from the other side", table.concat(reached, "/"), mixed))
end

-- S15: S12 flat shaded. Every triangle has its own vertices; those on the seam below its end
-- take the right side's stretch of the texture on the right, so the seam's last corner has one look
-- and the corner below it two.
do
    local n = 24
    local positions, indices, uvs, side_of = {}, {}, {}, {}
    local function corner(i, j, side)
        local split = i == 12 and j < 12
        local x, y = i / n, j / n
        positions[#positions + 1] = { x, y, bumpy(x, y) }
        uvs[#uvs + 1] = { (split and side == "r") and 10 + x or x, y }
        side_of[#positions] = split and side or nil
        indices[#indices + 1] = #positions - 1
    end
    for j = 0, n - 1 do
        for i = 0, n - 1 do
            local side = i < 12 and "l" or "r"
            for _, c in ipairs({ { i, j }, { i + 1, j }, { i + 1, j + 1 }, { i, j }, { i + 1, j + 1 }, { i, j + 1 } }) do
                corner(c[1], c[2], side)
            end
        end
    end
    local levels = run_looks(positions, indices, { uvs })
    local wrong = 0
    for _, l in ipairs(levels) do
        for _, tri in ipairs(triangles(l)) do
            local x = (positions[tri[1] + 1][1] + positions[tri[2] + 1][1] + positions[tri[3] + 1][1]) / 3
            local here = x < 0.5 and "l" or "r"
            for _, v in ipairs(tri) do
                if side_of[v + 1] ~= nil and side_of[v + 1] ~= here then wrong = wrong + 1 end
            end
        end
    end
    T("S15_a_seam_that_stops_flat_shaded_keeps_its_sides", #levels == 3 and wrong == 0,
        string.format("levels %s, %d corners from the other side", counts(levels), wrong))
end

-- S15: a bumpy ball, flat shaded: the smooth one's triangles, each with its own three vertices.
do
    local sp, si = sphere(20, 21, 0.05)
    local positions, indices = {}, {}
    for _, v in ipairs(si) do
        local p = sp[v + 1]
        positions[#positions + 1] = { p[1], p[2], p[3] }
        indices[#indices + 1] = #positions - 1
    end
    local smooth = run(sp, si)
    local without = run(positions, indices)
    local levels = run_looks(positions, indices, {})
    local ok, said = #levels == 3 and #without == 0 and #smooth == 3, {}
    for i, level in ipairs(levels) do
        local m = measured(positions, level)
        said[#said + 1] = string.format("%d at %.4f (smooth %.4f)", level.triangles, level.error, smooth[i] and smooth[i].error or -1)
        if smooth[i] == nil or level.error > 1.5 * smooth[i].error or level.error + 1e-9 < m then ok = false end
    end
    print("[simplify] flat ball: " .. table.concat(said, ", "))
    T("S15_a_flat_shaded_ball_gets_every_level", ok,
        string.format("%s; %d levels without its looks", table.concat(said, ", "), #without))
end

-- Speed, on a sphere of 150 rings by 151 segments, 45,000 triangles.
do
    local positions, indices = sphere(150, 151, 0.05)
    -- In calls of 500 units, as a mod paced by the frame budget makes them: the setup and each
    -- level's measuring are spread over calls too, so no call is long. Collapsing makes no garbage,
    -- so no collection walks the large state mid-call; the suite's own garbage goes first.
    collectgarbage()
    local t0 = os.clock()
    local s = Simplify.new(positions, indices, { 0.5, 0.25, 0.1 })
    local calls, longest, setup_ms = 0, 0, nil
    repeat
        local c0 = os.clock()
        local done = Simplify.step(s, 500)
        local c1 = os.clock()
        calls = calls + 1
        longest = math.max(longest, c1 - c0)
        if setup_ms == nil and s.phase == "collapse" then setup_ms = (c1 - t0) * 1000 end
    until done
    local t2 = os.clock()
    local n = #indices // 3
    print(string.format("[simplify] %d triangles: %.0f ms in all (set up %.0f ms), %.1f triangles a millisecond, %d calls of 500 units, longest %.2f ms; levels %s",
        n, (t2 - t0) * 1000, setup_ms or -1, n / ((t2 - t0) * 1000), calls, longest * 1000, counts(s.levels)))
    T("S8_a_45000_triangle_mesh_reaches_every_level", #s.levels == 3, counts(s.levels))
    -- 500 units are 2 to 4 ms on this mesh; 25 ms leaves room for a busy machine, and a setup or
    -- measuring pass done in one call is 50 to 250 ms.
    T("S8_no_call_of_500_units_is_long", longest < 0.025, string.format("longest call %.2f ms", longest * 1000))
end

-- Switch distances from errors: never shrinking, and two that nearly meet made one.
do
    local kept, d = Simplify.distances({ 0.01, 0.004, 0.03 }, 0.001, 1.25)
    T("S14_distances_never_shrink_where_an_error_does", math.abs(d[1] - 10) < 1e-9 and math.abs(d[2] - 10) < 1e-9 and math.abs(d[3] - 30) < 1e-9
        and #kept == 2 and kept[1] == 2 and kept[2] == 3, string.format("%g %g %g; kept %s", d[1], d[2], d[3], table.concat(kept, ",")))
    kept, d = Simplify.distances({ 0.01, 0.011, 0.05 }, 0.001, 1.25)
    T("S14_two_switches_that_nearly_meet_become_one", #kept == 2 and kept[1] == 2 and kept[2] == 3, table.concat(kept, ","))
end

local finished = false
app:add_systems(Update, {}, function()
    if finished then return end
    finished = true
    suite.finish("SimplifySuite")
end)
