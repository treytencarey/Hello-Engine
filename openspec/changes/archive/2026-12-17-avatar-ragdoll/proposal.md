Implements hello-plans:ragdoll-death

## Why

A game wants a character to fall limp, for a death or a knockout, without making a clip for it. Every humanoid body the library draws can already have its skeleton found by `avatar/rig`: bones by role, with each bone's direction and length. The avatar parts already pose bones after the clip each frame. A ragdoll is one more part. It needs an engine release where Lua builds Rapier joints with anchors and limits: Rapier's joint builders (`SphericalJointBuilder`, `RevoluteJointBuilder3d`) and `ImpulseJoint3d.new`.

## What Changes

- **New part `avatar/ragdoll` (client).** A body's `avatar/ragdoll = { [<asker>] = { solid? } }` makes it limp on each client where it is written:
  - Jointed physics bodies are spawned from the rig's limb bones, starting from their current pose and the body's speed.
  - The bones follow them, over the clip and every other avatar part.
  - The bodies hit the world, not their own body; `solid = false` lets them fall through it.
  - When the last entry goes, the bones fade back to the clip and the bodies are despawned.
  - Never synced: each client writes its own request from synced state, as `avatar/hands` works.
- **`avatar`'s attach** brings the rig for a ragdoll entry, as it does for a hand entry.

## Capabilities

### New Capabilities

None here: the contract is the master's `avatar-ragdoll` spec (hello-plans:ragdoll-death), its library requirements: the request, collisions, the end, precedence.

### Modified Capabilities

None.

## Impact

- New `Hello-Library/assets/modules/avatar/ragdoll/`: client, manifest and suites.
- `avatar` (attach and removal) and its manifest; the `avatar/rig` manifest names the new reader of its handles.
- Additive: a body nobody asks to go limp is untouched.
- Needs the engine release with the joint builders.
