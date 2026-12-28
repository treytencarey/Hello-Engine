---
depends_on: [zone, key]
conflicts_with: []
exposes: [zone/key, zone/key/spent]
keywords: [pressure plate, floor switch, stand here, two players, puzzle, key from area, grant]
---

# zone/key

A zone that gives its key to the players standing in it: a pressure plate. A kind of zone (`base = "zone"`): authored beside `zone` on a node, which decides who is inside. Each player inside holds the plate's name, so a plate, a role and a carried item are the same thing to a lock (`key/lock`). Server only.

## Components

- `zone/key = { name }`: on a node beside `zone`.
- It writes the entry `key["zone/key/<zone>"] = { name }` on each player in the zone's `zone/inside`, and takes it back when the player leaves, when `zone/key` goes, or when `zone` or the node does. It writes no other entry, and the node holds no key itself.
- `zone/key/spent = { <player>, ... }`: on the zone, the players inside whose grant a lock consumed (`key/used` naming this zone's entry). A spent player loses the entry and is not given it again until it has left; leaving takes it off the list.

## Events

- Reads `key/used = { entity, lock, name, source }`: with `source` this zone's entry, the player is spent.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| Update (server), on `zone/key` added, changed or removed, `zone/inside` changed or removed, or `zone/key/spent` changed | `zone/key` | Every grant as it should stand: each plate's players inside and not spent hold its entry, every other `zone/key/<zone>` entry goes, a spent player no longer inside leaves the list |
| observer `key/used` (server) | | A grant of a plate's used up: that player joins its `zone/key/spent` |

## Use

```lua
-- two plates, and a lock needing both held at once
for _, x in ipairs({ -4, 4 }) do
    commands:spawn({ Transform = { translation = { x = x, y = 1, z = 0 } },
        zone = { size = { x = 2, y = 3, z = 2 } }, ["zone/key"] = { name = "plate" } })
end
commands:spawn({ Transform = {}, ["key/lock"] = { needs = { { name = "plate", n = 2 } } } })
-- one plate needing two players on it: the same plate, and n = 2 on the lock
commands:spawn({ Transform = {}, zone = {}, ["zone/key"] = { name = "heavy" } })
commands:spawn({ Transform = {}, ["key/lock"] = { needs = { { name = "heavy", n = 2 } } } })
-- standing here lets you use the terminal once, until you step off
commands:spawn({ Transform = {}, ["key/lock"] = { needs = { { name = "terminal", by = "user", consume = true } } } })
```

From Blender: an empty with `zone` and `zone/key` (`{"name": "plate"}`) as Custom Properties.

## Notes

- A plate is told apart from another only by its name: plates feeding different doors need different names.
- A node is one kind of zone, so a plate that is also a safe area is two nodes.
- **Breaking** from `{ name, min }`: `min` is gone (a lock's `n` counts the players), and the node no longer holds the key.

## Tests

In `key/tests/test_key.lua` (host, headless): K2 two plates, one player on each, open a lock needing two; one stepping off takes its entry · K2b each player on a plate holds its entry, the plates hold no key · K7 the duo plate grants its key to each player on it · K6 a lock needing two on that plate and a consumed key: the key kept until both stand on it, the plate held first or the key pressed again then · K16 a role beside a plate's grant stays when the grant goes · K17 a consumed grant: spent while there, granted again after stepping off and back on · K8 a hot reload of its server half · K15 `zone/key` taken off: the grant goes from the player on it · K22 `zone` taken off: likewise.
