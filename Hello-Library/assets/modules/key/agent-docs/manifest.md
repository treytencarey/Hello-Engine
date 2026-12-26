---
depends_on: []
conflicts_with: []
exposes: [key]
keywords: [key, keycard, role, pressure plate, lever, unlock, holder, door key]
---

# key

Keys as names on any holder: a player (a role it plays), an item it carries (a keycard), a source in the world (a plate held down, a lever pulled). A key opens nothing itself and points at nothing: locks (`key/lock`) find holders by name. A game's item, role or switch mod writes the names; `zone/key` writes them on a pressure plate.

## Components

- `key = { names = { "<name>", ... } }`: on any holder, on the server. Defaults on both sides (`shared/`): `{ names = {} }`.
- **Sync.** A replicated holder (one with a `core/net/sync` table: a player, an item it carries) syncs `key` from the server, and loses the entry when `key` goes. A map's node is each side's own copy of the map, so it has none, and its keys are the server's alone.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First (server) | `key/sync` | On `key` added or a changed `core/net/sync`: the `key` entry, where the holder has a sync table |
| First (server) | `key/sync` | `key` taken off a replicated holder that stays: its entry goes |

## Use

```lua
-- on the server: a keycard a player carries (a child of the player counts as held by it)
commands:spawn({ key = { names = { "red" } }, ChildOf = player, Transform = {}, ["core/net/sync"] = {} })
-- a role
commands:entity(player):insert({ key = { names = { "engineer" } } })
```

## Notes

- Names are the game's own: the library gives none a meaning.

## Tests

In `tests/test_key.lua` (host, headless), with `key/lock` and `zone/key`: K9 a carried key syncs from the server, a map's node gets no entry · K9b a holder given a sync table later syncs its keys · K11 a key taken off a replicated holder takes its sync entry · K8 a hot reload of its server half; and every lock case finds its keys by name, on a player, an item it carries, a node.
