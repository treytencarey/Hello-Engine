---
depends_on: []
conflicts_with: []
exposes: [cooldown, cooldown/left]
keywords: [timer, delay, countdown, every n seconds]
---

# cooldown

Named timers on an entity. While a timer runs, the entity carries the component the timer is named after; when it ends or is cancelled, both are removed. Runs on both sides and declares no sync: each side runs the timers started on it. A spawn may sync `cooldown` from the server to the entity's owner (`{ authority = "server", target = "owner" }`), as `player/spawner` does for a player handed in from another world: the owner then starts the same timers from the entries it receives, and an entry the server ends goes from the owner with the next update. The cost: every server timer on that entity syncs too, and each update replaces the owner's whole `cooldown`, so a timer the owner started for itself is wiped by the next update that lacks it. A timer a client needs (to show time left, to predict) is started on both sides from synced data, by the using mod's `shared/` half (`projectile`); the server's side decides what the end does.

## Components

- `cooldown = { <component> = { remaining = <seconds> } }`: one entry per timer, written by the mod that wants the timer. `cooldown` removes an entry when its timer ends.
- `cooldown/left = { <component> = <seconds still to run> }`: the time left on each running timer. Added and removed by `cooldown`.
- `<component>`: the component a timer is named after, present while that timer runs. Added and removed by `cooldown`.

## Systems

| Schedule | Set | Purpose |
|----------|-------|---------|
| First, after `core/net/peer/server_inbound` and `core/net/peer/client_inbound` | `cooldown/start` | On a changed `cooldown`, start each new timer and add its component. A timer already running is not restarted, so writing its entry again while it runs does nothing. A timer handed in with an entity (core sets what was handed in its peer inbound) has its component in that frame's `Update`: a portal would otherwise hand a player standing in the door it came back by straight back |
| First | `cooldown/tick` | Count running timers down; at zero, remove the timer's component and entry. A cancelled timer's component is removed |

## Use

```lua
-- start a 3 s timer that keeps `abilities/dash/cooling` on the player while it runs
commands:entity(player):patch({ cooldown = { ["abilities/dash/cooling"] = { remaining = 3 } } })

-- react to it ending: a declared query parameter
Query[{ removed = { "abilities/dash/cooling" } }]

-- cancel it
commands:entity(player):patch({ cooldown = { ["abilities/dash/cooling"] = null } })
```

## Notes

- Two mods that name the same component share one timer. Name timers after a component your mod owns.
- Timed work polls: `cooldown/tick` runs every frame, but only over entities with a running timer.
- No timer runs on a peer's mirror (`core/net/peer/mirror`): it carries its source's `cooldown` as sent. A copy run here would still be running when the entity comes back with a fresh timer of that name, which `cooldown/start` would not start, and would end it with the copy (a player handed home would lose its crossing timer and walk straight back out through the door it came in by).
