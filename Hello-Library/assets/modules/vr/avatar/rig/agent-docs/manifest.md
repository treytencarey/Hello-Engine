---
depends_on: [animation]
conflicts_with: []
exposes: [vr/avatar/rig, vr/avatar/rig/names, vr/avatar/rig/settle, vr/avatar/rig/bone, vr/avatar/rig/handles, vr/avatar/rig/of, vr/avatar/rig/bones, vr/avatar/rig/spine, vr/avatar/rig/arm, vr/avatar/rig/leg, vr/avatar/rig/finger]
keywords: [skeleton, bones, humanoid, rig, avatar, vr, discovery, mixamo, unreal]
---

# vr/avatar/rig

The humanoid skeleton of the model `animation` draws under a body, found on this client by name and shape. Each bone a part of the avatar poses gets a handle: an entity of this mod's own, linked to the bone and to the body by two relationships, with that part's data. A mod that poses part of the body reads its bones through the body's handles, without walking the model and without anything being added to the model's entities but the engine's list. Client only, never synced: `vr/avatar` adds it on the first tracked pose and takes it off with itself.

## Components

- `vr/avatar/rig = { ready, error, revision, measure, unmapped }`, on the body. Added empty by whoever wants the rig (`vr/avatar`); this mod writes the rest when it has looked. It holds no entity.
  - `ready`: found; `false` with `error` when none could be; absent while looking.
  - `revision`: counts each finding, so what was kept for an older skeleton can start again.
  - `measure`: `{ arm_left, arm_right, upper_left, lower_left, upper_right, lower_right, spine_len, leg_len, eye_height }`, in the model's own metres; `eye_height` is two fifths of the way up the head bone, above the model's origin (its floor).
  - `unmapped`: the optional roles not found.
  - The bones themselves are only on the handles (below).
- `vr/avatar/rig/names = { strip_prefixes, side_affixes, anchors, finger_tokens, finger_skip, leaf_markers, twist_markers }`: more names a model's bones may have, put on the body by a game whose model names its bones otherwise. Each list is added before the defaults' (`anchors = { <role> = { tokens } }`, `finger_tokens = { <finger> = { ... } }`, `side_affixes = { { pat, side } }`), lowercase, as the defaults in `init.lua`. Read only while the rig is looked for; a change after that takes effect at the next look (a model spawned again). Example: `{ strip_prefixes = { "zzbone." } }` for bones named `zzbone.LeftHand`.
- `vr/avatar/rig/settle = { frames_left, last_count, stable }`: while the rig is being looked for.

A handle, one for each bone a part poses, spawned in the walk's order (a parent before its children):

- `vr/avatar/rig/bone = { entity = <the model's bone>, role, name, rest, rest_p, dir, len, rest_scale, up }`: the link to the bone, a relationship declared in this mod's return value: `relationships = { ["vr/avatar/rig/bone"] = { target = "vr/avatar/rig/handles", linked_spawn = true } }`. `role` is `Hips`, `Spine`, `Chest`, `UpperChest`, `Neck`, `Head`; per side `Shoulder`, `UpperArm`, `LowerArm`, `Hand`, `UpperLeg`, `LowerLeg`, `Foot` (`LeftHand`); a forearm's twist bones `<Side>LowerArmTwist<k>`; a finger's segments `<Side><Finger><k>` (`LeftIndex2`, base 1); and `Top`, the topmost node the solve writes (the armature on most rigs), with `rest_scale`. `dir` is the way the bone points in its own space, toward the bone it aims at (the hand at its middle finger), `len` the distance there in metres, `rest` and `rest_p` its rotation and translation as found, `up` the role of the nearest bone above it with a handle (none on `Top`): a part finds the bone a bone hangs from among its own by it, through any nodes between (an Unreal spine's `spine_02`). A model spawned again despawns its bones, and they take their handles.
- `vr/avatar/rig/handles`: on a model's bone, its handles, kept by the engine. Mods read it and never write it.
- `vr/avatar/rig/of = { entity = <the body> }`: the link to the body: `relationships = { ["vr/avatar/rig/of"] = { target = "vr/avatar/rig/bones", linked_spawn = true } }`. A body despawned takes its handles.
- `vr/avatar/rig/bones`: on the body, its handles in the walk's order, kept by the engine. Read with `query:iter_many(body:get("vr/avatar/rig/bones"))`.

and the part that poses the bone, plain data, one on each handle but `Top`'s:

