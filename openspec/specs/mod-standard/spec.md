# mod-standard Specification

## Purpose
What `agent-docs/mod-standard.md` must tell an agent writing or auditing a mod, so that mods stay isolated units that clean up after themselves.

## Requirements

### Requirement: The standard warns against marking entities a mod did not spawn
The mod standard SHALL say that a mod never puts its sub-component on an entity it did not spawn, because removing the mod's component from the parent despawns it, and SHALL say where such state goes instead (the carrier, as entity values).

#### Scenario: A mod that redraws a model's meshes
- **WHEN** an agent writes a mod that swaps the material of a loaded model's meshes and keeps the originals
- **THEN** the standard tells it to keep the originals on the carrier, not on the meshes

### Requirement: The standard tells a scene query what a sensor is
The mod standard SHALL say that a Rapier scene query sees sensors unless its filter excludes them, and that a query standing for sight, ground, solidity or where something lands passes `flags = "EXCLUDE_SENSORS"`. Its Design review checklist and the mod audit SHALL check it.

#### Scenario: A line-of-sight check
- **WHEN** an agent writes a mod whose system casts a ray to decide whether one entity sees another
- **THEN** the standard tells it to pass `flags = "EXCLUDE_SENSORS"`, and an audit flags the ray if it does not

#### Scenario: A query meant to find triggers
- **WHEN** an agent writes a query whose purpose is to find the triggers at a point
- **THEN** the standard lets it leave sensors in
