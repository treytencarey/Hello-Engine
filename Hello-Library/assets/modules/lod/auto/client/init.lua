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
-- Lua resource lod/auto/work: job, the mesh in hand; dirty, a look over the world is due; done,
-- known and skip, by mesh asset: its levels' distances, its triangle count, and that it gets none;
-- read, the meshes whose next change is the mod's own read; fresh, the mesh entities landed this
-- frame, which the next look takes; ranged, by mesh entity, where the range the mod gave it ends.
-- Paced by `LuaFrameBudget`.
local Assets = require("bevy::asset::Assets")
local Mesh = require("bevy::mesh::Mesh")
local Vec3 = require("bevy::math::Vec3")
local LuaFrameBudget = require("bevy_lua_ecs::lua_frame_budget::LuaFrameBudget")
local Option = require("std::option::Option")
local Simplify = require("modules/lod/auto/client/simplify.lua")

-- A mesh asset's name for the work: its handle, written out.
local function key_of(handle) return tostring(handle) end

-- A mesh's list of indices, as the engine gives it: `{ U32 = { list } }` or `{ U16 = { list } }`.
local function index_list(indices)
    local by = indices and (indices.U32 or indices.U16)
    return by and by[1]
end

local function range(from, to, fade)
    local fade_in = from > 0 and fade or 0
    local stop = to or 1e9
    return {
        start_margin = { start = from, ["end"] = from + fade_in },
        end_margin = { start = stop, ["end"] = stop + fade },
        use_aabb = false,
    }
end

-- Gives a copy the levels in `done`, from the handles in `handles` (kept index to handle), its
-- distances times the largest of its world scales; `ranged` keeps where its own range ends.
local function give(commands, m, done, handles, fade, ranged)
    local s = m:has("GlobalTransform") and Vec3.max_element(Vec3.abs(m.GlobalTransform:compute_transform().scale)) or 1
    local starts = {}
    for j, i in ipairs(done.kept) do starts[j] = done.distances[i] * s end
    for j, i in ipairs(done.kept) do
        commands:spawn({
            Mesh3d = handles[i],
            ["MeshMaterial3d<StandardMaterial>"] = m:get("MeshMaterial3d<StandardMaterial>"),
            Transform = {},
            VisibilityRange = range(starts[j], starts[j + 1], fade),
            -- The original's bounds hold every level, as a level only keeps its corners; given here,
            -- as Bevy can't compute them once a level's mesh has gone to the render world.
            Aabb = m:get("Aabb"),
            ["lod/auto/level"] = { index = i },
            ChildOf = m:id(),
        })
    end
    commands:entity(m:id()):try_insert({ VisibilityRange = range(0, starts[1], fade) })
    ranged[tostring(m:id())] = starts[1]
end

-- Takes a copy's levels and its range away.
local function take(commands, m, levels, ranged)
    for _, l in ipairs(levels:iter_many(m:get("Children") or {})) do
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
    return #levels:iter_many(m:get("Children") or {}) > 0 or mine(m, ranged)
end

-- A mesh that ends with no levels: kept from looks until its asset changes, named once in the log.
local function skip(w, key, reason)
    if not w.skip[key] then print(("[lod/auto] %s: no levels (%s)"):format(key, reason)) end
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
        commands:init_resource("lod/auto/work", { dirty = true, done = {}, known = {}, skip = {}, read = {}, fresh = {}, ranged = {} })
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
        if #levels:iter_many(m:get("Children") or {}) > 0 then take(commands, m, levels, w.ranged) end
    end

    -- A mesh asset changed: its levels are stale on every copy. Each of the mod's own reads of a
    -- mesh, one a frame, marks it changed too, the next frame, before the next read; those are
    -- passed over.
    local seen_read = {}
    for _, m in ipairs(refilled:iter()) do
        local key = key_of(m:get("Mesh3d"))
        if w.read[key] then
            seen_read[key] = true
        else
            touched = true
            if ranged_by_mod(m, levels, w.ranged) then take(commands, m, levels, w.ranged) end
            w.done[key], w.known[key], w.skip[key] = nil, nil, nil
            if w.job and w.job.key == key then w.job = nil end
        end
    end
    for key in pairs(seen_read) do w.read[key] = nil end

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

    if touched or next(seen_read) then
        if touched then w.dirty = true end
        work:set_changed()
    end
end):in_set("lod/auto/watch"):run_if({ Option[Res["lod/auto/work"]] }, function(work)
    return work ~= nil
end)

