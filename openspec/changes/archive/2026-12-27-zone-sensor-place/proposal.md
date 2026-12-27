Implements hello-plans:zone-sensor-place

## Why

A sensor zone on a node spawned under a placed parent can stand in the wrong place for good: `zone/shape` inserts `RigidBody3d = "Fixed"` and the collider in `First`, Rapier builds the body before the node's `GlobalTransform` is propagated (taking its local offset as a world place) and writes a `Transform` back from that pose. Measured in Backrooms' `maps/level0` (light fixtures' zone children), 10 runs in 12. The measurement and the options are in the master.

## What Changes

- `zone/shape`: the sensor built so the zone stands where its node stands and its `Transform` is never written (proposed: a collider with no body; fallback: the body inserted once the place is propagated), after a probe in the suite.

## Capabilities

Specs stay in the store: hello-plans:zone-sensor-place (`zone`).

## Impact

`Hello-Library/assets/modules/zone/server/init.lua`, `zone/agent-docs/manifest.md`, `zone/tests/test_zone.lua`. Kinds (`zone/key`, `zone/pass_through`) unchanged. Backrooms reruns its suites after.
