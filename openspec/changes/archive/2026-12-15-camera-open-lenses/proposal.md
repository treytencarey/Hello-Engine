Implements hello-plans:camera-open-lenses

## Why

A game cannot put a camera effect (volumetric fog, distance fog) on the player's cameras without a library change: the camera mods spawn them, and a mod must not write onto entities that never declared they accept it. The headset shows none of it either: `camera/vr` marks only the window's camera, because the engine's eye cameras could not be found from Lua.

## What Changes

- **Open lenses:** the `camera` manifest declares that a lens takes effect components from other mods. The library writes only `ColorGrading` (`camera`) and `Tonemapping`, `Exposure`, `AmbientLight`, `Bloom`, `Smaa` (`camera/look`), and never removes another mod's component. A writer puts its component on every lens it wants, new ones included (on `camera/lens` added), and removes its own.
- **The headset's eyes are lenses:** with an engine that reflects `VmXrEyeCamera`, `camera/vr` marks each eye camera in its world `camera/lens = { entity = <this client's player> }` while the player has `camera/vr`. It marks eyes spawned anew, and unmarks them when `camera/vr` goes. The headset then takes the look, the view and any open-lens effect. With an older engine no eye is found, and nothing changes.

## Capabilities

### New Capabilities

None here: the contract (`camera-open-lenses`) is specified in hello-plans:camera-open-lenses.

### Modified Capabilities

None.

## Impact

- `Hello-Library/assets/modules/camera/agent-docs/manifest.md`, `camera/look/agent-docs/manifest.md`, `camera/vr/client/init.lua` and its manifest, `camera/tests/test_camera_view.lua`, `camera/vr/tests/test_camera_vr.lua`.
- Games: additive. A headset now shows the world's `camera/look` and the player's `camera/view`, as the window does.
