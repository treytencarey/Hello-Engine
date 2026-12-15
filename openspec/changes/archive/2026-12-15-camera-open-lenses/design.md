## Decisions

- **A contract, not a mechanism.** The ownership rule is met by declaration: the base's manifest says a lens accepts components from other mods, and lists the ones the library writes. A new effect is then the game's own component, named as a literal in its own code, added and removed by it. Taking effects as data in `camera/look` (`components = { <Name> = value }`) was turned down: it applies component names from data, which the standard forbids.
- **Writers react to lenses.** A writer adds on `camera/lens` added and on its own trigger, and removes its own when its trigger goes. The library never touches what it did not write.
- **Eyes by reflection.** `camera/vr` queries `with = { "VmXrEyeCamera" }, without = { "camera/lens" }` and marks each eye with this client's player. The eyes are roots, not the player's children, so they are marked again when respawned and when a carrier gains `camera`, as the manifest requires of any lens outside its carrier. They are unmarked when `camera/vr` goes.
- **Risk:** an effect that does not suit the eyes' custom projection or per-eye targets is checked in a headset before a game relies on it.
