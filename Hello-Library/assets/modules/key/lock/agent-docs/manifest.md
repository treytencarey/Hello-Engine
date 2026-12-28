---
depends_on: [key]
conflicts_with: []
exposes: [key/lock, key/lock/given, key/lock/open, key/lock/node]
keywords: [lock, door, unlock, keycard, needs two players, pressure plates, puzzle, latch, consume key]
---

# key/lock

A lock: open while every need is met at once. A need is a key name, met by anyone (at least `n` holders of it in the world) or by the user (given by the player who presses the lock, from itself or an item it carries, and kept). It finds its keys by name, in the union of each holder's `key` entries; nothing points at it. It opens nothing itself and never changes a holder's keys.

It is a base: a reaction is a kind of lock, a sub-mod naming `key/lock` as its `base`, authored beside it on the same node and acting on that node's `key/lock/open` (`key/lock/clip` plays a clip). A kind alone on a node brings `key/lock` with its defaults. One kind per lock node; two effects of one condition are two lock nodes with the same needs. A game's own door may also read `key/lock/open`. What it decides is the server's; a client is shown it (see Sync).

## Components

- `key/lock = { needs, hold, words }`: on the locked entity, server. Defaults on both sides (`shared/`).

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `needs` | `{ { name, n = 1, by = "anyone" \| "user", consume = false, label = name }, ... }`, every one met at once | `{}` (open) |
  | `hold` | `"live"`: closes as soon as a need is not met; `"latch"`: stays open once open | `"live"` |
  | `words` | `{ need = "Needs %s" }`, filled with the first unmet need's `label` | |

  An anyone-need is met while at least `n` holders name it, in any of their entries; a holder naming it in several counts once. A two-player plate is `{ name = <the plate's>, n = 2 }`, as each player on it holds the name (`zone/key`). A user-need is met once given, and stays given. A kept key is given on any press; a `consume` key only on a press that opens the lock, every other need met with what that press gives, and on any other press its holder keeps it.
