## Decisions

- The base owns a carrier's view and its children mark the cameras they spawn (`camera/lens`), as they already mark them with their own sub-components. The base never names a child; a game's camera mod opts in with the same marker.
- The world look is a component, so it can be authored on a Blender scene and go with it.
- The world look is its own mod, `camera/look`, not a sub-component of `camera`. Its carrier is the map's scene root, not a camera's carrier. As a part of `camera` it would be swept off the map whenever `camera`'s last carrier left a side (a client's player despawning to respawn), and the map never puts it back. A mod of its own is loaded by its own component and is no part of `camera`. It stays under `camera/` because it serves only cameras: a child may read its parent's marker (`camera/lens`), which a mod outside `camera/` could not filter on.
- A carrier's view is keyed request entries, each written and removed by its asker.
- `camera/lens` is a declared relationship (`{ entity = <carrier> }`, target `camera/lenses`), not a plain `carrier` field. A view changes on one carrier and must reach that carrier's lenses: the target list is that reverse side, where a field would mean rewriting every lens to find them (the standard's "linking by a field you scan for"). The base and each camera mod that marks cameras declare the pair, as either may load first.
- The look is the same on every lens, so `camera/look` rewrites all of them, under a run condition on a look's edge or a newly marked lens, rather than gating inside the system.
- A lens is graded (neutral when its carrier asks nothing) from the frame it is marked, so a lens moved to another carrier is graded afresh. Neutral is Bevy's default grading, so a world without a view looks the same.
- Components the look adds (`AmbientLight`, `Bloom`, `Smaa`) are removed when nothing asks for them; required ones (`Tonemapping`, `Exposure`) return to Bevy's defaults (TonyMcMapface, ev100 9.7). `ColorGrading` returns to neutral (saturation 1, exposure 0), written explicitly: an empty insert leaves it as it was.
- `camera/look` loads only with a look, so a world without one has nothing written by it.
- Bevy 0.17 has no vignette; `camera/view` starts with colour grading.
- The headset's eyes belong to the engine and carry no marker, so in VR only the window's camera takes the look and the view.
