## Design

Self-contained, as this repository is public.

- **The fault.** Bevy 0.17.3 renumbers its table of visibility ranges whenever any range is added, changed or removed. It gives a mesh its new number only when the mesh itself changes, so a still mesh can be drawn by another's range, or culled.
- **The engine's fix.** The engine marks every ranged mesh's `ViewVisibility` changed in such a frame, which is what `lod/auto/fresh_slots` does today. Once the engine does it in every VM, the mod's copy is redundant. W7 then proves the engine's fix: a level stays drawn after ranges are added elsewhere, and a quiet second marks nothing.
- **Defaults.** The engine puts both mods on every windowed client world's entity. Each mod already does its work once per world, whatever the number of carriers, so a game's own carrier stays harmless. A world opts out by removing the component in its `world/boot` at boot. For `texture/mipmaps` it must be at boot, as levels already written stay.
