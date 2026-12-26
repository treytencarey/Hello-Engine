---
depends_on: [facing, camera]
conflicts_with: [facing/velocity, facing/camera]
exposes: [facing/look]
keywords: [turn in place, body follows look, strafe, look direction]
---

# facing/look

A variant of `facing` (`base = "facing"`). Moving, the body faces where its camera looks, strafing, as `facing/camera` does. Standing, it holds still until the look is more than `threshold` from where it faces, then turns to face the look. `facing/camera` never turns a standing body, so a player who turned the camera round would look through its own chest. Within the threshold the head turns instead (`avatar/look`), as `vr/avatar` turns the head on the neck and drags the body round only past `neck_yaw`. It reads only `camera.yaw`, so it works the same in first and third person, on any skeleton.

## Components

- `facing/look = { threshold, turn_rate, standing_turn_rate }`: on a character, added on the server and synced from it; its value crosses whole, and the defaults are declared on both sides (`shared/`). A game gives it in place of `facing/velocity`.

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `threshold` | radians the look may be from the body before a standing body turns | 55° (`avatar/look`'s `yaw_limit`) |
  | `turn_rate` | radians a second a moving body turns | 10 (the base's) |
  | `standing_turn_rate` | radians a second a standing body turns, slow enough for the feet to step round | 4 |

- It writes `facing.target` and `facing.turn_rate`, the base's request fields.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| Update (client), after `movement/walk`, before `facing` | `facing/look` | Polls this client's own characters: moving, the target is `camera.yaw` turned half, at `turn_rate`; standing, the same once the look is past `threshold` from the body's facing, at `standing_turn_rate`; otherwise the target is left, so a turn under way finishes |

## Use

```lua
-- on the server: the body turns when the look goes past the head's reach
commands:entity(player):remove("facing/velocity")
commands:entity(player):insert({ ["facing/look"] = {}, ["avatar/look"] = {} })
```

## Notes

- A standing turn lasts about a quarter of a second (55° at 4 radians a second).
- Keep `threshold` and `avatar/look`'s `yaw_limit` equal, so the head reaches its limit as the body starts to turn.

## Tests

`tests/test_facing_look.lua` (client, headless), with its defaults: L1 standing, a look 30° off leaves the body still · L2 standing, 90° off turns it to face the look, at the standing rate · L3 moving, it faces the look though only 20° off, at the moving rate · L4 another client's character is not turned · L5 a hot reload of the client half while it stands: still within the threshold after it, at the standing rate, and turned past it. `tests/test_facing_look_server.lua` (server, headless): synced from the server, and the defaults.
