Implements hello-plans:follow-world-offset

## Why

`transform/follow` says its `offset` is world space, but it undoes only the parent's rotation, never its scale. A follower of a scaled parent sits at scale × offset. Every library camera eye follows its carrier, so a scaled player's eye is misplaced: a game that scales its players to 0.85 and puts the first-person eye on the character's eyes finds the eye about 10 cm low, at the chin.

## What Changes

- **BREAKING** (behaviour only): `transform/follow` undoes the parent's scale as well as its rotation. `offset` is the follower's world-space offset whatever the parent's scale. Followers of unscaled parents do not move.
- `scope/portal/view`'s label, whose offset is a height in the portal's own units, converts that height to world space by the portal's scale, so labels over scaled portals stay where they are.
- Manifests and suites for both, and a `camera/3d` case on a scaled carrier.

## Capabilities

### New Capabilities

None here: the contract is the store's `follow-offset` spec.

### Modified Capabilities

None.

## Impact

- `Hello-Library/assets/modules/transform/follow/` (code, manifest, suite).
- `Hello-Library/assets/modules/scope/portal/view/` (label, manifest, suite).
- `Hello-Library/assets/modules/camera/3d/tests/`.
- Any world with a scaled carrier and a `camera/3d`, `camera/2d` or `camera/vr` mirror eye sees that eye move from scale × offset to offset.
