---
depends_on: []
conflicts_with: []
exposes: [key]
keywords: [key, keycard, role, pressure plate, lever, unlock, holder, door key, grant]
---

# key

Keys as names on any holder: a player (a role it plays, a plate it stands on), an item it carries (a keycard), a source in the world (a lever pulled). A key opens nothing itself and points at nothing: locks (`key/lock`) find holders by name. Each mod that gives keys writes its own entry: a game's item, role or switch mod, and `zone/key` for the players on a plate.

## Components

- `key = { [<source>] = { "<name>", ... } }`: on any holder, on the server. Defaults on both sides (`shared/`): `{}`.
  - One entry per source: the writing mod's name, or `<mod>/<entity>` where one mod grants from several places (`zone/key/<zone>`).
  - A holder holds the union of its entries' names; a lock counts it once for a name however many entries name it.
  - **Each source writes and removes only its own entry**, so two sources on one holder (a role and a plate) never erase each other:

    ```lua
    commands:entity(holder):entry("key"):or_default():and_modify(function(k) k["mygame/role"] = { "engineer" } end)
    commands:entity(holder):entry("key"):and_modify(function(k) k["mygame/role"] = nil end)
    ```
  - An empty entry, or an empty `key`, holds nothing.
- **Sync.** A replicated holder (one with a `core/net/sync` table: a player, an item it carries) syncs `key` from the server, and loses the entry when `key` goes. A map's node is each side's own copy of the map, so it has none, and its keys are the server's alone.

## Events

- `key/used = { entity, lock, name, source }` (triggered by `key/lock`): a consumed key given from `entity`'s entry `source`. The mod that wrote that entry uses the key up; `key/lock` never changes an entry.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First (server) | `key/sync` | On `key` added or a changed `core/net/sync`: the `key` entry, where the holder has a sync table |
| First (server) | `key/sync` | `key` taken off a replicated holder that stays: its entry goes |

## Use

```lua
-- on the server: a keycard a player carries (a child of the player counts as held by it)
commands:spawn({ key = { ["mygame/item"] = { "red" } }, ChildOf = player, Transform = {}, ["core/net/sync"] = {} })
-- the item's mod, using it up when a lock consumes it
app:add_observer(On["key/used"], { Commands }, function(event, commands)
    if event.source == "mygame/item" then commands:entity(event.entity):despawn() end
end)
```

## Notes

- Names are the game's own and world-wide: the library gives none a meaning, and two plates feeding different doors need different names.
- **Breaking** from `key = { names = { ... } }`: a reader of the old shape reads nothing.

## Tests

In `tests/test_key.lua` (host, headless), with `key/lock`, `zone/key` and `key/lock/clip`: K1 a holder naming a key in two entries counts once · K16 a player's role stays when the plate grant beside it goes · K18 `key/used.source` names the first of an item's entries naming the key, both left as they were · K9 a carried key syncs from the server, a map's node gets no entry · K9b a holder given a sync table later syncs its keys · K11 a key taken off a replicated holder takes its sync entry · K8 a hot reload of its server half.
