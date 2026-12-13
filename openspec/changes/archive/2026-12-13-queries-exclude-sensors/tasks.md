## 1. Queries

- [x] 1.1 `Hello-Library/assets/modules/ai/perception/server/init.lua` (line of sight, :71 at `f549df4`): `{ exclude_rigid_body = a:id(), flags = "EXCLUDE_SENSORS" }`.
- [x] 1.2 `Hello-Library/assets/modules/movement/client/init.lua` (ground ray, :167): `{ exclude_rigid_body = e:id(), flags = "EXCLUDE_SENSORS" }`.
- [x] 1.3 `Hello-Library/assets/modules/placement/client/init.lua` (collider ray, :145): `{ predicate = passes, flags = "EXCLUDE_SENSORS" }`.
- [x] 1.4 `Hello-Library/assets/modules/ai/nav/volumes/server/init.lua` (:85, :158-159, :175): `{ flags = "ONLY_FIXED | EXCLUDE_SENSORS" }`.
- [x] 1.5 Manifests of the four mods: their queries exclude sensors, and why.

## 2. Suites

- [x] 2.1 `ai/perception/tests/test_perception.lua`: a target inside a fixed sensor box filling the room is seen; a fixed non-sensor wall between still hides it.
- [x] 2.2 `movement/tests/test_movement_ground.lua`, new, headless: a walker held in the air inside a fixed sensor ball is not grounded; on the floor it is.
- [x] 2.3 `placement/tests/test_placement_rays.lua`: aimed at the floor through a fixed sensor, the placed entity lands on the floor.
- [x] 2.4 `ai/nav/volumes/tests/test_volumes.lua`: a room baked with a fixed sensor box filling it has the same floors and no more blocked cells than without it.

## 3. The standard

- [x] 3.1 `agent-docs/mod-standard.md`, Queries and writes, after the collider bullet: the rule, worded in the design.
- [x] 3.2 `agent-docs/mod-standard.md`, Design review checklist: item 38.
- [x] 3.3 `agent-docs/mod-audit.md`, step 2: the matching line.

Acceptance: the new cases pass, each failing with its flag taken out; every existing suite of the four mods still passes; every Rapier scene query in `Hello-Library/assets/modules` that stands for sight, ground, solidity or where something lands passes `EXCLUDE_SENSORS`.
Validate: from `Hello-Library/`, `hello --script modules/ai/perception/tests/test_perception.lua --host --headless`, `hello --script modules/movement/tests/test_movement_ground.lua --host --headless`, `hello --script modules/placement/tests/test_placement_rays.lua --host --headless`, `hello --script modules/ai/nav/volumes/tests/test_volumes.lua --host --headless`; then the mods' other suites (`movement/tests/test_movement.lua` windowed, without `--headless`).
