---
depends_on: [animation, camera, core/net]
conflicts_with: []
exposes: [avatar/look, avatar/look/aim, avatar/look/sent, avatar/look/shown, avatar/look/joints]
keywords: [head turn, look at, neck, head tracking, look direction, mixamo, metahuman, unreal]
---

# avatar/look

Where a player looks, shown on its body on every screen, on any skeleton. The owner's client sends its camera's yaw and pitch. Every client turns that player's neck and head toward it after animation has posed the model: the turn from the body, within `yaw_limit` and `pitch_limit`, is shared down a chain of joints. Past the yaw limit, `facing/look` turns the body. It needs no first-person camera and no `avatar` component: a third-person game uses it as it is, and a camera mod that puts its eye at the head joint sees the head turned.

With no joints named, each client finds them on the model: every skeleton's head and the necks above it, by name among the skin's joints (`avatar/shared/head.lua`). That reads Mixamo, Unreal's mannequin and a MetaHuman, Character Creator, VRM, Daz and 3ds Max's Biped. A model with a face skeleton of its own (a MetaHuman's face exported apart from its body) has two heads, and both turn. A rig whose names say neither (Rigify's `DEF-spine.006`) names its joints in `chain`.

## Components

- `avatar/look = { from, chain, yaw_limit, pitch_limit, send_rate, ease }`: on the player, added by a game on the server and synced to every client; its value crosses whole, and the defaults are declared on both sides (`shared/`). A game adds it where the head is not turned otherwise (in VR, `vr/avatar` turns the head with the headset).

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `from` | the `Name` of the joint the chain hangs from; read with `chain`, and absent there, the joint above the chain's highest | found |
  | `chain` | `{ { joint, share }, ... }`: the `Name`s of the joints that turn, top of the spine to the head, each taking `share` of the turn; a joint between `from` and the head it does not name is carried along with no turn of its own | found: the necks above each head and the head; the head takes half, the necks the other half, the one nearest the spine the most (Unreal's `neck_01` 0.3, `neck_02` 0.2, `head` 0.5; Mixamo's `Neck` 0.5, `Head` 0.5); with no neck the head takes it all |
  | `yaw_limit` | radians the head turns from the body, at most | 55° (`facing/look`'s threshold) |
  | `pitch_limit` | radians the head tips up or down, at most (the camera itself goes further) | 40° |
  | `send_rate` | times a second the owner sends its look, at most | 10 |
  | `ease` | how much of the way to an arrived look another client's copy moves each second | 10 |

- `avatar/look/aim = { yaw, pitch }`: the owner's look, `camera.yaw` and `camera.pitch` rounded to a hundredth of a radian, so a still look sends nothing. Written by the owner's client (the one whose own net is the player's `core/net/owner`; a `camera` does not say so, as other clients' copies may carry one), synced with client authority to the server and every client. The server half declares the sync.
- `avatar/look/sent = { at }`: on the owner's client, when it last sent.
- `avatar/look/shown = { yaw, pitch }`: on every other client, the look as shown, eased toward `avatar/look/aim`, the yaw the short way round.
- `avatar/look/joints = { { { entity, share, rest }, ... }, ... }`: on each client, one chain per skeleton: every joint below `from` down to the head, top down, with its share (0 for one the chain does not turn) and its rotation as found. Found once the model's scene has spawned, and again when nodes or a skin arrive, a joint goes, or `avatar/look` changes; written only when it differs.
- It writes the turned joints' `Transform.rotation`, nodes of the model's scene that `animation` spawned. Each is put back to its rotation as found before the clips sample, so the turn is laid over this frame's pose whether or not a clip writes that joint, and never builds up. Taken off, each goes back to its rotation as found.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First (server) | `avatar/look/sync` | On `avatar/look` added or the player's `core/net/sync` changed: `avatar/look/aim`'s entry, client authority, to everyone |
| First (server) | `avatar/look/unsync` | `avatar/look` taken off a player that stays: its sync entry goes |
| Update (client) | `avatar/look/send` | Polls the player this client owns: its rounded look into `avatar/look/aim` when it changed and the last send is `1 / send_rate` old |
| Update (client) | `avatar/look/ease` | Polls the players this client does not own: `avatar/look/shown` toward `avatar/look/aim` |
| Update (client) | `avatar/look/reset` | Each turned joint back to its rotation as found |
| Update (client), after `avatar/look/reset` | `avatar/look/find` | On a `Name` or `SkinnedMesh` added, `avatar/look` added or changed, or `avatar/look/joints` changed (a joint despawned): the heads (the nodes named as `chain`'s last joint, or the skin's joints named as a head, those hanging from a neck, else the shallowest) and up from each to `from`; written when it differs |
| First (client) | `avatar/look/removed` | `avatar/look/joints` removed (with `avatar/look`): each turned joint back to its rotation as found |
| PostUpdate (client), after `AnimationSystems`, before `TransformSystems::Propagate` | `avatar/look/pose` | Each player, looking where its camera does if this client owns it, else where `avatar/look/shown` does: the look's turn from the body, clamped; down each chain, a joint's parent's world turn starts at the first joint's parent's (`from`, as last propagated, through its `ChildOf`) and takes on each joint's rotation; a joint with a share is turned by its share about the body's up and right, its parent's turn undone and done again, over the clip's rotation |

## Use

```lua
-- on the server, where the head should follow the look: found on the model
commands:entity(player):insert({ ["avatar/look"] = {} })

-- a rig whose joints say neither neck nor head: name them
commands:entity(player):insert({ ["avatar/look"] = {
    from = "DEF-spine.003",
    chain = { { joint = "DEF-spine.004", share = 0.3 }, { joint = "DEF-spine.005", share = 0.2 }, { joint = "DEF-spine.006", share = 0.5 } },
} })

-- in VR, where the headset turns the head
commands:entity(player):remove("avatar/look")
```

## Notes

- The owner's own body turns from its camera with no delay; only other screens see the sent look, at up to `send_rate` with easing.
- `from`'s world turn is the last propagation's, a frame behind the clip, which is not seen in the turn.
- A name is read lowercased, without a trailing index (`neck_01`, Blender's `Head.001`): a head's ends with `head`, whatever comes before (`mixamorig:Head`, `CC_Base_Head`, `J_Bip_C_Head`), and a neck's holds `neck` (`neckUpper`, `CC_Base_NeckTwist01`). Only the skin's joints count, so a mesh named like a head (`SM_Box_Head`) is never one, and a joint below the head (a face's `FACIAL_C_Forehead`) hangs from the head, not a neck. Names given in `chain` are used exactly.
- It does not use `avatar/rig`: adding the rig would keep `avatar` from adding `avatar/solver` with the first hand request, and the rig's handles skip the joints between `Neck` and `Head`.

## Tests

`tests/test_look.lua` (client, headless), on the library's test models (`avatar/tests/fixtures`) and two the suite builds from the Unreal one (a second skeleton for the face, which no clip writes; necks named as no rule knows them, a head with Blender's index), each head measured against a copy that does not look: K1 the owner's look sent rounded, a still look sends nothing more, the joints written once, a second move within `1 / send_rate` waits · K2 40° turns the head 40° on both skeletons with no names given, the necks their shares, on a body facing elsewhere, with a third-person camera · K3 90° turns it only to the 55° limit · K4 30° down tips it 30°, 70° down only to 40° · K5 another client's copy eases round to a sent look and pitch, whatever its own camera says · K6 both heads of the two-skeleton model turn · K7 with no neck named, the skin's head turns by the whole look, not the mesh named like one or a deeper joint · K8 a chain naming only the head carries the joints between, and one naming a joint the model lacks finds nothing · K9 a hot reload turns the head once · K10 the model replaced: its joints found and turned · K12 the face's chain changed while turned: each head turns once · K11 taken off, the head is the clip's, and the face's put back. `tests/test_look_server.lua` (server, headless): the sync entries and the defaults.
