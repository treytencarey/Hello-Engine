---
depends_on: [stats]
conflicts_with: []
exposes: [stats/stamina, stats/stamina/winded]
keywords: [stamina, sprint, exhaustion, winded]
---

# stats/stamina

Stamina, a stat sub-mod of `stats`. The server registers its entry. Its rates and its winded mark are worked out on both sides, the server for the authority and the owner's client for its prediction, each from its own copy of the player's gait (`gait/active`, which a game's gait mod writes on the owner and syncs; the library has none, and with none stamina regenerates). Sprinting drains it; crouched, it regenerates at `crouch_factor` of the rate; otherwise, standing or walking, at the full rate. With no gait it regenerates.

## Components

- `stats/stamina = { base, min, max, drain, regen, crouch_factor, recover }`, on the player, synced to its owner:

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `base` | starting value | 100 |
  | `min` | floor | 1 |
  | `max` | max, and initial max | 100 |
  | `drain` | per second while sprinting | 10 |
  | `regen` | per second otherwise | 0.5 (1 every 2 s) |
  | `crouch_factor` | share of `regen` while crouched | 0.5 |
  | `recover` | how far above `min` it must come back before the player is no longer winded | 10 |

- `stats/stamina/winded = {}`: on the player from `min` until `min + recover`, on each side, from that side's `stats/now`. A game's sprint reads it.
- Its entry `stats.of.stamina`; its rates `stats/rates.stamina.value` (`sprint` or `rest`).
- It reads `gait/active = { name, moving }` (`name` one of `"sprint"`, `"crouch"`, or any other for walking or standing), written by a game's gait mod.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First (server) | `stats/stamina/init` | On `stats/stamina` or `stats` added, with both: register the entry if missing |
| First (server, both) | `stats/stamina/removed` | Taken off a player that stays: the entry goes (server), its rates go (both) |
| Update (both) | `stats/stamina/rates` | On `stats/stamina` added or changed, or `gait/active` changed or removed: its rate |
| Update (both), after `stats/now` | `stats/stamina/winded` | On `stats/now` changed: winded at `min`, not from `min + recover` |

## Tests

In `stats/tests/test_stats_submods.lua` (`--host --headless`): M1 registers 100, 1..100, synced to the owner · M3 sprint drains 10/s, the gait taken off or walking regenerates 0.5/s, crouched 0.25/s · M4 winded at the floor, still below `min + recover`, not past it · M8 taken off: its entry and rates go · M10 a reload of its halves: the entry carries on.
