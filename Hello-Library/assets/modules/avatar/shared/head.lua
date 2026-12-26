-- A skeleton's head and the necks it hangs from, found by name: functions on plain values, for the
-- mods that turn or hide a body's head on any rig (`avatar/look`, `hide_head`).
--
-- A name is read lowercased, without a trailing index (`neck_01`, Blender's `Head.001`). A head's
-- ends with `head`, whatever comes before (`mixamorig:`), and a neck's holds `neck`. That reads Mixamo
-- (`mixamorig:Head`, `mixamorig:Neck`), Unreal's mannequin and a MetaHuman (`head`, `neck_02`,
-- `neck_01`), Character Creator (`CC_Base_Head`, `CC_Base_NeckTwist02`), VRM (`J_Bip_C_Head`), Daz
-- (`head`, `neckUpper`) and 3ds Max's Biped (`Bip01 Head`). The caller passes only a skin's joints
-- where the model has a skin, so a mesh named like a head (`SM_Box_Head`) is never one.

local Head = {}

--- The name lowercased, without a trailing index.
function Head.base(name)
    return (string.gsub(string.lower(name or ""), "[%s_%.%-]*%d+$", ""))
end

function Head.is_head(name)
    return string.sub(Head.base(name), -4) == "head"
end

function Head.is_neck(name)
    return string.find(Head.base(name), "neck", 1, true) ~= nil
end

--- Which candidates are heads, as their places in the list. Each candidate is `{ up = { <name>, ... } }`,
--- the names of the nodes above it, nearest first. Those hanging from a neck are the heads, one per
--- skeleton (a MetaHuman's face exported apart from its body has two), and a joint below a head
--- named like one (a face's `Forehead`) hangs from the head, not a neck. With none hanging from a
--- neck, the shallowest.
function Head.pick(candidates)
    local necked = {}
    for i = 1, #candidates do
        local above = candidates[i].up[1]
        if above ~= nil and Head.is_neck(above) then
            necked[#necked + 1] = i
        end
    end
    if #necked > 0 then
        return necked
    end
    local best = nil
    for i = 1, #candidates do
        if best == nil or #candidates[i].up < #candidates[best].up then
            best = i
        end
    end
    return best and { best } or {}
end

--- How many of the names above a head, nearest first, are its necks: those before the first that
--- is not one.
function Head.necks(up)
    local k = 0
    while up[k + 1] ~= nil and Head.is_neck(up[k + 1]) do
        k = k + 1
    end
    return k
end

--- Each link's share of a look, top down: `k` necks from the one nearest the spine, then the head.
--- The head takes half and the necks the other half, the one nearest the spine the most (`k + 2 - i`
--- parts for the i-th), which on Unreal's two necks is 0.3, 0.2 and 0.5. With no neck the head takes
--- it all.
function Head.shares(k)
    if k == 0 then
        return { 1 }
    end
    local parts = 0
    for i = 1, k do
        parts = parts + (k + 2 - i)
    end
    local out = {}
    for i = 1, k do
        out[i] = 0.5 * (k + 2 - i) / parts
    end
    out[k + 1] = 0.5
    return out
end

return Head
