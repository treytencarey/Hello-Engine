## 1. zone

- [x] 1.1 Probe in `zone/tests/test_zone.lua`: a box zone child spawned in one frame under a turned, placed parent; its `GlobalTransform` and `Transform` after the first `PostUpdate` and 60 frames on. Red with the current build (reproduces), then green with the chosen one; also a body-less sensor reporting a kinematic player in and out (decides build (a))
- [x] 1.2 `zone/server/init.lua` `zone/shape`: the chosen build; taken off or turned polled, its parts go; `zone/agent-docs/manifest.md` Systems and Notes
- [x] 1.3 Cases: a zone child under a turned parent counts a player at its place; a scene node's zone the same; its `Transform` never rewritten; a reload; every existing case green (`zone`, `zone/key` in `key/tests/test_key.lua`, `zone/pass_through`); each new case mutation-checked

Test command, from `Hello-Library/assets`: `hello --script modules/zone/tests/test_zone.lua --host --headless` (or `E:/Hello-Rust2/core-v3/scripts/run-lua-module-tests.ps1 -Filter zone`).

Acceptance: the hello-plans:zone-sensor-place `zone` scenarios pass headless, with no Lua error in the log.
