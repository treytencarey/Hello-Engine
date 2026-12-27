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
  | `sight` | `true`: a player counts only while a ray from the node to the player meets nothing solid first (the player's own colliders, and a carrier's, never block it) | `false` |

  Every shape is in the node's own axes, scale included (a cone's range and its angle stretch with a scale that is not even).
- `zone/inside = { <player>, ... }`: on the zone, on the server, the players in it, in the order they came. Written only when it differs. A player that despawns drops out (the engine closes the list).
- A player is an entity with `player` and `core/net/owner` (a mirror of another world's player is that world's), placed by its `Transform` (a player is a root). It counts by its position, except in a box or a sphere that need not see, where Rapier's overlap of its body with the zone counts from the touch of its edge.
- **Sync.** A zone a mod spawns as a replicated entity (with a `core/net/sync` table) gets `zone` and `zone/inside` in that table, from the server, and loses both with `zone`. A map's node is each side's own copy of the map, which no entity on the network names, so it has none: its `zone/inside` is the server's alone, and a client that must know reads something a kind of zone writes on a replicated entity (a player).
- **A carried zone.** A zone whose root ancestor (through `ChildOf`) is a player is carried by that player: a beam held in hand, its node at the eye inside the player's capsule. Its sight ray skips every collider under its carrier, as it skips the player tested; carried two levels down (zone → item → player) counts the same. A zone whose root is no player (a map's node, under the map's root) skips nothing of its root's, so it never sees through its own map's walls. No component names the carrier: the hierarchy does.
- On a box or a sphere that need not see: `Collider3d` (its shape), `ColliderMassProperties3d = { Density = 0 }` and `ActiveCollisionTypes3d` (Rapier's default with `KINEMATIC_STATIC` and `KINEMATIC_KINEMATIC`), `collision_trigger` if missing, whose mod makes it a sensor (`Sensor3d`); the three shape parts only once the zone holds `Sensor3d`, and again whenever `zone` changes. No body: the zone stands where its node stands (see Notes). A cone and a zone that must see have none, and lose them when `zone` changes to such a one. All go with `zone` from an entity that stays.

## Events

- `zone/entered = { entity = <the zone>, player }` and `zone/left = { entity = <the zone>, player }`, on the server, once per player per crossing, after `zone/inside` has it (or no longer has it). Observe them with `app:add_observer(On["zone/entered"], ...)` and check `event.entity` is one of the kind's own zones.
- Nobody is said to leave when a zone goes (taken off, or its map unloaded), nor when a player despawns: a kind that gave its players something takes it back on its own component's `removed` edge.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First (server), before `collision_trigger/init` | `zone/shape` | On a changed `zone`, or `Sensor3d` added to a zone: a box or a sphere that need not see gets `collision_trigger` if missing, and, once it holds `Sensor3d`, its collider (no body), weightless and meeting kinematic bodies, so Rapier never builds it solid; any other zone's are taken off |
| First (server) | `zone/sync` | On `zone` added or a changed `core/net/sync`: the entries of `zone` and `zone/inside`, where the zone has a sync table |
| First (server), before `core/net/sync_track` | `zone/arrive` | On `core/net/owner` added to a player (every arrival, before core first sends it): in each zone it stands in (its shape, and its sight), it is listed and said to enter, so a kind acts in the spawn |
| Update (server) | `zone/sensed` | On a changed `collision_trigger` of a box or a sphere that need not see: the players that `entered` are listed, those that `exited` taken out |
| Update (server), while there is a cone or a zone that must see | `zone/polled` | Each frame: every player tested by its position, and with `sight` a ray from the node, past the colliders under that player and under the zone's carrier, that sees through sensors |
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
- **A sensor is never solid.** Its shape goes on only once the zone holds `Sensor3d` (`collision_trigger`'s, added the frame its trigger arrives), never by trusting the two to land in one frame: a mod required again when a scene spawns again skips a frame, and a shape built without `Sensor3d` is a fixed solid that shoves a body standing inside (measured in a map whose zones re-spawned). So a fresh zone counts from the frame after its trigger is a sensor, and until then pushes nothing and counts no one. A zone whose entity already holds `Sensor3d` gets its shape at once.
- **A sensor stands where its node stands.** Its collider has no body of its own: Rapier places it from the node's `GlobalTransform`, follows the node when it moves, and writes nothing back, so nothing but the zone's owner writes its `Transform`. A body of its own, built in the frame a node is spawned (a light's zone child, a map's node), took the node's offset for a world place before transforms propagated, and wrote a `Transform` back from it: the zone stood elsewhere for good. Under a body (a carrier's) the collider joins that body: weightless (density 0), so it changes neither the carrier's mass nor how it moves, and it meets kinematic bodies (`KINEMATIC_KINEMATIC`), so a box carried by a player (kinematic on the server) holds other players. Its carrier's own colliders are on the same body, so a carried sensor never lists its carrier.
- A ray from a node inside solid geometry (a lamp's node in the ceiling's collider) is blocked at once: place a zone that must see where its node stands in the open.
- A base has one child per entity, so one node is one kind of zone; two kinds over one place are two nodes.
- A player handed back from another world arrives with `core/net/owner` added again, and is found like a new one.

## Tests

`tests/test_zone.lua` (host, headless), with players the spawner makes for connected clients, moved as their clients move them: Z1 two spawned inside a scaled box are listed as they are first sent, each said to enter once; never in a zone over them that a wall keeps from seeing them, nor in a box above them; every zone has its list; the defaults · Z1b a zone spawned under a parent far off lists nobody at the origin · Z2 walking out, said to leave once · Z3 into a sphere · Z4 a turned cone: within its range and angle, past its angle, past its range · Z5 a cone and a box that must see: behind a wall not, in the clear (through a sensor) yes · Z6 a hot reload with a player touching a sphere's edge: the lists stay, none written, nothing more said, and leaving after it said once · Z5b a sphere that must see holds a player within its radius past a box's half size · Z11 a cone made a box: the player outside the box leaves, and it is a sensor; a box made to see has none · Z7 a replicated zone syncs both, one with no sync table none · Z8 `player` taken off one that stays, said to leave · Z9 a player despawned, out of the list · Z10 `zone` taken off: its list, sensor and sync entries go · Z12 a cone that must see, carried at a player's eye inside its capsule: another player in the clear held from the frame it is found, one behind a wall not · Z13 a map's zone that must see holds no one behind its own map's wall, and holds in the clear · Z14 a player arriving in a carried cone's view is held as it is first sent · Z15 a box zone child spawned with its turned parent in one frame stands at the parent's place times its offset, its `Transform` the offset, first seen and 60 frames on, and holds a player there · Z16 a zone on a scene's node (`tests/fixtures/zz_zone_scene.gltf`, a JSON-string custom property under a turned node) the same, both loads · Z17 a box carried by a player holds another walking in, and lets it go walking out · Z18 a zone on a dynamic body's child leaves its mass · Z19 a hot reload: placed zones stay, the carried box keeps its player · Z10 and Z11 also see the collider and its mass go · Z20 a zone put round an awake dynamic body on a trigger that is not a sensor yet (its mod's frame skipped) moves it by nothing and has no shape · Z21 made a sensor, its shape lands and a player walking in is counted · Z22 a zone spawned round a body as `collision_trigger` reloads moves it by nothing · Z23 a zone on an entity already a sensor gets its trigger and counts · Z0b in no frame does a zone hold `Collider3d` without `Sensor3d`.
