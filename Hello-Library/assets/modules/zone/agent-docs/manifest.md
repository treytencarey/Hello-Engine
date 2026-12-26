---
depends_on: [collision_trigger, player]
conflicts_with: []
exposes: [zone, zone/inside]
keywords: [trigger volume, area, region, who is inside, enter area, leave area, safe zone, beam, line of sight]
---

# zone

A base for volumes that know which players stand in them: a box, a sphere or a cone, optionally only the players it can see from its node. It keeps who is inside (`zone/inside`) and says who came and went (`zone/entered`, `zone/left`). It does nothing with them: each kind of zone is a sub-mod, `zone/<name>`, that names `zone` as its `base` and acts on its own zone's list and events (`zone/pass_through`, `zone/key`), so a game adds its own kinds. Decided on the server.

## Components

- `zone = { shape, size, radius, range, angle, sight }`: on a node (a map's custom property, or an entity a mod spawns). The defaults are declared on both sides (`shared/`).

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `shape` | `"box"`, `"sphere"` or `"cone"`; any other is a box | `"box"` |
  | `size` | a box's full size `{ x, y, z }`, centred on the node, in its axes, before its scale | 4 × 3 × 4 |
  | `radius` | a sphere's, in the node's units | 2 |
  | `range` | how far a cone reaches from its apex, the node, along the node's −Z | 10 |
  | `angle` | a cone's half angle, radians | 30° |
  | `sight` | `true`: a player counts only while a ray from the node to the player meets nothing solid first | `false` |

  Every shape is in the node's own axes, scale included (a cone's range and its angle stretch with a scale that is not even).
- `zone/inside = { <player>, ... }`: on the zone, on the server, the players in it, in the order they came. Written only when it differs. A player that despawns drops out (the engine closes the list).
- A player is an entity with `player` and `core/net/owner` (a mirror of another world's player is that world's), placed by its `Transform` (a player is a root). It counts by its position, except in a box or a sphere that need not see, where Rapier's overlap of its body with the zone counts from the touch of its edge.
- **Sync.** A zone a mod spawns as a replicated entity (with a `core/net/sync` table) gets `zone` and `zone/inside` in that table, from the server, and loses both with `zone`. A map's node is each side's own copy of the map, which no entity on the network names, so it has none: its `zone/inside` is the server's alone, and a client that must know reads something a kind of zone writes on a replicated entity (a player).
- On a box or a sphere that need not see: `Collider3d` (its shape, written again whenever `zone` changes), and, if missing, `RigidBody3d = "Fixed"` and `collision_trigger`, whose mod makes it a sensor. A cone and a zone that must see have none, and lose them when `zone` changes to such a one. All three go with `zone` from an entity that stays.

## Events

- `zone/entered = { entity = <the zone>, player }` and `zone/left = { entity = <the zone>, player }`, on the server, once per player per crossing, after `zone/inside` has it (or no longer has it). Observe them with `app:add_observer(On["zone/entered"], ...)` and check `event.entity` is one of the kind's own zones.
- Nobody is said to leave when a zone goes (taken off, or its map unloaded), nor when a player despawns: a kind that gave its players something takes it back on its own component's `removed` edge.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First (server), before `collision_trigger/init` | `zone/shape` | On a changed `zone`: a box or a sphere that need not see gets its collider, and a fixed body and `collision_trigger` if missing, in the frame of the sensor parts, so Rapier never builds it solid; any other zone's are taken off |
| First (server) | `zone/sync` | On `zone` added or a changed `core/net/sync`: the entries of `zone` and `zone/inside`, where the zone has a sync table |
| First (server), before `core/net/sync_track` | `zone/arrive` | On `core/net/owner` added to a player (every arrival, before core first sends it): in each zone it stands in (its shape, and its sight), it is listed and said to enter, so a kind acts in the spawn |
| Update (server) | `zone/sensed` | On a changed `collision_trigger` of a box or a sphere that need not see: the players that `entered` are listed, those that `exited` taken out |
| Update (server), while there is a cone or a zone that must see | `zone/polled` | Each frame: every player tested by its position, and with `sight` a ray from the node, past its own body, that sees through sensors |
| PostUpdate (server), after `TransformSystems::Propagate` | `zone/found` | On `zone` added or changed (a reload sees every zone so): its players by its test, beside a sensor's own list |
| First (server) | `zone/removed` | `zone` taken off an entity that stays: its list, its sensor and its sync entries go |
| First (server) | `zone/removed` | `player` taken off an entity that stays: out of every list, and said to leave |

## Use

```lua
-- on the server: a zone of a kind of the game's own
commands:spawn({
    Transform = { translation = { x = 0, y = 1, z = 0 } },
    zone = { size = { x = 6, y = 3, z = 6 } },
    ["mygame/zone/heal"] = {},           -- its mod: return { base = "zone" }
})

-- the kind, on the server
app:add_observer(On["zone/entered"], { Query[{ with = { "mygame/zone/heal" } }] }, function(event, heals)
    if heals:contains(event.entity) then
        -- event.player came in
    end
end)
```

From Blender, give an empty both Custom Properties as JSON, `zone` (`{"size": {"x": 6, "y": 3, "z": 6}}`, in Bevy's axes: Blender's x, z, y) and its kind (`zone/pass_through`: `{}`); `gltf/mod_registry` puts them on.

## Notes

- A box or a sphere that need not see costs nothing while nobody crosses its edge: Rapier's sensor says who came and went. A cone and a zone that must see are tested every frame against every player, with a ray each for sight.
- A ray from a node inside solid geometry (a lamp's node in the ceiling's collider) is blocked at once: place a zone that must see where its node stands in the open.
- A base has one child per entity, so one node is one kind of zone; two kinds over one place are two nodes.
- A player handed back from another world arrives with `core/net/owner` added again, and is found like a new one.

## Tests

`tests/test_zone.lua` (host, headless), with players the spawner makes for connected clients, moved as their clients move them: Z1 two spawned inside a scaled box are listed as they are first sent, each said to enter once; never in a zone over them that a wall keeps from seeing them, nor in a box above them; every zone has its list; the defaults · Z1b a zone spawned under a parent far off lists nobody at the origin · Z2 walking out, said to leave once · Z3 into a sphere · Z4 a turned cone: within its range and angle, past its angle, past its range · Z5 a cone and a box that must see: behind a wall not, in the clear (through a sensor) yes · Z6 a hot reload with a player touching a sphere's edge: the lists stay, none written, nothing more said, and leaving after it said once · Z5b a sphere that must see holds a player within its radius past a box's half size · Z11 a cone made a box: the player outside the box leaves, and it is a sensor; a box made to see has none · Z7 a replicated zone syncs both, one with no sync table none · Z8 `player` taken off one that stays, said to leave · Z9 a player despawned, out of the list · Z10 `zone` taken off: its list, sensor and sync entries go.
