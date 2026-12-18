Implements hello-plans:ragdoll-any-skeleton

## Why

`avatar/ragdoll` only works on a humanoid. It spawns eleven bodies by `avatar/rig` role and sizes them from a per-role table in fixed metres. A game's own model, a dog, a spider or a tentacle, never goes limp, and a humanoid of unusual build gets average adult limbs. Any skinned model should go limp, its bodies shaped like its mesh.

## What Changes

- **`avatar/ragdoll` for any skeleton** (replaces the humanoid one):
  - The bones come from the skin's joints.
  - Each bone carrying enough of the mesh gets a capsule as thick as the vertices skinned to it. Small bones (fingers, twist bones, tips) merge into the body above, which also replaces the hand collider.
  - Joints are cone-limited ball joints by default, with the rig's humanoid presets (elbow and knee hinges, anatomical limits) when `avatar/rig` is ready, and per-bone overrides.
  - It no longer requires `avatar` or the rig.
- **Unchanged:** the request `avatar/ragdoll = { [<asker>] = { solid } }`, collisions, the fade back, precedence over the avatar parts, impulse joints.
- **BREAKING (behaviour only):** the number of bodies follows the skeleton and mesh, no longer always eleven. The tuning's per-role `radius` table is gone; overrides go by bone name.
- New test fixtures: a skinned four-legged model, and a wider copy of it.

## Capabilities

### New Capabilities

None here: the contract is the master's `ragdoll-any-skeleton` spec, with the `avatar-ragdoll` library scenarios kept.

### Modified Capabilities

None.

## Impact

- `Hello-Library/assets/modules/avatar/ragdoll/` (client, defaults, manifest, suites) and `avatar/tests/fixtures/`.
- The `avatar` and `avatar/rig` manifests.
- Needs an engine build where Lua reads mesh vertex attributes (`Mesh:attribute`) and a skin's inverse bind poses (`Assets<SkinnedMeshInverseBindposes>:get`).
