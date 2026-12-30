-- Simpler versions of every heavy mesh in the world, each drawn from where its difference from the
-- original is smaller than a pixel, fading between them, for each camera. One carrier anywhere
-- turns it on; no object, mesh or Blender file needs a mark.
--
-- lod/auto = {
--     min_triangles = <a mesh with fewer is left as it is>,
--     fade = <metres each switch cross-fades over>,
--     pixel = <metres a pixel spans one metre from the camera: about 0.001 at 1080p and a 60
--              degree view; a level is drawn from where its error is smaller than one>,
--     merge = <a level drawn over less than this share of its own distance is skipped: the one
--              before it stays until the next, so two switches that nearly meet become one>,
--     fractions = <the share of the original's triangles each level aims for, finest first>,
-- }
--
-- lod/auto/level = {
--     index = <which of the original's levels it is, 1 the finest>,
-- }
--
-- A level is a child of the original's mesh entity, with the level's mesh, the original's material
-- and a `VisibilityRange`; the original gets a range ending where the first level begins. Levels
-- are made once for each mesh asset and shared by its copies, a copy that lands later too, and go
-- with the last copy. They are for drawing only: their meshes live in the render world alone, so no
-- ray cast or collider sees them, and `collider/mesh` and `collider/bb` leave them out.
--
-- Left alone: a mesh with a `VisibilityRange` of another's (the artist's own levels, `lod/range`,
-- write one), a skinned mesh or one with morph targets, anything but a triangle list, a mesh with no
-- data on the CPU, and a material other than a `StandardMaterial`. A range of another's arriving on
-- a mesh with levels takes them; one going lets the mod in.
--
-- Lua resource lod/auto/work: job, the mesh in hand, with the entities of its copies; look, a look
-- over the world under way (each mesh asset's copies, walked a few at a time); dirty, a look is
-- due; done, known and skip, by mesh asset: its levels' distances, its triangle count, and that it
-- gets none; fresh, the mesh entities landed this frame, which the next look takes; ranged, by mesh
-- entity, where the range the mod gave it ends; made and none, the mesh assets given levels and those
-- left with none since it started; finished, the counts the last done line printed ({ made, none }),
-- nil before the first. Paced by `LuaFrameBudget`.
--
-- Done line: whenever a look ends with nothing to make and nothing landed meanwhile, and it has made
-- or refused a mesh since the last line, one "[lod/auto] done: <n> meshes given levels, <m> left with
-- none" in the log, the counts since it started, so a run shows that it worked.
--
-- Mesh data crosses packed: an attribute or the indices is a string of its numbers, little-endian.
-- A mesh is read through `get`, in place, which marks nothing changed; each string is copied in a
-- run of its own and unpacked a slice a unit, and a level's are packed a slice a unit.
local Assets = require("bevy::asset::Assets")
local Mesh = require("bevy::mesh::Mesh")
local Vec3 = require("bevy::math::Vec3")
local LuaFrameBudget = require("bevy_lua_ecs::lua_frame_budget::LuaFrameBudget")
local Option = require("std::option::Option")
local Simplify = require("modules/lod/auto/client/simplify.lua")

-- A mesh asset's name for the work: its handle, written out.
local function key_of(handle) return tostring(handle) end

local function range(from, to, fade)
    local fade_in = from > 0 and fade or 0
    local stop = to or 1e9
    return {
        start_margin = { start = from, ["end"] = from + fade_in },
        end_margin = { start = stop, ["end"] = stop + fade },
        use_aabb = false,
    }
end

-- A mesh entity's levels. One with no children has none, and the engine is not asked.
local function own_levels(levels, m)
    local children = m:get("Children")
    if children == nil or (type(children) == "table" and #children == 0) then return {} end
    return levels:iter_many(children)
end

-- Gives a copy the levels in `done`, from the handles in `handles` (kept index to handle), its
-- distances times the largest of its world scales; `ranged` keeps where its own range ends. `p` is
-- the copy as the query with its bounds and transform answers it.
local function give(commands, p, done, handles, fade, ranged)
    local s = p:has("GlobalTransform") and Vec3.max_element(Vec3.abs(p.GlobalTransform:compute_transform().scale)) or 1
    local starts = {}
    for j, i in ipairs(done.kept) do starts[j] = done.distances[i] * s end
    for j, i in ipairs(done.kept) do
        commands:spawn({
            Mesh3d = handles[i],
            ["MeshMaterial3d<StandardMaterial>"] = p:get("MeshMaterial3d<StandardMaterial>"),
            Transform = {},
            VisibilityRange = range(starts[j], starts[j + 1], fade),
            -- The original's bounds hold every level, as a level only keeps its corners; given here,
            -- as Bevy can't compute them once a level's mesh has gone to the render world.
            Aabb = p:get("Aabb"),
            ["lod/auto/level"] = { index = i },
            ChildOf = p:id(),
        })
    end
    commands:entity(p:id()):try_insert({ VisibilityRange = range(0, starts[1], fade) })
    ranged[tostring(p:id())] = starts[1]
end

-- Takes a copy's levels and its range away.
local function take(commands, m, levels, ranged)
    for _, l in ipairs(own_levels(levels, m)) do
        commands:entity(l:id()):try_despawn()
    end
    commands:entity(m:id()):try_remove("VisibilityRange")
    ranged[tostring(m:id())] = nil
end

-- Whether a mesh's range is the one the mod gave it: one it wrote, from 0 to where it kept, so a
-- range another writes over it, `lod/range`'s among them, is not.
local function mine(m, ranged)
    local at = ranged[tostring(m:id())]
    if at == nil or not m:has("VisibilityRange") then return false end
    local r = m:get("VisibilityRange")
    return r.start_margin.start == 0 and math.abs(r.end_margin.start - at) < 1e-4
end

-- Whether a mesh holds a range the mod gave it: it has levels, or the range is the mod's (a copy
-- whose levels a hot reload took).
local function ranged_by_mod(m, levels, ranged)
    return #own_levels(levels, m) > 0 or mine(m, ranged)
end

-- A mesh that ends with no levels: kept from looks until its asset changes, named once in the log.
local function skip(w, key, reason)
    if not w.skip[key] then
        print(("[lod/auto] %s: no levels (%s)"):format(key, reason))
        w.none = (w.none or 0) + 1
    end
    w.skip[key] = true
end

-- What to do with each mesh entity: its asset's key, or nil when the mod leaves it alone.
local function candidate(m, levels, work)
    if m:has("SkinnedMesh") or m:has("MeshMorphWeights") then return nil end
    if m:has("VisibilityRange") and not ranged_by_mod(m, levels, work.ranged) then return nil end
    return key_of(m:get("Mesh3d"))
end

app:add_systems(First, {
    Query[{ added = { "lod/auto" } }],
    Commands,
}, function(added, commands)
    for _ in ipairs(added:iter()) do
        commands:init_resource("lod/auto/work", { dirty = true, done = {}, known = {}, skip = {}, fresh = {}, ranged = {}, made = 0, none = 0 })
    end
end):in_set("lod/auto/start")

-- Edges: a mesh landing, switching to another mesh, or its asset changing; an original's material
-- changing; a range of another's arriving on a mesh with levels, and a range going.
app:add_systems(Update, {
    Query[{
        changed = { "Mesh3d" },
        without = { "lod/auto/level" },
        optional = { "Children", "VisibilityRange" },
    }],
    Query[{
        asset_changed = { "Mesh3d" },
        without = { "lod/auto/level" },
        optional = { "Children", "VisibilityRange" },
    }],
    Query[{
        changed = { "MeshMaterial3d<StandardMaterial>" },
        with = { "Mesh3d", "Children" },
        without = { "lod/auto/level" },
    }],
    Query[{
        changed = { "VisibilityRange" },
        with = { "Mesh3d", "Children" },
        without = { "lod/auto/level" },
    }],
    Query[{ removed = { "VisibilityRange" } }],
    Query[{
        with = { "lod/auto/level", Mut["MeshMaterial3d<StandardMaterial>"] },
    }],
    ResMut["lod/auto/work"],
    Commands,
}, function(landed, refilled, painted, ranged, unranged, levels, work, commands)
    local w = work:get()
    local touched = not unranged:is_empty()

    for _, m in ipairs(landed:iter()) do
        touched = true
        w.fresh[tostring(m:id())] = true
        -- One that switched mesh has the old mesh's levels: they go, and it is looked at anew.
        if #own_levels(levels, m) > 0 then take(commands, m, levels, w.ranged) end
    end

    -- A mesh asset changed: its levels are stale on every copy.
    for _, m in ipairs(refilled:iter()) do
        local key = key_of(m:get("Mesh3d"))
        touched = true
        if ranged_by_mod(m, levels, w.ranged) then take(commands, m, levels, w.ranged) end
        w.done[key], w.known[key], w.skip[key] = nil, nil, nil
        if w.job and w.job.key == key then w.job = nil end
    end

    for _, m in ipairs(painted:iter()) do
        local material = m:get("MeshMaterial3d<StandardMaterial>")
        for _, l in ipairs(levels:iter_many_mut(m:get("Children"))) do
            l:get_mut("MeshMaterial3d<StandardMaterial>"):set_if_neq(material)
        end
    end

    -- The artist's levels win: a mesh given a range of another's (`lod/range` writes one) loses the
    -- mod's levels, and keeps that range.
    for _, m in ipairs(ranged:iter()) do
        if not mine(m, w.ranged) then
            w.ranged[tostring(m:id())] = nil
            for _, l in ipairs(levels:iter_many(m:get("Children"))) do
                commands:entity(l:id()):try_despawn()
                touched = true
            end
        end
    end

    if touched then
        w.dirty = true
        work:set_changed()
    end
end):in_set("lod/auto/watch"):run_if({ Option[Res["lod/auto/work"]] }, function(work)
    return work ~= nil
end)

-- The work in hand, until the system's slice of the frame is spent: a look over the world, then
-- the heaviest mesh waiting (its triangles times its copies) read, simplified, and its levels made
-- and given to every copy. The units that can't be split are the engine copying one attribute of
-- a mesh in or out of Lua, or a mesh's indices; each has a run to itself.
app:add_systems(Update, {
    Res[LuaFrameBudget],
    Query[{ with = { "lod/auto" } }],
    Query[{
        with = { "Mesh3d", "MeshMaterial3d<StandardMaterial>" },
        without = { "lod/auto/level" },
        optional = { "Children", "VisibilityRange", "SkinnedMesh", "MeshMorphWeights" },
    }],
    -- A copy's bounds and transform, read only for the copies given levels: reading a
    -- `GlobalTransform` is the costly part of a query over every mesh.
    Query[{
        with = { "Mesh3d", "MeshMaterial3d<StandardMaterial>" },
        without = { "lod/auto/level" },
        optional = { "Aabb", "GlobalTransform" },
    }],
    Query[{
        with = { "lod/auto/level", "Mesh3d" },
    }],
    ResMut[Assets[Mesh]],
    ResMut["lod/auto/work"],
    Commands,
}, function(budget, carriers, meshes, placed, levels, assets, work, commands)
    local w = work:get()
    local cfg = carriers:iter()[1]:get("lod/auto")
    -- The first poll of a run answers false whatever the time: spent here, so a frame whose budget
    -- is gone gets one unit of this work, not two.
    local _ = budget:over_budget()

    -- The copies of `key` the mod may give levels to, among the entities `ids`; with none there,
    -- among every mesh (a copy landed since the look).
    local function copies(key, ids)
        local out = {}
        for _, m in ipairs(ids and meshes:iter_many(ids) or {}) do
            if key_of(m:get("Mesh3d")) == key and candidate(m, levels, w) == key then out[#out + 1] = m end
        end
        if #out == 0 and ids ~= nil then return copies(key, nil) end
        if ids == nil then
            for _, m in ipairs(meshes:iter()) do
                if key_of(m:get("Mesh3d")) == key and candidate(m, levels, w) == key then out[#out + 1] = m end
            end
        end
        return out
    end
    local function give_all(list, done, handles)
        local ids = {}
        for i, m in ipairs(list) do ids[i] = m:id() end
        for _, p in ipairs(#ids > 0 and placed:iter_many(ids) or {}) do give(commands, p, done, handles, cfg.fade, w.ranged) end
    end

    local worked = false
    repeat
        local job = w.job
        if job ~= nil and job.phase == "read" and job.raw ~= nil then
            -- The string read last run, unpacked into a flat list a slice a unit (32,768 vertices, or
            -- as many triangles): a few tables, not one a vertex, which every garbage collection
            -- would walk while the mesh is in hand. The string goes once unpacked.
            local raw = job.raw
            local str, c, width, size = raw.s, raw.c, raw.width, raw.size
            local flat, v, pos = raw.flat, raw.v, raw.pos
            local fmt = "<" .. string.rep(c, width)
            local stop = math.min(raw.n, v + 32768)
            if width == 1 then
                for k = v + 1, stop do flat[k], pos = string.unpack(fmt, str, pos) end
            elseif width == 2 then
                for k = v + 1, stop do
                    local o = 2 * k
                    flat[o - 1], flat[o], pos = string.unpack(fmt, str, pos)
                end
            elseif width == 3 then
                for k = v + 1, stop do
                    local o = 3 * k
                    flat[o - 2], flat[o - 1], flat[o], pos = string.unpack(fmt, str, pos)
                end
            else
                for k = v + 1, stop do
                    local o = 4 * k
                    flat[o - 3], flat[o - 2], flat[o - 1], flat[o], pos = string.unpack(fmt, str, pos)
                end
            end
            raw.v, raw.pos = stop, pos
            if stop >= raw.n then
                if raw.name == "indices" then
                    job.indices = flat
                else
                    flat.width, flat.n = width == 1 and 0 or width, raw.n
                    job.attributes[raw.name] = { format = raw.format, c = c, size = size, flat = flat }
                    job.present[#job.present + 1] = raw.name
                end
                job.raw = nil
            end
        elseif job ~= nil and job.phase == "read" and job.next_part > #job.parts then
            local positions = job.attributes.ATTRIBUTE_POSITION and job.attributes.ATTRIBUTE_POSITION.flat
            local indices = job.indices
            if indices == nil and positions ~= nil then
                indices = {}
                for i = 1, positions.n - positions.n % 3 do indices[i] = i - 1 end
            end
            if positions == nil or positions.width ~= 3 or #indices < 3 then
                skip(w, job.key, positions == nil and "no positions" or "fewer than one triangle")
                w.job, w.dirty = nil, true
                break
            end
            -- What a vertex looks like but for its normal: two at one place that differ only in
            -- normal are a hard edge, which a level may keep with a vertex of its own.
            local looks = {}
            for _, name in ipairs({ "ATTRIBUTE_UV_0", "ATTRIBUTE_UV_1", "ATTRIBUTE_COLOR" }) do
                if job.attributes[name] then looks[#looks + 1] = job.attributes[name].flat end
            end
            job.s, job.indices, job.phase = Simplify.new(positions, indices, cfg.fractions, looks), nil, "simplify"
        elseif job ~= nil and job.phase == "read" then
            -- One part of the mesh a run, its string copied from the mesh in place.
            if worked then break end
            local copy = copies(job.key, job.ids)[1]
            local mesh = copy and assets:get(copy:get("Mesh3d"))
            if mesh == nil then
                w.job, w.dirty = nil, true
                break
            end
            local part = job.parts[job.next_part]
            local packed
            if part == "shape" then
                -- A mesh with morph targets has `MeshMorphWeights` on its entity, which `candidate` leaves.
                if tostring(mesh:primitive_topology()) ~= "TriangleList" then
                    skip(w, job.key, "not a triangle list")
                    w.job, w.dirty = nil, true
                    break
                end
                packed = mesh:indices()
            else
                packed = mesh:attribute(Mesh[part])
            end
            if packed ~= nil then
                local format, str = next(packed)
                -- Each format's numbers: their `string.unpack` letter, how many to a vertex, and
                -- their bytes each.
                local layout = ({
                    U16 = { "I2", 3, 2 }, U32 = { "I4", 3, 4 },
                    Float32 = { "f", 1, 4 }, Float32x2 = { "f", 2, 4 }, Float32x3 = { "f", 3, 4 }, Float32x4 = { "f", 4, 4 },
                    Uint32 = { "I4", 1, 4 }, Uint32x2 = { "I4", 2, 4 }, Uint32x3 = { "I4", 3, 4 }, Uint32x4 = { "I4", 4, 4 },
                    Sint32 = { "i4", 1, 4 }, Sint32x2 = { "i4", 2, 4 }, Sint32x3 = { "i4", 3, 4 }, Sint32x4 = { "i4", 4, 4 },
                    Uint16x2 = { "I2", 2, 2 }, Uint16x4 = { "I2", 4, 2 }, Unorm16x2 = { "I2", 2, 2 }, Unorm16x4 = { "I2", 4, 2 },
                    Sint16x2 = { "i2", 2, 2 }, Sint16x4 = { "i2", 4, 2 }, Snorm16x2 = { "i2", 2, 2 }, Snorm16x4 = { "i2", 4, 2 },
                    Uint8x2 = { "B", 2, 1 }, Uint8x4 = { "B", 4, 1 }, Unorm8x2 = { "B", 2, 1 }, Unorm8x4 = { "B", 4, 1 },
                    Sint8x2 = { "b", 2, 1 }, Sint8x4 = { "b", 4, 1 }, Snorm8x2 = { "b", 2, 1 }, Snorm8x4 = { "b", 4, 1 },
                })[format]
                if layout == nil then
                    skip(w, job.key, ("%s as %s"):format(part, format))
                    w.job, w.dirty = nil, true
                    break
                end
                local c, width, size = layout[1], layout[2], layout[3]
                job.raw = {
                    name = part == "shape" and "indices" or part, format = format, s = str, c = c, width = width, size = size,
                    n = #str // (width * size), flat = {}, v = 0, pos = 1,
                }
            end
            job.next_part = job.next_part + 1
            break
        elseif job ~= nil and job.phase == "simplify" then
            if Simplify.step(job.s, 200) then
                if #job.s.levels == 0 then
                    skip(w, job.key, ("collapsing stopped at %d of %d triangles, short of half"):format(job.s.live, job.s.nt))
                    w.job, w.dirty = nil, true
                    break
                end
                local errors = {}
                for i, l in ipairs(job.s.levels) do errors[i] = l.error end
                job.kept, job.distances = Simplify.distances(errors, cfg.pixel, cfg.merge)
                job.phase, job.level, job.part, job.handles = "build", 1, 1, {}
            end
        elseif job ~= nil then
            -- A level's mesh made an attribute at a time: the attribute copied in Lua a chunk a
            -- unit, then the engine takes it in a run of its own; then the indices, in one of their
            -- own. The normal and tangent come from the vertex a level's vertex takes its normal
            -- from, which a new vertex on a hard edge keeps from its own side.
            local i = job.kept[job.level]
            local level = job.s.levels[i]
            if job.mesh == nil then job.mesh = Mesh.new("TriangleList", "RENDER_WORLD") end
            local name = job.present[job.part]
            if name ~= nil and not job.copied then
                -- 32,768 vertices a unit, packed four a call into one string for the unit.
                local a = job.attributes[name]
                local src = a.flat
                local shading = name == "ATTRIBUTE_NORMAL" or name == "ATTRIBUTE_TANGENT"
                local from = shading and level.normals or level.vertices
                local chunks, n = job.chunks or {}, job.filled or 0
                local stop = math.min(#from, n + 32768)
                local width = src.width
                local count = width == 0 and 1 or width
                local four, one = "<" .. string.rep(a.c, 4 * count), "<" .. string.rep(a.c, count)
                local buf, parts = {}, {}
                local k = n + 1
                while k <= stop do
                    local m = math.min(4, stop - k + 1)
                    local b = 0
                    for j = k, k + m - 1 do
                        if width == 0 then
                            b = b + 1
                            buf[b] = src[from[j] + 1]
                        else
                            local o = from[j] * width
                            for c = 1, width do buf[b + c] = src[o + c] end
                            b = b + width
                        end
                    end
                    parts[#parts + 1] = m == 4 and string.pack(four, table.unpack(buf, 1, b))
                        or string.pack(string.rep(one, m), table.unpack(buf, 1, b))
                    k = k + m
                end
                chunks[#chunks + 1] = table.concat(parts)
                job.chunks, job.filled = chunks, stop
                if stop >= #from then job.copied = true end
            elseif name ~= nil then
                if worked then break end
                job.mesh:insert_attribute(Mesh[name], { [job.attributes[name].format] = table.concat(job.chunks) })
                job.chunks, job.filled, job.copied, job.part = nil, nil, nil, job.part + 1
                break
            elseif not job.packed then
                -- The indices, packed as `U32` the same way, 32,768 triangles a unit.
                local list = level.indices
                local chunks, n = job.chunks or {}, job.filled or 0
                local stop = math.min(#list, n + 3 * 32768)
                local parts = {}
                local k = n + 1
                while k <= stop do
                    local m = math.min(12, stop - k + 1)
                    parts[#parts + 1] = string.pack("<" .. string.rep("I4", m), table.unpack(list, k, k + m - 1))
                    k = k + m
                end
                chunks[#chunks + 1] = table.concat(parts)
                job.chunks, job.filled = chunks, stop
                if stop >= #list then job.packed = true end
            elseif not job.indexed then
                if worked then break end
                job.mesh:insert_indices({ U32 = table.concat(job.chunks) })
                job.chunks, job.filled, job.indexed = nil, nil, true
                break
            else
                job.handles[i] = assets:add(job.mesh)
                job.mesh, job.packed, job.indexed, job.part, job.level = nil, nil, nil, 1, job.level + 1
                if job.level > #job.kept then
                    -- The copy read gets them; the next look, a frame later, once they have landed,
                    -- gives every other copy the same handles. The handles live on the levels alone,
                    -- so the last copy going frees them.
                    local done = { kept = job.kept, distances = job.distances }
                    local first = copies(job.key, job.ids)[1]
                    if first ~= nil then give_all({ first }, done, job.handles) end
                    w.done[job.key] = done
                    w.made = (w.made or 0) + 1
                    w.job, w.dirty = nil, true
                    break
                end
            end
        elseif w.look ~= nil then
            -- The look's walk, a mesh asset a unit: copies of finished meshes without levels get
            -- them from a copy that has them; a mesh not yet counted has its triangles counted from
            -- the length of its index string; the heaviest mesh waiting
            -- becomes the job once every one is walked.
            local look = w.look
            local key = look.order[look.at]
            if key == nil then
                w.look = nil
                if look.again then w.dirty = true end
                local made, none, last = w.made or 0, w.none or 0, w.finished
                if look.best == nil and not look.again and made + none > (last and last.made + last.none or 0) then
                    -- Nothing left to make: the done line, once for each change since the last.
                    print(("[lod/auto] done: %d meshes given levels, %d left with none"):format(made, none))
                    w.finished = { made = made, none = none }
                end
                if look.best ~= nil then
                    local parts = { "shape", "ATTRIBUTE_POSITION", "ATTRIBUTE_NORMAL", "ATTRIBUTE_UV_0", "ATTRIBUTE_UV_1",
                        "ATTRIBUTE_TANGENT", "ATTRIBUTE_COLOR" }
                    w.job = { key = look.best, ids = look.groups[look.best].ids, phase = "read", parts = parts, next_part = 1, attributes = {}, present = {} }
                    w.dirty = true
                end
                break
            end
            look.at = look.at + 1
            local g = look.groups[key]
            if w.done[key] then
                if g.handles ~= nil then
                    if #g.need > 0 then give_all(copies(key, g.need), w.done[key], g.handles) end
                else
                    -- Its levels went with every copy that had them (a hot reload takes them): the
                    -- copies left lose the range, and the mesh waits to be made again.
                    for _, id in ipairs(g.ids) do
                        commands:entity(id):try_remove("VisibilityRange")
                        w.ranged[tostring(id)] = nil
                    end
                    w.done[key] = nil
                end
            end
            if not w.done[key] then
                if w.known[key] == nil then
                    -- The mesh in place, read only: its triangle count from its index string's length.
                    local copy = assets:get(g.handle)
                    local packed = copy and copy:indices()
                    if copy == nil then
                        skip(w, key, "no CPU copy of the mesh")
                    elseif packed == nil then
                        w.known[key] = 0
                    else
                        local name, str = next(packed)
                        w.known[key] = #str // (name == "U16" and 2 or 4) // 3
                    end
                end
                local tris = w.known[key]
                if tris ~= nil and tris >= cfg.min_triangles then
                    local weight = tris * #g.ids
                    if look.best == nil or weight > look.best_weight then look.best, look.best_weight = key, weight end
                end
            end
        elseif w.dirty then
            -- A look over the world begins: each mesh asset's copies, from one pass over the meshes,
            -- walked from the next unit on. A mesh landed this frame waits for the next look, as a
            -- range another writes on it as it lands has landed by then.
            w.dirty = false
            local groups, order, again = {}, {}, false
            for _, m in ipairs(meshes:iter()) do
                local key = candidate(m, levels, w)
                if key ~= nil and w.fresh[tostring(m:id())] then
                    again = true
                elseif key ~= nil and not w.skip[key] then
                    local g = groups[key]
                    if g == nil then
                        g = { ids = {}, need = {}, handle = m:get("Mesh3d") }
                        groups[key] = g
                        order[#order + 1] = key
                    end
                    g.ids[#g.ids + 1] = m:id()
                    if w.done[key] then
                        local own = own_levels(levels, m)
                        if #own == 0 then
                            g.need[#g.need + 1] = m:id()
                        elseif g.handles == nil then
                            g.handles = {}
                            for _, l in ipairs(own) do g.handles[l:get("lod/auto/level").index] = l:get("Mesh3d") end
                        end
                    end
                end
            end
            w.fresh = {}
            w.look = { order = order, groups = groups, at = 1, again = again }
        else
            break
        end
        worked = true
    until budget:over_budget()
    work:set_changed()
end):in_set("lod/auto/work"):after("lod/auto/watch"):run_if({
    Query[{ with = { "lod/auto" } }],
    Option[Res["lod/auto/work"]],
}, function(carriers, work)
    local w = work and work:get()
    return w ~= nil and not carriers:is_empty() and (w.job ~= nil or w.look ~= nil or w.dirty)
end)

-- Fresh slots: Bevy 0.17 gives every `VisibilityRange` a new slot in the renderer's table of ranges
-- whenever any range is added, changed or removed, but hands a mesh its slot only when one of the
-- mesh's own components changes. A mesh that stood still meanwhile keeps its old slot, and the
-- renderer fades it by another mesh's range, often to nothing, while `ViewVisibility` still counts
-- it seen. So in such a frame the `ViewVisibility` of every mesh with a range, the artist's too, is
-- marked changed, its value kept: Bevy takes such a mesh into the renderer again, slot and all.
-- `ViewVisibility`, not the range, as only the renderer watches it change (`collider/mesh` and
-- `collider/bb` watch ranges), and marking it can't set this system off again. Last, after the
-- frame's ranges have landed and Bevy has worked out what is seen.
app:add_systems(Last, {
    Query[{ changed = { "VisibilityRange" } }],
    Query[{ removed = { "VisibilityRange" } }],
    Query[{ with = { "VisibilityRange", Mut["ViewVisibility"] } }],
}, function(changed, removed, ranged)
    if changed:is_empty() and removed:is_empty() then return end
    for _, e in ipairs(ranged:iter_mut()) do e:get_mut("ViewVisibility"):set_changed() end
end):in_set("lod/auto/fresh_slots")

-- The carrier gone and none left: each original loses the range the mod gave it. The levels, marked
-- `lod/auto/level`, `mod_registry` takes as the mod stops.
app:add_systems(Update, {
    Query[{
        with = { "Mesh3d" },
        without = { "lod/auto/level" },
        optional = { "Children", "VisibilityRange" },
    }],
    Query[{ with = { "lod/auto/level" } }],
    Option[Res["lod/auto/work"]],
    Commands,
}, function(meshes, levels, work, commands)
    local ranged = work and work:get().ranged or {}
    for _, m in ipairs(meshes:iter()) do
        if ranged_by_mod(m, levels, ranged) then commands:entity(m:id()):try_remove("VisibilityRange") end
    end
end):in_set("lod/auto/removed"):run_if({
    Query[{ removed = { "lod/auto" } }],
    Query[{ with = { "lod/auto" } }],
}, function(removed, carriers)
    return not removed:is_empty() and carriers:is_empty()
end)

return {
    defaults = {
        ["lod/auto"] = {
            min_triangles = 500,
            fade = 1,
            pixel = 0.001,
            merge = 1.25,
            fractions = { 0.5, 0.25, 0.1 },
        },
    },
}
