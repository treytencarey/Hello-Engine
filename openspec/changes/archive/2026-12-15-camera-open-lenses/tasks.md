## 1. The contract

- [x] 1.1 `Hello-Library/assets/modules/camera/agent-docs/manifest.md`: a lens takes effect components from other mods; what the library writes; each writer adds to new lenses and removes its own; the VR note ("only the window's camera is marked") replaced.
- [x] 1.2 `camera/look/agent-docs/manifest.md`: the components it writes, listed.

## 2. The headset's eyes

- [x] 2.1 `camera/vr/client/init.lua`: mark each `VmXrEyeCamera` without `camera/lens` as `camera/lens = { entity = <this client's player> }` while that player has `camera/vr`; again when a carrier gains `camera`; take it off every eye when `camera/vr` goes.
- [x] 2.2 `camera/vr/agent-docs/manifest.md`: the eyes as lenses; the system row.

## 3. Suites

- [x] 3.1 `camera/tests/test_camera_view.lua`: a foreign component (`DistanceFog`) on a lens survives a view and a look change.
- [x] 3.2 `camera/vr/tests/test_camera_vr.lua`: two cameras spawned with `VmXrEyeCamera` are marked with the player and listed in `camera/lenses`; despawned and spawned again, marked again; `camera/vr` removed, unmarked. (Needs an engine that reflects `VmXrEyeCamera`; the suite says so in its header.)

Acceptance: the hello-plans:camera-open-lenses scenarios pass, and every `camera/**/tests` suite passes. Validate from `Hello-Library/`: `hello --script modules/camera/vr/tests/test_camera_vr.lua --host --headless`, `hello --script modules/camera/tests/test_camera_view.lua --host --headless`, then each suite under `modules/camera/`. Green is `ALL TESTS PASSED` and no Lua errors in `logs/`.
