Implements hello-plans:zone-sight-carried

## Why

A zone that must see (`sight = true`) skips only the tested player's body on its ray (`Hello-Library/assets/modules/zone/server/init.lua:40-47`). A zone carried by a player (a beam held in hand, its node at the eye) starts inside the carrier's own capsule, so the ray hits the carrier at once and the zone holds nobody.

## What Changes

- `zone`: the sight ray also skips the colliders under the zone's root when that root is a player (the carrier). A zone whose root is no player (a map's node) sees as before.
- Its manifest and a suite case.

## Impact

`zone/server/init.lua`, `zone/agent-docs/manifest.md`, `zone/tests/test_zone.lua`. No other library mod casts a zone's ray; no zone in the library is carried today.
