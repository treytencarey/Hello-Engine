# mod-standard Specification

## Purpose
What `agent-docs/mod-standard.md` must tell an agent writing or auditing a mod, so that mods stay isolated units that clean up after themselves.

## Requirements

### Requirement: The standard warns against marking entities a mod did not spawn
The mod standard SHALL say that a mod never puts its sub-component on an entity it did not spawn, because removing the mod's component from the parent despawns it, and SHALL say where such state goes instead (the carrier, as entity values).

#### Scenario: A mod that redraws a model's meshes
- **WHEN** an agent writes a mod that swaps the material of a loaded model's meshes and keeps the originals
- **THEN** the standard tells it to keep the originals on the carrier, not on the meshes
