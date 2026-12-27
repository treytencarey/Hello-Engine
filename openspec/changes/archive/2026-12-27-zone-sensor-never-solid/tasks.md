## 1. zone

- [x] 1.1 Probe in `zone/tests/test_zone.lua`: a box zone spawned around a dynamic body at rest in a frame where `collision_trigger/init` does not run. To get that frame, disable its set for a frame, or take the trigger's `Sensor3d` off before the shape lands. Check the body's place after 30 steps, and in every frame that no zone holds `Collider3d` without `Sensor3d`. Red with the current build (it reproduces), then green with the chosen build.
- [x] 1.2 `zone/server/init.lua` `zone/shape`: the chosen build. Update its comment at lines 89-91. When the zone is taken off or made polled, its parts go. Update `zone/agent-docs/manifest.md` Systems and Notes, and `collision_trigger/agent-docs/manifest.md` if build (b) is chosen.
- [x] 1.3 Cases:
  - a zone built around a body moves it by nothing;
  - a player arriving after the zone is built is counted;
  - a reload;
  - every existing case green: `zone` Z1-Z19 (a frame more where build (a) needs one), `zone/key` in `key/tests/test_key.lua`, `zone/pass_through`;
  - each new case red under a mutation.

Test command, from `Hello-Library/assets`: `hello --script modules/zone/tests/test_zone.lua --host --headless` (or `E:/Hello-Rust2/core-v3/scripts/run-lua-module-tests.ps1 -Filter zone`).

Acceptance: the hello-plans:zone-sensor-never-solid `zone` scenarios pass headless, with no Lua error in the log.
