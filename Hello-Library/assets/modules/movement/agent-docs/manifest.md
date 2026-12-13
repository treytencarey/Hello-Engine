---
depends_on: [input, camera]
conflicts_with: []
exposes: [movement, movement/grounded]
keywords: [character controller, walk, run, jump, wasd]
---

# movement

Walking and jumping. The owning client moves its own player from input, relative to where its camera looks; every other client eases its copy toward the synced Transform. The owner drives the Transform, as there is no client prediction yet, so the server runs no movement.

## Components

- `movement = { speed, run, jump, ground, smoothing }`, added by `player` on the server and synced from it. Missing fields get defaults when it is added:

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `speed` | metres per second | 6 |
  | `run` | metres per second while run (Shift) is held | none: Shift changes nothing |
  | `jump` | metres per second upward | 5 |
  | `ground` | metres from its origin to just below its feet (a capsule with half height 0.5 and radius 0.4 stands 0.9 above them) | 1 |
  | `smoothing` | how fast another client's copy follows its synced Transform, per second | 10 |

- `movement/grounded`: on the owner's client while it stands on something.
- `Velocity3d`: added with `movement` when the entity has none (the server does not send one), and left in place when `movement` goes.
- On the owner's client it binds `input/game.movement` (`forward` W, `backward` S, `left` A, `right` D, `jump` Space, `run` ShiftLeft) and writes `Velocity3d`. Which way the body faces is `facing`'s: `facing/velocity` reads the direction the walk writes. On other clients it seeds the `core/net/sync/Transform` shadow incoming Transforms land in. If `movement` is removed from an entity that stays, the keys are unbound and `movement/grounded` removed.

## Systems

| Schedule | Set | Purpose |
|----------|-------|---------|
| First (both) | `movement/init` | On an added `movement` with no `Velocity3d`, add one |
| First (client) | `movement/bind` | When the player is this client's (in one of its own nets' `core/net/owns`, on the owner's `added` or `changed` edge, which can come after the player), bind its keys; again when `input` is added back |
| First (client) | `movement/copy` | A copy that isn't this client's own is kinematic, as it only follows the server; a player's arrives so and is left alone, and a body dynamic on the server turns kinematic here. This client's own body is never changed: the player mod turns it dynamic, so a game's player can wait for its map's colliders |
| First (client) | `movement/shadow` | For another client's player, seed the shadow its Transform arrives in |
| Update (client) | `movement/walk` | While a key is held (`any_of`), it polls: horizontal velocity from the held keys, turned by `camera.yaw`, at `speed`, or at `run` while run is held and `run` is set (a half-pushed stick moves at half of either). Letting go of a key (its `removed` edge) stands it still, and keys still held walk on. Vertical velocity is left to gravity and jumps |
| Update (client) | `movement/ground` | Polls: a ray down from the origin, skipping the player's own body and sensors, adds or removes `movement/grounded` |
| Update (client) | `movement/jump` | On a jump press while grounded, straight up at `jump` |
| Update (client) | `movement/follow` | Polls: another client's player eases toward its synced Transform |
| First (client) | `movement/removed` | When `movement` is removed from an entity that stays, unbind; `movement/grounded` goes by `mod_registry` |

## Use

```lua
-- on the server, on the player: walk faster and jump higher than the defaults
commands:entity(player):insert({ movement = { speed = 8, jump = 7 } })

-- and faster while Shift is held
commands:entity(player):insert({ movement = { run = 12 } })
```

## Notes

- It does not turn the body. `facing/velocity` faces where the keys point, not where a push moves it, and opposite keys held together stand it still without turning.
- One press is one jump: the jump reacts to the action's `added` edge, so a jump needs no cooldown.
- The ground ray passes `{ exclude_rigid_body = <the player>, flags = "EXCLUDE_SENSORS" }`: it starts inside the player's own capsule and would always find it, and a sensor (a portal's ball, a trigger) holds nothing up, so a walker in the air inside one is not grounded.
- `movement/ground` casts its ray through Rapier's `ReadRapierContext`, declared as a system parameter.
- Not done yet: server-side movement for client prediction, which also needs the input actions synced.
- `movement/tests/test_movement.lua` runs windowed: keys reach `input` through a window. `movement/tests/test_movement_ground.lua`, headless, checks the ground ray against sensors.
