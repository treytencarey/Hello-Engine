Implements hello-plans:zone-sensor-never-solid

## Why

A sensor zone can be a solid box for two physics steps. `zone/shape` inserts `Collider3d` and `collision_trigger`, and relies on `collision_trigger/init` to add `Sensor3d` in the same frame. When `collision_trigger` is required again (a scene spawning again), its init does not run in that frame, Rapier builds the shape solid, and a body inside it is shoved out. Measured in Backrooms' `maps/level0`: after the boot's scene re-spawn, all 18 new zones lack `Sensor3d` for two frames, and a capsule inside a light box is pushed 0.8 to 1.5 m in every run. The measurement and the options are in the master.

## What Changes

- `zone/shape`: a zone's `Collider3d` never exists without `Sensor3d`. Proposed: the shape goes on only once the zone holds `Sensor3d`. Fallback: `zone` inserts `Sensor3d` with the shape. The probe in the suite comes first.

## Capabilities

Specs stay in the store: hello-plans:zone-sensor-never-solid (`zone`).

## Impact

`Hello-Library/assets/modules/zone/server/init.lua`, `zone/agent-docs/manifest.md`, `zone/tests/test_zone.lua`. With the fallback, `collision_trigger/agent-docs/manifest.md` too. Kinds (`zone/key`, `zone/pass_through`, `zone/light` in Backrooms) unchanged. Backrooms reruns `maps/level0` after.
