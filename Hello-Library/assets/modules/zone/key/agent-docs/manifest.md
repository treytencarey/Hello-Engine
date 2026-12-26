---
depends_on: [zone, key]
conflicts_with: []
exposes: [zone/key]
keywords: [pressure plate, floor switch, stand here, two players, puzzle, key from area]
---

# zone/key

A zone that holds a key while enough players stand in it: a pressure plate. A kind of zone (`base = "zone"`): authored beside `zone` on a node, which decides who is inside. Its key is the node's own `key`, which locks count (`key/lock`). Server only.

## Components

- `zone/key = { name, min = 1 }`: on a node beside `zone`. Defaults declared on the server.
- It owns the node's `key`: `{ names = { name } }` while at least `min` players are in the zone's `zone/inside`, and no `key` otherwise. Taken off a node that stays, the key goes.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| Update (server) | `zone/key` | On `zone/key` added or changed, or `zone/inside` changed: the key while enough stand in it |
| First (server) | `zone/key/removed` | `zone/key` taken off a node that stays: its key goes |

## Use

```lua
-- two plates, and a lock needing both held at once
for _, x in ipairs({ -4, 4 }) do
    commands:spawn({ Transform = { translation = { x = x, y = 1, z = 0 } },
        zone = { size = { x = 2, y = 3, z = 2 } }, ["zone/key"] = { name = "plate" } })
end
commands:spawn({ Transform = {}, ["key/lock"] = { needs = { { name = "plate", n = 2 } } } })
-- one plate needing two players on it
commands:spawn({ Transform = {}, zone = {}, ["zone/key"] = { name = "heavy", min = 2 } })
```

From Blender: an empty with `zone` and `zone/key` (`{"name": "plate"}`) as Custom Properties.

## Notes

- A node is one kind of zone, so a plate that is also a safe area is two nodes.

## Tests

In `key/tests/test_key.lua` (host, headless): K2 two plates, one player on each, open a lock needing two; one stepping off takes its key · K7 a plate with `min = 2` holds its key only once both stand on it · K6 a lock needing that plate and a key · K8 a hot reload of its server half: every plate's key as it was · K15 `zone/key` taken off the plate both stand on: its key goes, and the lock closes.
