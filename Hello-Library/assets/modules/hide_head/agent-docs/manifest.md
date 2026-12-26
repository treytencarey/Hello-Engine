---
depends_on: [animation, avatar]
conflicts_with: []
exposes: [hide_head, hide_head/joints]
keywords: [first person, own head, hide head, head clipping, camera inside head, mixamo, metahuman, unreal]
---

# hide_head

A player's own head, hidden from its own eye, on any skeleton. A first-person eye at the character's eyes sits inside its head, and sees its face, hair or helmet. On the owner's client only, the model's heads are shrunk to nothing each frame, after animation poses them and before transforms propagate: what they carry collapses on that screen, shadow included. Every other client draws the head as usual.

With no joint named, the owner's client finds the heads on the model by name among the skin's joints (`avatar/shared/head.lua`, which is why `avatar` is in `depends_on`): Mixamo, Unreal's mannequin and a MetaHuman, Character Creator, VRM, Daz and 3ds Max's Biped. A model with a face skeleton of its own (a MetaHuman's face exported apart from its body) has two heads, and both shrink, or the face would float before the eye.

## Components

- `hide_head = { joint, scale }`: on the player, added by a game on the server and synced to its owner alone; the server half declares that sync, and the defaults are declared on both sides (`shared/`). Everything it does is the client half's.

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `joint` | the `Name` of the model's joint to shrink, with everything under it; every node of that name | found: each skeleton's head |
  | `scale` | what the joint is shrunk to (not 0, which a skin cannot invert) | 0.001 |

- `hide_head/joints = { { entity, scale }, ... }`: on the owner's client, the heads under the player's model, each with its scale as found. Found once the model's scene has spawned, and again when nodes or a skin arrive, a head goes, or `hide_head` changes; written only when it differs.
- It writes the heads' `Transform.scale`, nodes of the model's scene that `animation` spawned. A clip that keys no scale leaves what was written, so each head goes back to its scale as found when it is held no more, and when `hide_head` goes.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| Update (client) | `hide_head/find` | On a `Name` or `SkinnedMesh` added, `hide_head` added or changed, or `hide_head/joints` changed (a head despawned): the nodes named `joint`, or the skin's joints named as a head (those hanging from a neck, else the shallowest); a head held already keeps its scale as found, and one held no more goes back to it; written when it differs |
| PostUpdate (client), after `AnimationSystems`, before `TransformSystems::Propagate` | `hide_head/shrink` | Each head's scale to `scale` |
| First (client) | `hide_head/removed` | `hide_head/joints` removed (with `hide_head`): each head back to its scale as found |

## Use

```lua
-- on the server, for a first-person player: found on the model
commands:entity(player):insert({ hide_head = {} })

-- a rig whose head is named otherwise
commands:entity(player):insert({ hide_head = { joint = "DEF-spine.006" } })
```

## Notes

- A camera mod that puts its eye at the head joint should scale the eye's offset by the joint above it, not the head's own, so the shrink does not move the eye.
- Hide only what stands before the eye: with the eye at the character's eyes, the head alone is enough; looking down shows the chest and hands.
- A name is read as `avatar/look` reads it (its manifest's Notes): lowercased, without a trailing index, a head's ending with `head`; only the skin's joints count, so a mesh named like a head (`SM_Box_Head`) is never shrunk. A name given in `joint` is used exactly.

## Tests

`tests/test_hide_head.lua` (client, headless), on the library's test models, whose clip keys no scale, and two the suite builds from the Unreal one (a face skeleton with its head named `face_head`; necks named as no rule knows them, a head with Blender's index), each head's world scale against a copy that hides nothing: H1 the heads found with no names, not the mesh named like one or a deeper joint · H2 frame after frame each head under 1 % with what it carries, the neck whole, written once · H3 a name given is used exactly · H4 a hot reload keeps them found and shrunk · H5 the model replaced: its head found and shrunk · H6 `joint` named on the two-headed model: the face's head whole again, the body's shrunk, then taken off, whole · H7 taken off, whole again. `tests/test_hide_head_server.lua` (server, headless): synced to the owner alone, and the defaults.
