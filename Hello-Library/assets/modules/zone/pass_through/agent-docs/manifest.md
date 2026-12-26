---
depends_on: [zone, pass_through]
conflicts_with: []
exposes: [zone/pass_through]
keywords: [safe zone, spawn area, walk through players, no player collision, shared spawn]
---

# zone/pass_through

A zone whose players walk through each other: every player standing in one has `pass_through`, and loses it once it stands in no such zone. A kind of zone (`base = "zone"`): authored beside `zone` on a node, which decides who is inside. Over a shared spawn point it keeps players who spawn on top of each other from pushing apart. Server only; `pass_through` is synced from the server to every client by its own mod.

## Components

- `zone/pass_through = {}`: on a node beside `zone` (a map's custom property, or an entity a mod spawns).
- It writes `pass_through = {}` on each player in the zone's `zone/inside` and takes it off a player in no zone of this kind.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| observer `zone/entered` (server) | | A player entering a zone of this kind gets `pass_through` (a player arriving inside one gets it in its spawn, as `zone` lists it before core first sends it) |
| observer `zone/left` (server) | | A player leaving any zone, now in no zone of this kind, loses it |
| First (server) | `zone/pass_through/init` | `zone/pass_through` added (a node made this kind, every node after a reload): each player already in its list gets it |
| First (server), while one was taken off | `zone/pass_through/removed` | A zone of this kind gone (taken off, despawned, its map unloaded), as `zone` says nobody leaves then: each player with `pass_through` in no zone of this kind loses it |

## Use

```lua
-- on the server: players spawning here walk through each other
commands:spawn({
    Transform = { translation = { x = 0, y = 1, z = 0 } },
    zone = { size = { x = 6, y = 3, z = 6 } },
    ["zone/pass_through"] = {},
})
```

From Blender: an empty with the Custom Properties `zone` (`{"size": {"x": 6, "y": 3, "z": 6}}`) and `zone/pass_through` (`{}`).

## Notes

- It owns `pass_through` on players: a player given `pass_through` by another mod loses it on leaving any zone while in none of this kind, and when a zone of this kind goes.
- Overlapping zones of this kind are one area: a player walking from one into another through where they overlap keeps it.

## Tests

`tests/test_zone_pass_through.lua` (host, headless), with players the spawner makes for connected clients, moved as their clients move them: T1 two spawned in a zone of this kind have it in the frame core first sends them, synced from the server · T2 out of every zone, it goes · T3 into a zone of no kind, none · T4 into another of this kind, it again · T5 its zone despawned while it stands there, it goes · T6 a hot reload: kept, and given to one walking in after · T10 from one zone of this kind into an overlapping one: kept · T7 a zone made this kind gives it to who stands there · T8 `player` taken off, it goes · T9 every zone of this kind despawned, the last one standing in one loses it.
