-- hide_head's client half. `hide_head` reaches only its owner, so a player here with it is this
-- client's own: from inside its own head, a first-person eye would see its face. The model's heads
-- are shrunk to nothing each frame, after animation has posed them and before transforms propagate,
-- so whatever they carry collapses on this screen alone. Every other client draws the head.
--
-- The heads are the joints named `joint`, or with none, each skeleton's head
-- (`avatar/shared/head.lua`): a model with a face of its own (a MetaHuman's) has two, and the face
-- would float before the eye with the body's head alone shrunk. A clip that keys no scale leaves
-- what was written, so each head's scale as found is kept, and put back when `hide_head` goes.
--
-- hide_head/joints = { { entity, scale }, ... }   the heads under the player's model, each with its
--                                                 scale as found

local AnimationSystems = require("bevy::app::AnimationSystems")
local TransformSystems = require("bevy::transform::TransformSystems")
local Head = require("modules/avatar/shared/head.lua")

local function clean(n)
    local raw = type(n) == "table" and n.name or n
    return type(raw) == "string" and (raw:gsub('^"(.*)"$', '%1')) or nil
end

-- The heads, found again whenever they may have changed: nodes arrive (`Name` added), a skin
-- arrives (it says which nodes are joints), a head's entity goes (the engine takes it out of the
-- list, a change), or `hide_head` arrives or changes. Written only when they differ; a head held no
-- more goes back to its scale as found.
app:add_systems(Update, {
    Query[{ with = { "hide_head" }, optional = { "hide_head/joints" } }],
    Query[{ with = { Mut["Transform"] }, optional = { "Name" } }],
    Query[{ with = { "SkinnedMesh" } }],
    Commands,
}, function(players, nodes, skins, commands)
    for _, p in ipairs(players:iter()) do
        local want = p:get("hide_head").joint
        local below = nodes:iter_descendants(p:id())
        local joints = {}
        for _, s in ipairs(skins:iter_many(below)) do
            for _, j in ipairs(s:get("SkinnedMesh").joints or {}) do joints[#joints + 1] = j end
        end
        local candidates = {}
        for _, n in ipairs(nodes:iter_many(below)) do
            local name = n:has("Name") and clean(n:get("Name")) or nil
            local fits = name ~= nil and (want ~= nil and name == want or want == nil and Head.is_head(name))
            if fits and want == nil and #joints > 0 then
                fits = false
                for _, j in ipairs(joints) do
                    if j == n:id() then
                        fits = true
                        break
                    end
                end
            end
            if fits then
                local up = {}
                for _, a in ipairs(nodes:iter_many(nodes:iter_ancestors(n:id()))) do
                    if a:id() == p:id() then break end
                    up[#up + 1] = a:has("Name") and clean(a:get("Name")) or ""
                end
                candidates[#candidates + 1] = { id = n:id(), scale = n:get("Transform").scale, up = up }
            end
        end
        local picked = {}
        if want == nil then
            picked = Head.pick(candidates)
        else
            for i = 1, #candidates do picked[i] = i end
        end
        local held = p:has("hide_head/joints") and p:get("hide_head/joints") or {}
        local found = {}
        for _, i in ipairs(picked) do
            local c = candidates[i]
            -- A head already held is shrunk now: its scale as found is the one kept.
            local scale = c.scale
            for _, old in ipairs(held) do
                if old.entity == c.id then scale = old.scale end
            end
            found[#found + 1] = { entity = c.id, scale = scale }
        end
        local same = #held == #found
        for i = 1, same and #found or 0 do
            same = same and held[i].entity == found[i].entity
        end
        for _, old in ipairs(same and {} or held) do
            local kept = false
            for _, link in ipairs(found) do kept = kept or link.entity == old.entity end
            local j = not kept and old.entity ~= nil and nodes:iter_many_mut({ old.entity })[1] or nil
            if j ~= nil then j:get_mut("Transform").scale = old.scale end
        end
        if not same and #found > 0 then
            commands:entity(p:id()):insert({ ["hide_head/joints"] = found })
        elseif not same then
            commands:entity(p:id()):remove("hide_head/joints")
        end
    end
end):in_set("hide_head/find"):run_if({
    Query[{ added = { "Name" } }],
    Query[{ added = { "SkinnedMesh" } }],
    Query[{ ["or"] = { added = { "hide_head" }, changed = { "hide_head", "hide_head/joints" } } }],
}, function(nodes, skins, players)
    return not (nodes:is_empty() and skins:is_empty() and players:is_empty())
end)

app:add_systems(PostUpdate, {
    Query[{ with = { "hide_head", "hide_head/joints" } }],
    Query[{ with = { Mut["Transform"] } }],
}, function(players, heads)
    for _, p in ipairs(players:iter()) do
        local size = p:get("hide_head").scale
        local list = p:get("hide_head/joints")
        for _, link in ipairs(list) do
            local j = link.entity ~= nil and heads:iter_many_mut({ link.entity })[1] or nil
            if j ~= nil then j:get_mut("Transform").scale = { x = size, y = size, z = size } end
        end
    end
end):in_set("hide_head/shrink"):after(AnimationSystems):before(TransformSystems.Propagate)

-- `hide_head` taken off (its heads go with it), or no head found any more: each head back to its
-- scale as found, for a clip that keys none.
app:add_systems(First, {
    Query[{ ["or"] = { removed = { "hide_head/joints" } }, optional = { "hide_head/joints" } }],
    Query[{ with = { Mut["Transform"] } }],
}, function(removed, heads)
    for _, p in ipairs(removed:iter()) do
        local list = p:has("hide_head/joints") and p:get("hide_head/joints") or {}
        for _, link in ipairs(list) do
            local j = link.entity ~= nil and heads:iter_many_mut({ link.entity })[1] or nil
            if j ~= nil then j:get_mut("Transform").scale = link.scale end
        end
    end
end):in_set("hide_head/removed")

return {}
