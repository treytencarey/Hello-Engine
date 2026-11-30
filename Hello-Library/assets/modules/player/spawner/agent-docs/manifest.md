---
depends_on: [player, core/net/peer]
conflicts_with: []
exposes: [player/spawner, player/spawner/point, player/spawner/player, player/spawner/players, player/spawner/look]
keywords: [spawn, spawn point]
---

# player/spawner

Players for a world's server: one for each connected client, on a free, ready spawn point that the world's map carries, despawned when the client leaves or goes back to only watching, and each linked to its spawner. A client waits with no player until a point is ready. A world's boot puts it on an entity on the server. A game whose players need more extends it: its spawner has this mod as its `base`, as a creature's spawner has `ai/spawner` (Use). Runs where its component is (a root `init.lua`); never synced.

## Components

- `player/spawner = { lift }`: missing fields get defaults when it is added:

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `lift` | metres above a point, along the point's up, that a player's body is placed | 1 |

- `player/spawner/point = {}`: a spawn point. It is on a map's node, which gives it a `Name` (claims go by name, which a re-export keeps) and its place: its `GlobalTransform`, facing its −Z. A map made in Blender carries it as a custom property named `player/spawner/point` on an empty, which `gltf/mod_registry` turns into this component; a map built in Lua spawns an entity with it, a `Name` and a `Transform` (`map/default` does). Each side has its own copy of the map's points, so it is never synced.
  - **Ready:** a point is ready when the nearest `SceneRoot` above it has `collider/status.state == "done"`, which `collider` writes once `collider/mesh` and `collider/bb` have built the scene's colliders, or at once when no scene holds it. A point in a scene with no collider mod on any node gets no status, and is never ready.
  - **Claims:** every player claims a point, a handed-over one included: the first ready point by name that nobody holds, else the least held, the first by name of a tie. A point claimed earlier in the same run counts as held. A claim counts the player in its point's occupancy, wherever the player stands.
  - **Re-claims:** a player whose claim names no point any more (a re-export renamed or deleted it), or that has none (it arrived when no point was ready), claims the least held ready point the same way, on the spawner's next edge: `player.spawn_point` changes, and the player is not moved. A claim whose point is still there is kept, ready or not, so a re-export that keeps the name keeps the claim.