- `key/lock/given = { "<name>", ... }`: the user-needs given so far, kept.
- `key/lock/open = {}`: while it is open.
- `key/lock/node = { name, open, given = { "<name>", ... }, words }`: the server's record of a named lock with no `core/net/sync` table (a map's node), one per name, synced to every client, `core/script/owner = false` so it outlives a reload. `words` is the lock's `interact/target.locked["key/lock"]`, or nil. Written when it differs from the lock; gone when no such lock of that name stands (`key/lock` taken off, the node gone, or a sync table given). Two such locks of one name share the first's record.
- **Sync.** A replicated lock (with a `core/net/sync` table) syncs all three from the server. A map's node is each side's own copy and syncs nothing: its record carries the three to clients, where the client half puts `key/lock/open`, `key/lock/given` and the words on that side's node of that name, when the record arrives or changes and when the node arrives after it. Taken off an entity that stays, `key/lock`'s entries go (and `key/lock/given` and `key/lock/open` go with it, as a mod's own components do).
- **With a game's interact mod.** A lock with no user-need writes its words into its `interact/target`'s `locked["key/lock"]` while closed, and takes them out once open or when `key/lock` goes, so the press is refused with them. One with a user-need writes none, so the press reaches it.
- **With a game's HUD.** A press that gives nothing, or keeps back a `consume` key, while a need is missing writes the words of the first need missing as if every key it offered were given (the plate, not the key in hand) to the presser's `hud/message.text` and counts `hud/message.n` up, where the presser has a `hud/message`.

## Events

- Reads `interact/pressed = { entity = <the lock>, by = <the player> }`, as a game's interact mod triggers it. A press on a lock with no user-need does nothing.
- `key/used = { entity = <the holder>, lock, name, source }`: a `consume` need given, once, from the holder's entry `source` (the first, in sorted order, of its entries naming it). That entry's own mod uses it up (an item despawns itself, `zone/key` spends the grant); the lock gives the name either way, and never changes the entry.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| Update (server), on `interact/target` added, `key`, `key/lock` or `key/lock/given` added or changed, or `key` removed | `key/lock/open` | Every lock open or closed from every need; the target's words |
| observer `interact/pressed` (server) | | User-needs given from the presser and the entities below it, a `consume` one only by a press that opens the lock, then `key/used`; the HUD words on a press that gives nothing or keeps a key back |
| First (server) | `key/lock/sync` | The three entries, where the lock has a sync table |
| First (server) | `key/lock/removed` | `key/lock` taken off an entity that stays: its word in the target and its sync entries go |
| PostUpdate (server), on `key/lock`, `key/lock/open` or `Name` added or removed, or `key/lock/given`, `interact/target` or `core/net/sync` changed | `key/lock/node` | Each named lock with no sync table: its record spawned or written; records no lock stands for despawned |
| First (client), on `key/lock/node` added or changed, or a named `key/lock` node added | `key/lock/node` | The record on this side's node of its name: `key/lock/open`, `key/lock/given`, the target's words |

## Use

```lua
-- on the server: a door needing two players on plates and a red keycard, used up
commands:spawn({
    Transform = {},
    ["key/lock"] = { needs = {
        { name = "plate", n = 2 },
        { name = "red", by = "user", consume = true, label = "the red keycard" },
    } },
    ["interact/target"] = { prompt = "Open", locked = {} },
})
-- the game's door: open while ["key/lock/open"] is on it
```

## Notes

- The library has no interact, HUD or item mod. A game that has them gets the press, the words and the item used up; without them, `interact/pressed` can be triggered by any mod, and the rest is unused.
- A latched lock stays open after its needs go; a live one that loses a user-need's item keeps the need given.
- Two `consume` keys held by two players never open a lock, as neither press opens it alone: one player hands its key to the other.
- A press reads the anyone-needs as they stand; one that goes in the same frame (a player stepping off) leaves the key spent and given, and the lock opens when it is met again.

## Tests

`tests/test_key.lua` (host, headless), with players the spawner makes for connected clients, moved as their clients move them, plates (`zone/key`) and the suite's own `key/used` observer as an item mod: K1 an anyone-need counts a holder spawned after the lock, and not once it goes; a holder naming a key twice counts once · K2 two plates held open a live lock and a latch, one let go closes the live one alone · K3 words in the target while closed, none once open, none on a lock with a user-need · K4 a press without the key: closed, the HUD names the need by its label; a press on a lock with no user-need does nothing · K5 a carried key given opens the lock, not used up; a key the presser holds itself too · K5b two user keys given by two players, the first kept, each once · K6 a consumed key pressed with the plate empty: kept, nothing given, the HUD names the plate; pressed with two on it: used, one of two carried (`source` its entry), open; the plate held first, the key after · K17 a plate's grant consumed, `source` the plate · K18 the first of an item's two entries named, both left · K8 a hot reload of `key`'s, `key/lock`'s, `zone/key`'s and `key/lock/clip`'s server halves: every lock as it was, nothing given or used again · K9 a replicated lock syncs its three components, a map's node none · K9b a lock given a sync table later syncs too · K10 taken off, its word goes · K12 a target given later gets its words · K13 needs changed to none: open, words gone · K14 taken off a replicated lock, its sync entries go · K20 a kind alone on a node brings the lock with its defaults · K23 a named lock with no sync table keeps one record: closed with its words, open without, its key given; one after the hot reload; gone with `key/lock` and once given a sync table.

`tests/test_key_lock_client.lua` (client, headless), the record spawned as the net delivers it: KL1 a closed lock's record puts its words on the node's target · KL2 open, with a key given: the words go, `key/lock/open` and the key on the node · KL3 a node arriving after its record shows its words · KL4 closed again: the words come back, `key/lock/open` goes.
