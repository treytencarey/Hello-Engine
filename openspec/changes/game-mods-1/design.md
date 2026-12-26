## Decisions

### 1. `zone`, a base for volumes

```lua
-- zone = {
--     shape = "box" | "sphere" | "cone",
--     size = { x, y, z },        -- a box's full size, in the node's axes, before its scale
--     radius = <metres>,         -- a sphere's
--     range = <metres>, angle = <radians>,   -- a cone's, its apex at the node, along -Z
--     sight = false,             -- true: only players it can see from its node
-- }                                                       server; synced to everyone
-- zone/inside = { <player>, ... }                         server; synced to everyone
-- event zone/entered, zone/left = { entity = <the zone>, player }
```

Decided on the server: box and sphere by a sensor through `collision_trigger`, a cone by its shape test, `sight` by a ray from the node. Players only (`player`). A player spawned inside is found on arrival, as its body reaches Rapier only after it is sent. A kind of zone names `zone` as its base and is authored as its own custom property beside `zone`; `zone` names no kind. The list lives on the zone, not as a relationship on the player, because a player may stand in several zones and a relationship has one target. A base has one child per entity, so one node is one kind of zone.

### 2. `key`: keys and locks

```lua
-- key = { names = { "<name>", ... } }       on any holder, server; synced to everyone
-- key/lock = {
--     needs = {                              -- every one met at once
--         { name = "<name>", n = 1,          -- at least n holders of it
--           by = "anyone" | "user",          -- anyone: any holder in the world; user: the player who
--                                            --   presses the lock, or an entity below it
--           consume = false,                 -- a user's key, used up as it is given
--           label = <name> },                -- what the words call it
--     },
--     hold = "live" | "latch",
--     words = { need = "Needs %s" },         -- the prompt while closed; the HUD on a refused press
-- }                                           server; synced to everyone
-- key/lock/given = { "<name>", ... }          server, synced: user keys put in so far; kept
-- key/lock/open = {}                          server, synced: while it is open
-- event key/used = { entity = <the holder>, lock, name }
-- zone/key = { name, min = 1 }               holds `name` while at least `min` players are inside
```

The lock finds its keys itself; nothing points at it.

- **By anyone:** the lock queries every holder of `key` and counts holders of each needed name, running only when a `key` is added, changed or removed or a `key/lock` changes. The name is the address, so a source spawned after the lock, or respawned, counts with nothing to resolve.
- **By the user:** the lock observes `interact/pressed` on itself. The presser's keys are its own and those of the entities below it (`ChildOf`), so a carried item counts and `key` names no item mod. A needed key found there joins `key/lock/given` and stays; if `consume`, `key/used` is triggered for its holder at once. A press that gives nothing while a user-need is missing gives the presser's `hud/message` (where present) `words.need`, naming the first missing `label`.
- **Open:** every anyone-need met now and every user-need given; `latch` stays open once open. Under `live`, let-go plates close it, and a given key stays given.
- **Presses:** a lock with no user-need writes `interact/target.locked["key/lock"]` on its target while closed, so a press is refused with its words; a lock with a user-need writes none, so the press reaches it.
- **What reads `key/lock/open`** is the game's (a door's clip, a light): the lock opens nothing itself.
- **A consumed key** is used up by its holder's own mod on `key/used`; `key` changes no holder.

Why the lock queries: a link from each source would be resolved once from a node name and break when the source respawns. Why one list of needs and no "any of": "n holders of a name, all at once" covers "all" and counts, and a key holds several names, so a key that opens either of two locks holds a name each lock needs. Why names: a carried key, a pressed plate, a pulled lever and a player's role are each "holds this name now", and one rule reads them all. Names are world-wide: a scene placed twice shares them, so a scope (the lock's own scene instance) is a later field when a game needs it. A time window and an order are later fields too.

### 3. `voice` channels

```lua
-- voice/channels = { [<writer>] = "<channel>" }   on a player, server; synced to everyone
```

Two players sharing any channel hear each other at full volume in both ears, however far apart; otherwise by distance and the speaker's side. Each writer adds and removes only its own entry, as `voip/volume` is written. `voice` reads nothing else to decide.

### 4. The player mods

