Implements hello-plans:queries-exclude-sensors

## Why

Rapier's scene queries hit sensor colliders unless told not to: a ray cast from inside a fixed sensor with no flags hits it at 0, `flags = "EXCLUDE_SENSORS"` makes it go on to what lies beyond, and `"ONLY_FIXED | EXCLUDE_SENSORS"` combines (measured with the installed `hello`, 0.8.0-dev). A sensor never blocks sight, holds a body up or fills a cell, yet the library makes them (every `collision_trigger`, each placed portal's ball) and games add their own, such as a safe area that fills a room. Four queries read them as solid:

- `ai/perception` (server): an AI cannot see a target across a portal's ball or inside a sensor.
- `movement` (client): a walker in the air inside a portal's ball reads as grounded.
- `placement` (client): a placed entity lands on a portal's invisible ball.
- `ai/nav/volumes` (server): a fixed sensor reads as floor, wall or solid in the nav grid.

## What Changes

- `ai/perception`'s line-of-sight ray, `movement`'s ground ray and `placement`'s collider ray pass `flags = "EXCLUDE_SENSORS"` beside what they already pass.
- `ai/nav/volumes`' three queries pass `flags = "ONLY_FIXED | EXCLUDE_SENSORS"`.
- Each mod's manifest says its queries exclude sensors; each suite gains a case with a sensor in the way.
- `agent-docs/mod-standard.md`, Queries and writes: a Rapier scene query sees sensors unless its filter says otherwise, and one standing for sight, ground, solidity or where something lands passes `EXCLUDE_SENSORS`; only a query meant to find triggers leaves them in. The Design review checklist and `agent-docs/mod-audit.md` check it.

## Capabilities

### Modified Capabilities
- `mod-standard`: the standard tells a scene query what a sensor is.

## Impact

`ai/perception`, `movement`, `placement`, `ai/nav/volumes`: one filter each, manifests and suites. `agent-docs/mod-standard.md` and `agent-docs/mod-audit.md` (free tier). No component, system or schedule changes. A world whose sensors were never meant to block these queries sees only the fix; one that relied on a sensor as a sight blocker or a nav wall loses that, and should use a collider.