- Each player it spawns is a root with `player = { client_id, spawn_point }`, `player/spawner/player` (below), `Transform`, a kinematic capsule body (`RigidBody3d`, `Collider3d`, `LockedAxes3d`, `Velocity3d`), `core/net/owner` (the client's `core/net/connection` entity), `["core/net/peer/share"] = { stable_id = "player_<client_id>" }` (so a world linked to this one by a portal mirrors it, and core's peer switch can hand it over), the `core/net/sync/Transform` shadow the owner's Transform arrives in, and `core/net/sync` (Transform from the owning client, unreliable; the body from the server; `core/net/peer/switch` from the server to the owner). `["core/script/owner"] = false`: a player is not reaped with this mod, and lives until its client leaves.
  - The switch's sync is in the spawn because a portal's server inserts the switch and the owner's client follows it (`scope/portal`): a name added to `core/net/sync` in the switch's own frame is not yet in core's index of synced names, and is never sent.
  - A fresh player stands `lift` above its point, with `player.spawn_point` the point's `Name`, and `camera = { yaw }` turned to the point's facing (the body's rotation is locked), with `camera`'s sync (`{ authority = "client", target = "owner" }`) in the spawn.
  - Its place and its camera ride the spawn: from then on the owning client keeps its own Transform and camera, and a later write moves only the server's copy.
- `player/spawner/player = { entity = <its spawner> }`, on each player it spawns: a relationship with target `player/spawner/players` and `linked_spawn = false`. A player's life follows its client's connection, not its spawner: when the spawner despawns, its players stay in the world and lose the link. The link is never synced and never crosses to another world.
- `player/spawner/players`: a spawner's players, in the order they were spawned, kept by the engine.
- `player/spawner/look = { yaw, pitch, distance }`: where a handed player looks, all of its camera that crosses. `yaw` is the camera's yaw less the body's facing (its yaw), so it holds in any world's frame; `pitch` is the camera's; `distance` is the camera's, the zoom, which a camera with no distance (first person) ignores. It crosses in a switch's `transfer_data` beside the body's `Transform`, and lands on a player only when core re-promotes one in place (below), where this mod puts it on the camera and removes it.
- A player handed over by another world's server (a portal's handover, `core/net/peer`) arrives as `core/net/connection.synced_state` on the client's connection while it still only watches. When the connection stops only watching, the player is spawned at `synced_state.Transform` (translation and rotation; through a door, core has placed it at the door's place here, turned likewise), whatever points this world has, ready or not, and claims the least held ready point as a fresh player would (none while no point is ready); with the shadow seeded there, and with a new player's camera with the look on it, `camera = { yaw = look.yaw + <the yaw of the facing it arrived with>, pitch = look.pitch, distance = look.distance }` from `synced_state["player/spawner/look"]`, and `camera`'s sync in the spawn, so the look reaches the owner in the spawn itself. How this world frames a player is its own: the rest of the camera (eye height, offset, mode) is its `camera` defaults or what a game's spawner sets on the link's `added` edge, and the body's scale is not taken. A `camera` in `synced_state` (a mirror's synced state can hold one) is never read. The timers that crossed with it, `synced_state.cooldown` (a portal's crossing timer, `scope/portal`), are its `cooldown`, with `cooldown`'s sync (`{ authority = "server", target = "owner" }`) in the spawn, so the owner's client has them from the player's first frame. They are there only when this world accepts `cooldown` from a peer. No other field of `synced_state` is taken: this world's defaults are its own. This mod names no timer. A world that takes handed players accepts `Transform` and `player/spawner/look` from a peer (`core/net/peer/accept`).
- A player that comes back to a world holding it as a mirror (it left by a portal of this world) is re-promoted in place by core, which sets what was handed on it whole, `Transform` and `player/spawner/look` among it, and seeds its `core/net/sync/Transform` shadow at the handed Transform. Every arrival is framed the same way, so it is framed again as a new player: while it was away the target's updates wrote its mirror here, its camera and scale too, and those are the target's. On the owner's `added` edge its `camera` becomes a new player's with the look on it (`{ yaw = look.yaw + <the yaw of its Transform>, pitch, distance }`, the same as a handed new player's) and its `Transform` scale a new player's (1), and the look is removed. Back with no handover (the world it went to died, and its client walks back here), core re-promotes it where that world last had it with nothing handed, and the look is the one its camera has there, relative to the body. A game's spawner then frames it as it frames a new player, on the owner's `added` edge, which every kind of arrival gives. In `First`, after core's peer inbound that re-promotes it and before the world net tracks it, so the body is sent framed; not on the mirror's `removed` edge, which is seen a frame late, after the world net sent it.
- The stand-in a client world shows while root predicts a crossing into it is `player/spawner/standin`, a mod of its own.
- A player arrived by handover when its client's connection (the `core/net/connection` with the player's `client_id`) holds `synced_state.Transform` with a `translation`. This mod adds no mark of its own: a subclass reads the connection to tell such a player apart.

## Systems

| Schedule | Set | Purpose |
|----------|-------|---------|
| PostUpdate, after `TransformSystems.Propagate` | `player/spawner/spawn` | On a changed connection, a changed `collider/status` or an added point: a player whose claim names no point, or that has none, claims the least held ready point; then each client that is not only watching and has no player gets one, linked to the spawner, with a claim: on a free, ready point, or where it stood in the world that handed it over, with its camera and the timers that crossed with it. A client with no ready point and nothing handed waits for the next of those edges. After the propagation, as a point spawned this frame has its world place only then |
| PreUpdate | `player/spawner/left` | A connection turning to only watching despawns the players in its `core/net/owns`. A connection going takes the owner off its players (core), and a `player` that loses its owner, still here and not a peer mirror (a demotion takes the owner too), is despawned |
| PostUpdate, before `core/net/peer/authority_switch` | `player/spawner/left` | On `core/net/peer/switch` added to a player (a portal handing it over), set `transfer_data.Transform` to its `Transform` and `transfer_data["player/spawner/look"]` to its look, `{ yaw, pitch, distance }` (with a `camera`); never the camera itself, keeping the other entries (the portal's timer), which core's switch sends in the same frame, placing the Transform on a door's join |
| First, after `core/net/peer/server_inbound` and `core/net/peer/client_inbound`, before `core/net/sync_track` | `player/spawner/spawn` | On `core/net/owner` added to a player whose `player/spawner/player` was not added with it (core re-promoting it in place; a new player is framed at its spawn): insert a new player's camera with the look on it (its `player/spawner/look`, or with none the look its camera has), set its Transform's scale to 1, and remove the look |

## Use

```lua
-- in a world's boot, on the server; the world's map carries the points
commands:spawn({ ["player/spawner"] = {}, ChildOf = boot:id() })

-- a point in a map built in Lua: it needs a Name
commands:spawn({ Name = "start", Transform = { translation = at }, ["player/spawner/point"] = {}, ChildOf = map })
```

In Blender, give the spawn empty the custom property `player/spawner/point` with the value `{}`, and export with Custom Properties included. Put the empty on the floor, upright: the body goes `lift` above it.

A game's own spawner is a subclass. Its server half returns `{ base = "player/spawner" }`, and the registry adds `player/spawner` beside it, so this mod places, links, shares and despawns the players. The subclass adds what its players need beyond that on the link's `added` edge, for the players whose `player/spawner/player.entity` carries its own component (`spawners:contains(link.entity)`), as `ai/archetype/wanderer/spawner` does for `ai/spawner`. What it writes into a player's Transform or camera reaches the owning client only in the spawn, so it runs in `PostUpdate`, `:after("player/spawner/spawn")`, in the frame the player is spawned: core sends the spawn in the next `First`.

```lua
-- <game>/spawn/server/init.lua
app:add_systems(PostUpdate, {
    Query[{
        added = { "player/spawner/player" },
        with = { Mut["Transform"] },
    }],
    Query[{ with = { "<game>/spawn" } }],
}, function(arrived, spawners)
    for _, p in ipairs(arrived:iter_mut()) do
        if spawners:contains(p:get("player/spawner/player").entity) then
            p:get_mut("Transform").scale = { x = 0.8, y = 0.8, z = 0.8 }
        end
    end
end):in_set("<game>/spawn/body"):after("player/spawner/spawn")

return { base = "player/spawner" }
```

A game shares its own things through a handover as the look and the portal's crossing timer do, with no change here. Each mod stamps its own entry, named after its component, into the leaving player's `core/net/peer/share.transfer_data` before core's switch sends it: on `core/net/peer/switch`'s `added` edge, in `PostUpdate` before `core/net/peer/authority_switch` (or in `Update`, as the portal does), through `get_mut` or `entry("core/net/peer/share"):and_modify`, keeping the other entries. The target world's `core/net/peer/accept` decides which entries cross. On arrival there the mod reads its entry back from `synced_state` on the client's connection, on the player's `added` edge. Names stay literal in each mod.

## Notes

- A world whose map carries no point spawns no fresh player, and says so in the log on each edge: `[PLAYER/SPAWNER] <n> client(s) waiting for a ready player/spawner/point`.
- A spawner added after clients connected serves them: the mod loads with it, and its condition's first run sees every connection as changed.
- Players outlive their spawner: removing it stops this mod, and its players stay, unlinked, until their clients leave.
- The registry takes a mod's parts with it when the mod stops, and `player/spawner/point` is one: when the last spawner goes, every map's points lose the component, so a spawner added later finds none until the map's nodes or entities are made again.
- The client drives the Transform, as there is no client prediction yet.
- Crossing: the target world's mirror of the player holds its synced state, which core's switch reads, and the body's Transform and the look ride the switch itself (`transfer_data`, whose entries win), as the mirror may be an unreliable update behind. Each entry crosses only if the target accepts its name (`core/net/peer/accept`). Leaving, the player stays in this world as a mirror of the target's new one (`player` skips setting it up again), and the client turns its body back to kinematic (`player/local`).
- What the person did crosses; how a world frames them does not. Where they stood (the Transform's translation and rotation) and where they look (the look, the zoom included) cross; the `camera` component (eye height, side offset, mode) and the body's scale stay each world's. The look's yaw is relative to the body, because a door's place may be turned: the body arrives turned with it, the camera's yaw does not, so the yaw relative to the body is added back onto the facing it arrives with. Turns are about the vertical only, as the body's rotation is locked.
- Back in place, the camera this mod frames is the server's copy. Limit (measured): the owning client keeps the camera it already holds when its player is handed back, as core's net client drops the server's copy of a client-authority component its connection owns and it holds, so the server's framing never reaches it; the client keeps the camera it left with, and a predicted crossing's stand-in puts the look on it (`player/spawner/standin`).
- A respawn for a connection that still holds `synced_state` arrives where it stood again, with the timers that crossed.
- Suites, headless: `tests/test_player_spawner.lua` (waiting, readiness, claims, the link, players outliving their spawner); `tests/test_player_spawner_scene.lua` (a scene made in Blender: no player until `collider`'s status is "done", then the player on the scene's point); `tests/test_player_spawner_net.lua` (over a real connection: no player without a point, then the player arrives on it, in the frame it arrives; handed away and back, its client sent the camera its server framed it with, red: the client keeps its own); `player/tests/test_player_handover.lua` (the share and the switch's sync; a handed player's place with no point, then its claim once one is ready; a handed player claiming the least held ready point and standing where it was handed; a new player's camera with the look on it, its yaw turned by the facing it arrived with, never the camera or scale of the world it left, and its crossing timer; leaving with its body and its relative look and zoom, and no camera; back in place, framed again as a new player with the look on it, and the look gone). `player/tests/test_player_walk_back.lua` (back with no handover: one body, the one it left, where the far world last had it, framed here). `scope/portal/tests/test_portal_return.lua` R23-R24: a real round trip between worlds that frame players differently. `player/tests/test_player_server.lua` is windowed.