`stats` names no stat: each stat is a sub-mod registering its entry, and a game's own (oxygen, hunger) is added the same way. A UI runs on a changed `stats/now`, written with `set_if_neq` on each side, so a still stat costs it nothing. `avatar/look` (components `avatar/look`, `avatar/look/aim`, `avatar/look/sent`, `avatar/look/shown`, `avatar/look/joints`) turns the joints of its `chain`, each by its `share`, after animation poses the model; it leaves any eye to the camera mod, which reads the head joint's pose if it wants the eye carried. `hide_head` shrinks the head joint on its owner's screen only. `pass_through` puts a body in its own collision group that meets everything but other such bodies.

### 5. `avatar/look` and `hide_head` on any skeleton, with no names given

Backrooms' defaults name its own character's joints (`spine_05`, `neck_01`, `neck_02`, `head`), so on a Mixamo body (`mixamorig:Head`) neither mod finds anything. In the library both find the head themselves when no names are given: `avatar/look`'s `from` and `chain`, and `hide_head`'s `joint`, have no default. Names given are used exactly, as in Backrooms.

- **Found by name, among the skin's joints:** a head is a joint whose name, lowercased, with a trailing index (`_01`, Blender's `.001`) taken off, ends with `head`, whatever comes before (`mixamorig:`); a neck's holds `neck`. Only the skin's joints count, so a mesh named like a head (`SM_Box_Head`) is never taken. That reads Mixamo, Unreal's mannequin and a MetaHuman, Character Creator, VRM, Daz and 3ds Max's Biped. A rig named otherwise (Rigify's `DEF-spine.006`) gives its names, as before.
- **Every skeleton's head:** the joints named as a head that hang from a neck, one per skeleton; a joint below the head named like one (a face's `Forehead`) hangs from the head, not a neck. With none hanging from a neck, the shallowest. A model with two skeletons, a MetaHuman's face exported apart from its body, has two heads: `avatar/look` turns both and `hide_head` shrinks both, or the face would stay put (or float in front of the eye) while the body's head moved.
- **The chain:** the necks above the head, and `from` the joint above them. The head takes half the turn and the necks the other half, the one nearest the spine the most: on Unreal's skeleton that is Backrooms' own split (`neck_01` 0.3, `neck_02` 0.2, `head` 0.5), so Backrooms' `look = {}` turns its character as before.
- **A chain with gaps:** a joint between `from` and the head that the chain does not name is carried through with no turn of its own, so a chain naming only `head` over `spine_05` still turns the head by the whole look.
- The rules are plain functions on names in `avatar/shared/head.lua`, required by `avatar/look` (a sub-mod of `avatar`) and by `hide_head`, which names `avatar` in its `depends_on` for it (the standard's rule for a parent's shared files). `avatar/rig` is not used: adding it from `avatar/look` would keep `avatar` from adding its `avatar/solver` with the first hand request, and its handles skip the joints between `Neck` and `Head`.
- `avatar/look/joints` becomes `{ { { entity, share, rest }, ... }, ... }`, one chain per skeleton, the parent of its first joint read through `ChildOf` each frame, and `hide_head/joint` becomes `hide_head/joints = { { entity, scale }, ... }`. Both are each client's own derived state, which nothing outside the two mods reads (Backrooms at `d9291e6`: no reader).
- **A joint no clip writes:** Backrooms relied on every clip writing the turned joints and the head's scale each frame. A skeleton nothing animates (a face driven apart) would spin as the turn built up, and a clip that keys no scale (the library's test models) leaves the head shrunk once `hide_head` goes. So each joint keeps what it was as found: `avatar/look` puts each turned joint back to it before the clips sample, and both put it back when the mod goes (and `hide_head` when a head is held no more).
- The defaults of `avatar/look`, `hide_head` and `facing/look` are declared in each mod's `shared/` half, so a value added on a client (a suite, a game with no server half) is whole too.

### 6. `pass_through` in group 31, composed with the body's other filters

Backrooms' `pass_through` wrote `{ memberships = GROUP_32, filters = GROUP_1 }`. In the library group 32 is `avatar/ragdoll`'s: a `pass_through` body would walk through others' ragdoll limbs, and the ragdoll putting 32 back into a limp character's filters would let two `pass_through` bodies meet. So `pass_through` uses group 31, unused in the library, and changes only that group: memberships 31 alone, the body's own filters without 31; taken off, every membership and 31 back in its filters. The component, its sync and what it does (two such bodies pass, each meets everything else) are Backrooms'.
