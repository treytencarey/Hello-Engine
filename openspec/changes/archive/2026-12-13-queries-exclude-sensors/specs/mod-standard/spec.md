## ADDED Requirements

### Requirement: The standard tells a scene query what a sensor is
The mod standard SHALL say that a Rapier scene query sees sensors unless its filter excludes them, and that a query standing for sight, ground, solidity or where something lands passes `flags = "EXCLUDE_SENSORS"`. Its Design review checklist and the mod audit SHALL check it.

#### Scenario: A line-of-sight check
- **WHEN** an agent writes a mod whose system casts a ray to decide whether one entity sees another
- **THEN** the standard tells it to pass `flags = "EXCLUDE_SENSORS"`, and an audit flags the ray if it does not

#### Scenario: A query meant to find triggers
- **WHEN** an agent writes a query whose purpose is to find the triggers at a point
- **THEN** the standard lets it leave sensors in
