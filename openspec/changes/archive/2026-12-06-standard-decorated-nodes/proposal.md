## Why

The standard says (Links between entities) that when a mod's component is removed from a parent that stays, `mod_registry` despawns the parent's descendants marked with one of the mod's sub-components, so a mod marks the children it spawns and writes no cleanup for them. It does not say the other side: a mod that marks an entity it did not spawn (a node of a model it draws on, a mesh whose material it swaps) gets that entity despawned when its tag goes.

Found in a world's creature mods: two mods kept `<mod>/original` on the meshes of a loaded model they redrew, and taking a tag off deleted the creature's body. They now keep that state on the carrier as entity values and undo their changes in an `On[Remove]` observer.

## What Changes

`agent-docs/mod-standard.md`, Links between entities, after the despawn rule:

- "Never put your sub-component on an entity you did not spawn, such as a node of a loaded model you draw on: removing your component from the parent despawns it. Keep what you need about such entities on the carrier, as entity values, and undo your changes to them when your component is removed."
- The audit's checklist gets the matching item.

## Capabilities

### New Capabilities
- `mod-standard`: the standard warns against marking entities a mod did not spawn.

## Impact

- `agent-docs/mod-standard.md` (free tier). No code change; the registry's behaviour stays.
