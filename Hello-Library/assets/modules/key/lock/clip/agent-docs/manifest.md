---
depends_on: [key/lock, animation/clip]
conflicts_with: []
exposes: [key/lock/clip, key/lock/clip/gave]
keywords: [door, lift, gate, opens when unlocked, animated door, lever, plate sinks, reaction]
---

# key/lock/clip

A clip that plays with its lock: forward while the lock is open, backward while it is closed. A door, a lift, a gate, a plate sinking. A kind of `key/lock` (`base = "key/lock"`), authored beside it on the same node; on its own a node gets `key/lock` with its defaults (open). The clip is readied on each side, as a map's node is each side's own copy; the speed is the server's, which `animation/clip` publishes by `Name`, so every client plays it, a late joiner included.

## Components

- `key/lock/clip = { clip, target, speed }`, on the lock's node. Defaults on both sides (`shared/`).

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `clip` | an animation of the node's scene, by name or asset path; `""` the clip already on the root (a lever's own) | `""` |
  | `target` | the `Name` of the node the clip moves, looked for under the lock's own root (two maps' doors of one name stay apart); `""` the lock's node | `""` |
  | `speed` | how fast it plays: `speed` while open, `-speed` while closed (1 plays it at its own length) | 1 |

- The clip's **animation root** is the target, or its nearest ancestor, with an AnimationPlayer (Bevy's glTF loader puts the player on the animation's root). A root with no `animation/clip` is given `animation/clip = { clips = { [clip] = 1 }, speed = ±speed }` and `key/lock/clip/gave = { lock = <the lock> }`; a changed `clip` gives the new one. A root whose `animation/clip` is its own (Blender) is never given or taken: its speed is driven when `clip` is `""` or its clips list `clip`, and it is left alone otherwise. A root with no `animation/clip` and no `clip` named gets nothing.
- **Every client plays it.** A client readies its copy of the root too (at `-speed`, unless `key/lock`'s client half has already put `key/lock/open` there from the server's record of the lock); `animation/clip`'s client half then puts the server's speed and time on it from the server's record of the node, as the clip arrives and whenever the record changes. A client joining after the lock opened gets its door open, from the server's time.
- On the server it writes only `animation/clip.speed`, on the root, from `key/lock/open`: on its edges, when the clip is readied, and when a root's player arrives after the lock (a scene spawned later). No client writes the speed.
- Taken off, or the lock despawned, a root it gave loses `animation/clip` and the mark, wherever it stands.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First (both sides), on `key/lock/clip` changed or removed, or an AnimationPlayer added | `key/lock/clip/ready` | Each lock's root readied (`shared/root.lua` finds it): a root with no `animation/clip` given the clip, at `speed` while the lock is open (the server's) and `-speed` otherwise, and marked; a changed `clip` given again; a marked root no lock uses loses what it was given |
| First (server), after `key/lock/clip/ready`, on `key/lock/clip` changed, `key/lock/open` added or removed, or an AnimationPlayer added | `key/lock/clip` | Each lock's root's speed written from the lock, where this lock gave the clip or the root's own clips list it |

## Use

```
Blender, on an empty beside the door (the door's animation root, or a node under it, named "door"):
  key/lock       {"needs": [{"name": "plate", "n": 2}]}
  key/lock/clip  {"clip": "door_open", "target": "door", "speed": 0.5}
```

```lua
-- a lever whose own clip turns while a key is held somewhere
commands:spawn({ Name = "lever", AnimationPlayer = {}, ["animation/clip"] = { clips = { pull = 1 }, speed = 0 },
    ["key/lock"] = { needs = { { name = "power" } } }, ["key/lock/clip"] = {} })
```

## Notes

- All the clips of one animation root share its speed: give each door its own root.
- One kind per lock node: a door and a light on one condition are two lock nodes with the same needs.
- **The animation root must not stand below the lock's node.** The mark is this mod's sub-component, and the registry despawns a carrier's descendants carrying one when `key/lock/clip` is taken off. Put the lock on an empty beside the door, or on the root itself.
- Closed at first, a clip given here plays backward, which holds it at its start.

## Tests

In `key/tests/test_key.lua` (host, headless), with frames standing in for a scene's animation roots (`AnimationPlayer = {}`): K21 a door found at the frame above the leaf it names, given its clip backward while closed, forward at its speed while open, backward again; a latched lock that is its own root stays forward; a lever whose own clips do not list the clip left alone, one named with no clip driven and never marked; a bare root with no clip named given nothing; another map's frame of the same name untouched · K21b a changed clip · K20 alone on a node it brings its lock, and readies a late player forward; a lever with its own clip whose player arrives late is driven forward, never marked · K8 a hot reload keeps every speed · K19 taken off: the frame and the self-rooted lock lose what it gave, the lever keeps its own · K19b its lock despawned: its door loses it. On a client, `key/tests/test_key_clip_client.lua` (headless, the server's records spawned as the net delivers them): KC1 the client readies a map's door closed, marked · KC2 the lock opened on the server (its record) plays it at the server's speed · KC3 a late joiner's door, its record first, plays at the server's speed · KC4 a hot reload of the shared half keeps the clip and the server's speed.