-- The work in hand, until the system's slice of the frame is spent: copies of a finished mesh get
-- its levels, the heaviest mesh waiting (its triangles times its copies) is read, simplified, and
-- its levels made and given to every copy. The unit that can't be split is the engine copying one
-- attribute of a mesh in or out of Lua, so reading and building go an attribute at a time.
app:add_systems(Update, {
    Res[LuaFrameBudget],
    Query[{ with = { "lod/auto" } }],
    Query[{
        with = { "Mesh3d", "MeshMaterial3d<StandardMaterial>" },
        without = { "lod/auto/level" },
        optional = { "Children", "VisibilityRange", "SkinnedMesh", "MeshMorphWeights", "Aabb", "GlobalTransform" },
    }],
    Query[{
        with = { "lod/auto/level", "Mesh3d" },
    }],
    ResMut[Assets[Mesh]],
    ResMut["lod/auto/work"],
    Commands,
}, function(budget, carriers, meshes, levels, assets, work, commands)
    local w = work:get()
    local cfg = carriers:iter()[1]:get("lod/auto")

    -- Each copy of `key` the mod may give levels to.
    local function copies(key)
        local out = {}
        for _, m in ipairs(meshes:iter()) do
            if key_of(m:get("Mesh3d")) == key and candidate(m, levels, w) == key then out[#out + 1] = m end
        end
        return out
    end

    local looked = false
    repeat
        local job = w.job
        if job ~= nil and job.phase == "read" then
            -- One part of the mesh a frame: each read marks the mesh changed, and the edge it makes
            -- next frame is passed over, flagged in `read`.
            local copy = copies(job.key)[1]
            local mesh = copy and assets:get_mut(copy:get("Mesh3d"))
            if mesh == nil then
                w.job, w.dirty = nil, true
                break
            end
            w.read[job.key] = true
            local part = job.parts[job.next_part]
            if part == "shape" then
                -- A mesh with morph targets has `MeshMorphWeights` on its entity, which `candidate` leaves.
                if tostring(mesh:primitive_topology()) ~= "TriangleList" then
                    skip(w, job.key, "not a triangle list")
                    w.job, w.dirty = nil, true
                    break
                end
                job.indices = index_list(mesh:indices())
            else
                local a = mesh:attribute(Mesh[part])
                if a ~= nil then
                    local format, data = next(a)
                    job.attributes[part] = { format = format, data = data }
                    job.present[#job.present + 1] = part
                end
            end
            job.next_part = job.next_part + 1
            if job.next_part > #job.parts then
                local positions = job.attributes.ATTRIBUTE_POSITION and job.attributes.ATTRIBUTE_POSITION.data
                local indices = job.indices
                if indices == nil and positions ~= nil then
                    indices = {}
                    for i = 1, #positions - #positions % 3 do indices[i] = i - 1 end
                end
                if positions == nil or #indices < 3 then
                    skip(w, job.key, positions == nil and "no positions" or "fewer than one triangle")
                    w.job, w.dirty = nil, true
                    break
                end
                -- What a vertex looks like but for its normal: two at one place that differ only in
                -- normal are a hard edge, which a level may keep with a vertex of its own.
                local looks = {}
                for _, name in ipairs({ "ATTRIBUTE_UV_0", "ATTRIBUTE_UV_1", "ATTRIBUTE_COLOR" }) do
                    if job.attributes[name] then looks[#looks + 1] = job.attributes[name].data end
                end
                job.s, job.indices, job.phase = Simplify.new(positions, indices, cfg.fractions, looks), nil, "simplify"
            end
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
                job.phase, job.level, job.part, job.pending, job.handles = "build", 1, 1, {}, {}
            end
        elseif job ~= nil then
            -- A level's attributes copied one at a time, then its mesh made from them. The normal
            -- and tangent come from the vertex a level's vertex takes its normal from, which a new
            -- vertex on a hard edge keeps from its own side.
            local i = job.kept[job.level]
            local level = job.s.levels[i]
            local name = job.present[job.part]
            if name ~= nil then
                local src = job.attributes[name]
                local data = {}
                local shading = name == "ATTRIBUTE_NORMAL" or name == "ATTRIBUTE_TANGENT"
                for n, v in ipairs(shading and level.normals or level.vertices) do data[n] = src.data[v + 1] end
                job.pending[name] = { format = src.format, data = data }
                job.part = job.part + 1
            else
                local mesh = Mesh.new("TriangleList", "RENDER_WORLD")
                for _, n in ipairs(job.present) do
                    local p = job.pending[n]
                    mesh:insert_attribute(Mesh[n], { [p.format] = p.data })
                end
                mesh:insert_indices({ U32 = level.indices })
                job.handles[i] = assets:add(mesh)
                job.pending, job.part, job.level = {}, 1, job.level + 1
                if job.level > #job.kept then
                    -- The copy read gets them; the next look, a frame later, once they have landed,
                    -- gives every other copy the same handles. The handles live on the levels alone,
                    -- so the last copy going frees them.
                    local done = { kept = job.kept, distances = job.distances }
                    local first = copies(job.key)[1]
                    if first ~= nil then give(commands, first, done, job.handles, cfg.fade, w.ranged) end
                    w.done[job.key] = done
                    w.job, w.dirty = nil, true
                    break
                end
            end
        elseif w.dirty and not looked then
            -- A look over the world, once a run, as the levels it gives land after the run: copies of
            -- finished meshes without levels get them from a copy that has them; the heaviest mesh
            -- waiting becomes the job. A look that runs out of time is taken again next frame, as it
            -- keeps what it learned. Copying a mesh's indices is an engine call that can't be split,
            -- after which the run stops.
            looked, w.dirty = true, false
            -- A mesh landed this frame waits for the next look, as a range another writes on it as it
            -- lands has landed by then.
            local copied, out_of_time, again = false, false, false
            local groups, order = {}, {}
            for _, m in ipairs(meshes:iter()) do
                local key = candidate(m, levels, w)
                if key ~= nil and w.fresh[tostring(m:id())] then
                    again = true
                elseif key ~= nil and not w.skip[key] then
                    local g = groups[key]
                    if g == nil then
                        g = { list = {} }
                        groups[key] = g
                        order[#order + 1] = key
                    end
                    g.list[#g.list + 1] = m
                    if w.done[key] and g.handles == nil then
                        local own = levels:iter_many(m:get("Children") or {})
                        if #own > 0 then
                            g.handles = {}
                            for _, l in ipairs(own) do g.handles[l:get("lod/auto/level").index] = l:get("Mesh3d") end
                        end
                    end
                end
            end
            local best, best_weight
            for _, key in ipairs(order) do
                local g = groups[key]
                if w.done[key] then
                    if g.handles ~= nil then
                        for _, m in ipairs(g.list) do
                            if #levels:iter_many(m:get("Children") or {}) == 0 then give(commands, m, w.done[key], g.handles, cfg.fade, w.ranged) end
                        end
                    else
                        -- Its levels went with every copy that had them (a hot reload takes them): the
                        -- copies left lose the range, and the mesh waits to be made again.
                        for _, m in ipairs(g.list) do
                            commands:entity(m:id()):try_remove("VisibilityRange")
                            w.ranged[tostring(m:id())] = nil
                        end
                        w.done[key] = nil
                    end
                end
                if not w.done[key] then
                    if w.known[key] == nil then
                        -- A copy, read only: its triangle count, with no change marked on it.
                        local copy = assets:get(g.list[1]:get("Mesh3d"))
                        copied = true
                        local list = copy and index_list(copy.indices)
                        if copy == nil then
                            skip(w, key, "no CPU copy of the mesh")
                        else
                            w.known[key] = list and #list // 3 or 0
                        end
                        if budget:over_budget() then
                            w.dirty, out_of_time = true, true
                            break
                        end
                    end
                    local tris = w.known[key]
                    if tris ~= nil and tris >= cfg.min_triangles then
                        local weight = tris * #g.list
                        if best == nil or weight > best_weight then best, best_weight = key, weight end
                    end
                end
            end
            w.fresh = {}
            if again then w.dirty = true end
            if out_of_time then break end
            if best ~= nil then
                local parts = { "shape", "ATTRIBUTE_POSITION", "ATTRIBUTE_NORMAL", "ATTRIBUTE_UV_0", "ATTRIBUTE_UV_1",
                    "ATTRIBUTE_TANGENT", "ATTRIBUTE_COLOR" }
                w.job = { key = best, phase = "read", parts = parts, next_part = 1, attributes = {}, present = {} }
                w.dirty = true
            end
            if copied or w.job == nil then break end
        else
            break
        end
    until budget:over_budget()
    work:set_changed()
end):in_set("lod/auto/work"):after("lod/auto/watch"):run_if({
    Query[{ with = { "lod/auto" } }],
    Option[Res["lod/auto/work"]],
}, function(carriers, work)
    local w = work and work:get()
    return w ~= nil and not carriers:is_empty() and (w.job ~= nil or w.dirty)
end)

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
