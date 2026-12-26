---
depends_on: [stats]
conflicts_with: []
exposes: [stats/health, stats/health/empty]
keywords: [health, hit points, damage, heal]
---

# stats/health

Health, a stat sub-mod of `stats`. It registers its entry and marks the player while health is at its floor. It has no rates: health moves only by changes others write into `stats/change` (a medkit heals, a respawn refills). Server only: nothing about health needs predicting.

## Components

- `stats/health = { base, min, max }`, on the player, server only:

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `base` | starting value | 100 |
  | `min` | floor | 0 |
  | `max` | max, and initial max | 100 |

- `stats/health/empty = {}`: on the player while health is at `min`. Added and removed here; a game's death or knock-down reads it.
- Its entry: `stats.of.health`.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First (server) | `stats/health/init` | On `stats/health` or `stats` added, with both: register the entry if missing |
| First (server) | `stats/health/removed` | Taken off a player that stays: the entry goes |
| Update (server), after `stats/now` | `stats/health/empty` | On `stats/now` changed: `empty` at `min`, off above it |

## Tests

In `stats/tests/test_stats_submods.lua` (`--host --headless`): M1 registers 100, 0..100, and declares no sync · M7 empty at the floor, not once healed · M8 another sub-mod taken off leaves health · M10 a reload of its server half: the entry carries on.
