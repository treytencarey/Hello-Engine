## Decisions

- Each query passes Rapier's own `EXCLUDE_SENSORS` flag, through the filter table the binding already carries (`ai/nav/volumes` passes `ONLY_FIXED` through it today). No new abstraction.
- The binding's default stays Rapier's: a query that should see a sensor (a pick that selects a trigger) still can. Changing the default would make `cast_ray` differ from Rapier's documented one for every game.
- `scope/portal` and `collision_trigger` are unchanged: a sensor is correct as a sensor. `scope/portal`'s `intersect_shape` already passes `EXCLUDE_FIXED`, so a fixed sensor never enters a portal's starting `inside`. `pointer`, `vr/grabbable` and `placement`'s mesh ray are `MeshRayCast` and see no colliders.
- `movement`'s ground case gets a headless suite of its own, as `test_movement.lua` is windowed.
- The rule goes in the standard, where queries are taught (Queries and writes, after the collider bullet), as the four bugs came from one habit. Wording:
  > A Rapier scene query (`rapier:cast_ray`, `intersect_point`, `intersect_shape`, `cast_shape`) sees sensors unless its filter says otherwise, and a ray from inside a sensor stops at 0. A query that stands for sight, ground, solidity or where something lands passes `flags = "EXCLUDE_SENSORS"`, combined with any other flag (`"ONLY_FIXED | EXCLUDE_SENSORS"`). Only a query meant to find triggers leaves sensors in.

  The Design review checklist gains item 38, "Every Rapier scene query that stands for sight, ground, solidity or placement excludes sensors"; `mod-audit.md` step 2 gains the same line. `scope/portal`'s `intersect_shape` finds the bodies standing in a portal, which the rule does not cover.

The rest is in the master's design (`hello-plans:queries-exclude-sensors`, Context and Risks).