- `vr/avatar/rig/spine = { front, height, from_look }` on `Hips` to `Head`. The model's front at rest (across the shoulders and up the spine, or glTF's +Z without both shoulders) gives the hips' `front`, in their own space, and the head's `from_look`, its rest rotation from a headset looking along it (a headset looks down its -Z). The hips' `height` is above the model's origin.
- `vr/avatar/rig/arm = { side, bend, rest_in_upper, rest_in_lower, palm, along }` on each arm's bones: an upper arm's `bend` is the way its elbow folds in its own space (toward the model's front, as a rest pose's straight arms cannot say), a forearm's `rest_in_upper` its rest rotation in the upper arm's space, a hand's `rest_in_lower` in the forearm's and `palm` its palm's normal in its own space (across its length and its thumb's first segment; none on a hand with no thumb), a twist bone's `along` how far along the forearm it sits (0 at the elbow, 1 at the wrist).
- `vr/avatar/rig/leg = { side, bend, height, from_hips, rest_in_upper, stance, rest_facing }` on each leg's bones: an upper leg's `bend` (the way its shin swings as the knee folds, away from the model's front), `height` and `from_hips` (its joint from the hips, turned to face +Z); a lower leg's `rest_in_upper`; a foot's `height` (the ankle's), `stance` (where it stands under the hips, flat, turned to face +Z) and `rest_facing` (its rest rotation turned to face +Z).
- `vr/avatar/rig/finger = { side, finger, segment, curl_axis }` on each segment: `curl_axis` is the axis it closes about in its own space.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First | `vr/avatar/rig/look` | On `vr/avatar/rig` added, and again after this mod's reload (which reaps the handles it spawned): look for the rig, adding `vr/avatar/rig/settle` |
| Observer | `On<SceneInstanceReady>` | Each scene spawned on the model of a body with a rig: look again, with a whole budget. Assets download on demand and can be switched out, so a scene can arrive after the rig gave up, replace the one it was found on, or come with another model named |
| Update | `vr/avatar/rig/discover` | A bounded retry, so it polls, for 240 frames. Once the model's descendants have held their count for three tries: the tree from their depth-first walk and each one's count of children; the skins' joints (`SkinnedMesh.joints`) as the only bones; the rig found; the body's old handles despawned and new ones spawned; `vr/avatar/rig` written and `settle` taken off. Out of tries: `ready = false` with the reason |
| First | `vr/avatar/rig/removed` | When `vr/avatar/rig` is removed from a body that stays: its handles are despawned |

## Use

A world doesn't add it; `vr/avatar` does. A mod posing part of the body reads its own bones:

```lua
-- the fingers of every body with a rig
app:add_systems(PostUpdate, {
    Query[{ with = { "vr/avatar/rig" }, optional = { "vr/avatar/rig/bones" } }],
    Query[{ with = { "vr/avatar/rig/bone", "vr/avatar/rig/finger" } }],
    Query[{ with = { Mut["Transform"] } }],
}, function(bodies, segments, bones)
    for _, body in ipairs(bodies:iter()) do
        for _, h in ipairs(segments:iter_many(body:get("vr/avatar/rig/bones") or {})) do
            local bone = bones:iter_many_mut({ h:get("vr/avatar/rig/bone").entity })[1]
            -- h:get("vr/avatar/rig/finger").curl_axis ...
        end
    end
end)
```

## Notes

- How a skeleton is read: the hips, head, neck, hands and feet are found by name, the shallowest joint whose name ends with a token once a namespace (`mixamorig:`), a side (`Left`, `_l`) and an index (`_01`) are taken off; everything between them by the skeleton's shape. Twist bones and tip markers are not links. A finger starts at the shallowest joint naming it that is not a metacarpal. A spine longer than three links gives `Spine` its first, `UpperChest` its last and `Chest` its middle. A bone's length runs to the bone it aims at through any between (an Unreal hand to its middle finger, past the metacarpal). Read this way: Mixamo's skeleton and Unreal's mannequin, which a MetaHuman uses. The default names are a table in `init.lua`; a body's `vr/avatar/rig/names` adds to them.
- Which way a finger closes is read from the hand, as a rest pose's fingers are near straight and their bends say nothing: the palm's side is the side of the knuckle line the thumb's base sits on (on Mixamo, an Unreal mannequin and a MetaHuman, where the rest pose's palm faces). A finger closes toward it; the thumb, its pad facing the fingers, crosses the palm toward the pinky. Each turns about the normal of its length and that way, carried into each segment's own space.
- Only a skin's joints are bones, so a mesh named like one (`SM_Head`) is never taken for it.
- The handles are the mod's own entities, so nothing is added to the model's bones but the engine's `vr/avatar/rig/handles`. A reload reaps them, and the rig is looked for again: its `revision` counts up, and the body plays its clip for the few frames that takes.
- Suite: `tests/test_avatar_rig.lua`, the rig found on both test models (`vr/avatar/tests/fixtures`) through `animation` and `vr/avatar`, and on a model whose file arrives after the rig gave up and is then switched for the other skeleton; the handles, their links and parts, their order, each one naming the handle above it, each hand's palm, and their going with the rig, the model, the body and a reload; and a model whose bones carry a prefix only `vr/avatar/rig/names` knows.
