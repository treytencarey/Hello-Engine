---
depends_on: []
conflicts_with: []
exposes: [stats, stats/rates, stats/change, stats/now, stats/predicted, stats/base]
keywords: [health, stamina, player stats, hit points, oxygen, hunger, prediction, hud]
---

# stats

A player's stats, generically. The server holds them; the owner's client predicts its own. Each stat is a sub-mod (`stats/health`, `stats/stamina`, or a game's own: oxygen, hunger) that registers its entry here and removes it when it goes; `stats` knows no stat by name, and a game adds a stat without changing it. Sub-mods are not children of `stats` (no `base`): a base has one child per entity, and a player has several stats. This is the library's `abilities` pattern.

A stat moves two ways, both data:

- **Rates** over time: each sub-mod's shared half writes its rates into `stats/rates` on both sides, from what that side knows (the owner's gait, the air it stands in). `stats` integrates them.
- **Changes** at once: anything writes an entry into `stats/change` on the server (a medkit heals, a respawn refills); `stats` applies them all in one pass. Two changes in one frame both land.

The entries are written again (re-based) only when something changed them, a rate was replaced, or `rebase` seconds passed, so they cross to the owner rarely. Between writes, each side works out the current values (`stats/now`) from the entries and the rates in force since. A replaced rate counts only from its write.

## Components

- `stats = { rebase, snap, ease, of }`, on the player, synced to its owner (`server/`); the defaults are declared on both sides (`shared/`):

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `rebase` | seconds between re-bases while nothing else writes | 1 |
  | `snap` | past this difference the owner's prediction snaps to new entries, else eases | 2 |
  | `ease` | seconds an eased difference takes to go | 0.2 |
  | `of` | `{ [<name>] = { value, min, max, initial_max } }`, one entry per stat sub-mod | `{}` |

- `stats/rates = { [<name>] = { value = { [<source>] = <per second> }, max = { ... } } }`: each side's own, never synced. A sub-mod writes and clears only its own name.
- `stats/change = { [<key>] = { stat, delta?, max_delta?, value_set?, max_set? } }`: on the server. A writer adds an entry under a key of its own through `entry(...):or_default():and_modify(...)`. Applied max first (`max_set`, then `max_delta`, clamped between `min` and `initial_max`), then the value (`value_set`, then `delta`, clamped between `min` and the max). A change naming no entry is dropped. Emptied when applied.
- `stats/now = { [<name>] = { value, max } }`: each side's current values, never synced, worked out every frame and written with `set_if_neq`, so it changes only when a value in it does: a UI that runs on its `changed` edge runs only then, and a still stat costs it nothing. The server's is the authority; the owner's client's is its prediction. Thresholds and the HUD read it.
- `stats/base = { at, rates }`: on the server, the time of the entries and the rates in force since.
- `stats/predicted = { at, base, rates, offset, entries }`: on the owner's client, its own base, the rates in force since, what is still easing away, and the server's entries it last took: entries arriving are new only when they differ from those, as a reload of the client half sees every `stats` as changed.

A stat's max moves between its `min` and `initial_max`; its value between `min` and the max.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First (server) | `stats/init` | On `stats` added, where there is no `stats/base` yet: `stats/base` at the server's time (a reload of this half sees every carrier as added, and its base carries on; the base goes with `stats`) |
| Update (server) | `stats/now` | `stats/now` worked out every frame from the entries and the rates in force, written when it differs; a re-base when another mod wrote `stats` or `stats/rates`, a change waits, or `rebase` passed: the elapsed time under the old rates, then the changes, written into the entries when they differ, and `stats/change` emptied |
| Update (client) | `stats/now` | The owner's prediction: on new entries, a new base, keeping a difference under `snap` to ease; on its own rates replaced, a new base on what it shows; `stats/now` worked out every frame, written when it differs |

The server and client sets share the name `stats/now`: each side's readers order `:after("stats/now")`.

## Use

```lua
-- a stat sub-mod registers its entry
commands:entity(player):entry("stats"):and_modify(function(s)
    s.of = s.of or {}
    if s.of.health == nil then s.of.health = { value = 100, min = 0, max = 100, initial_max = 100 } end
end)
-- its rate, on both sides
commands:entity(player):entry("stats/rates"):or_default():and_modify(function(r)
    r.stamina = { value = { sprint = -10 } }
end)
-- a change, on the server
commands:entity(player):entry("stats/change"):or_default():and_modify(function(c)
    c["medkit"] = { stat = "health", delta = 50 }
end)
```

## Notes

- A change names its stat as data (`stat = "health"`): renaming a stat breaks its writers without an error. Each writer's suite checks the stat it names is registered.
- **A game's own stat** is a mod in the shape of `stats/health` or `stats/stamina`: its server half registers `stats.of.<name>` on `stats` added and takes it out when it goes, and a shared half writes `stats/rates.<name>` on both sides if it moves over time. `tests/fixtures/zz_oxygen` is one.
- The client re-bases on new entries at its own time of arrival, so the prediction trails the server by the one-way latency; the next re-base corrects it.
- `shared/integrate.lua` is the mod's own stateless function file, used by both halves; a stat sub-mod may require it too.

## Tests

Run from `Hello-Library`:

- `hello --script modules/stats/tests/test_stats.lua --host --headless` (server): S1 current values from the entries · S2 a value rate moves the value, clamped at min; a max rate moves the max and the value follows · S3 two changes in one frame both land · S4 a change naming no entry dropped, `stats/change` emptied · S5 no change and no rate: no write to the owner, not even by a re-base every 0.25 s, and `stats/now` unchanged · S6 a replaced rate re-bases at once, the time before under the old rate · S7 `value_set` and `max_set`, clamped · S9 synced to the owner alone; re-based every `rebase` seconds while a rate runs · S8 a reload of the server half (edited, then put back): the values carry on under the rate in force.
- `hello --script modules/stats/tests/test_stats_predict.lua --headless` (client): P1 the server's entries, `stats/now` unchanged while still · P2 this client's rate moves the value at once; a game's own stat predicted from its own rate · P3 near entries ease: still near the prediction right after, the entries' value after `ease` · P4 far entries snap · P5 a replaced rate counts from its write · P6 a reload of the client half (edited, then put back) with the prediction past `snap` from the entries: it carries on, not back to them.
- `hello --script modules/stats/tests/test_stats_submods.lua --host --headless` (server): `stats/health`, `stats/stamina` and a game's own stat (`tests/fixtures/zz_oxygen`) on one player (their manifests list the cases).
