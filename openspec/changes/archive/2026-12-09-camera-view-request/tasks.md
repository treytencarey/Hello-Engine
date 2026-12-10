## 1. Camera mods

- [x] 1.1 `Hello-Library/assets/modules/camera/client/init.lua`: `camera/view`, `camera/lens`; apply a carrier's view to its own lenses on any change to a view or a lens; put back on removal.
- [x] 1.2 `Hello-Library/assets/modules/camera/look/client/init.lua`, a new mod: `camera/look` with declared defaults; apply to every lens on any change to a look, and to a lens marked later; put back on removal.
- [x] 1.3 `camera/3d/client/init.lua` (its eye) and `camera/vr/client/init.lua` (its window camera): `camera/lens = { entity = <carrier> }`, declaring the relationship pair.
- [x] 1.4 Manifests: `camera`, `camera/look` (new), `camera/3d`, `camera/vr`.

## 2. Suites

- [x] 2.1 `camera/look/tests/test_camera_look.lua`, headless: the look reaches a real `camera/3d` eye and a camera marked later; with two looks the first is applied, and removing it applies the other; it is put back when the last is removed; an unmarked camera is never written; a hot reload of the mod keeps the look applied and still reacts.
- [x] 2.2 `camera/tests/test_camera_view.lua`, headless: a carrier's view reaches only its own cameras; two askers combine and one removed leaves the other; the last removed puts back neutral; an unmarked camera is never written.
- [x] 2.3 `camera/vr/tests/test_camera_vr.lua`: the window camera carries `camera/lens` naming its player.

Acceptance: the new suites and the existing camera suites pass.
Validate: from `Hello-Library/`, `hello --script modules/camera/look/tests/test_camera_look.lua --host --headless` and `hello --script modules/camera/tests/test_camera_view.lua --host --headless`, then each existing `camera/**/tests` suite.
