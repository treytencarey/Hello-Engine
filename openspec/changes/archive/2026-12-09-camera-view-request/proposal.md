Implements hello-plans:camera-view-request

## Why

How a world is seen lives in components on each camera (tonemapping, exposure, a per-view ambient, bloom, SMAA, colour grading), and the camera mods spawn those cameras without declaring any of it. A game that wants a world-wide look, or an effect on one player's view, has to write onto cameras it does not own, which the mod standard forbids.

## What Changes

The camera mods take the view as data:

- `camera/look = { tonemapping, exposure_ev100, ambient_color, ambient_brightness, bloom, smaa }` on any entity (authored on a Blender scene, it arrives through `gltf/mod_registry`): the world's look, applied to every marked camera. One per world; the first is applied. It is a mod of its own, `camera/look`, not a part of `camera`: it sits on the map, not on a camera's carrier.
- `camera/view = { [<asker>] = { saturation, exposure_offset } }` on a carrier: keyed standing requests, combined (saturation multiplies, offsets add) and applied by the `camera` base to that carrier's own cameras over the look.
- `camera/lens = { entity = <carrier> }`: the `camera` base's marker on every camera a camera mod spawns, saying it takes the look and the view. A declared relationship: the engine keeps `camera/lenses` on the carrier, so a carrier's view reaches its own lenses. `camera/3d`'s eye and `camera/vr`'s window camera carry it; a game's camera mod puts it on its own cameras to take part.

When the look or an entry goes, what it changed is put back.

## Impact

`camera` (client half), the new `camera/look`, `camera/3d`, `camera/vr`, their manifests and suites. Additive: a world that writes neither component sees no change.
