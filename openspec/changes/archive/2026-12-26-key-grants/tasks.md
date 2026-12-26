## 1. key

- [x] 1.1 `key/shared/init.lua`: header for `key = { [<source>] = { names } }`; default `key = {}`. `key/server/init.lua`: sync unchanged (check the header). Manifest: Components and the source rule (each source its own entry, `entry():or_default():and_modify`).

## 2. key/lock

- [x] 2.1 `key/lock/server/init.lua`: a `names(h)` helper giving the union of a holder's entries; `counted` and the press read it; on a consumed need, `key/used` carries `source`, the first entry of that holder naming it. Header and manifest (event shape).
- [x] 2.2 `key/lock` as a base: confirm a child with `base = "key/lock"` originates it with its defaults, and that the lock's systems keep running for a node carrying the child (test 5.5).

## 3. zone/key

- [x] 3.1 `zone/key/server/init.lua` rewritten: on `zone/entered`/`zone/left` (or `zone/inside` changed) each player inside not in `zone/key/spent` holds `key["zone/key/<zone>"] = { name }`, each other player holding that entry loses it; on `zone/key` added, changed or removed, or its zone gone, the same reconciliation; `zone/key/spent` drops players no longer inside. Observer on `key/used` with `source == "zone/key/<zone>"`: the player joins `zone/key/spent`, its entry goes.
- [x] 3.2 `zone/key/shared/init.lua` (new, or the defaults in server): `zone/key = { name }`, `min` gone. Manifest: Components (`zone/key/spent`), Systems, the plate-for-two recipe (`n = 2` on the lock).

## 4. key/lock/clip

- [x] 4.1 `key/lock/clip/{shared,server}/init.lua`: `{ clip, target = "", speed = 1 }`, `base = "key/lock"`. Finds the target by `Name` under the lock's root (or the lock's node), its animation root (the node at or above with an AnimationPlayer); with no `animation/clip` there, inserts `animation/clip = { clips = { [clip] = 1 }, speed = 0 }` and `key/lock/clip/gave` (marker naming the lock); writes `animation/clip.speed = ±speed` on `key/lock/open` added and removed, and at readiness from the current state. Waits for a late AnimationPlayer. Taken off: what it gave goes.
- [x] 4.2 `key/lock/clip/agent-docs/manifest.md` (depends_on `[key/lock, animation/clip]`).

## 5. Tests (`key/tests/test_key.lua`, extended; each new case mutation-checked)

- [x] 5.1 Two sources on one holder: union counted once; one entry removed leaves the other's name.
- [x] 5.2 A two-player plate by grants: the lock with `n = 2` opens with both inside, closes (live) as one leaves; the plate node has no `key`.
- [x] 5.3 A consumed grant: given, the entry gone while inside, granted again after leaving and coming back; `key/used.source` names the zone.
- [x] 5.4 An item's entry consumed: `key/used.source` names the item's entry, the entry untouched by the lock.
- [x] 5.5 `key/lock/clip`: speed forward on open, backward on close, latched stays forward; a root with its own `animation/clip` left alone; taken off, what it gave goes; a reload keeps it.

Test command, from `Hello-Library/assets`: `hello --script modules/key/tests/test_key.lua --host --headless` (or `E:/Hello-Rust2/core-v3/scripts/run-lua-module-tests.ps1 -Filter key`).

Acceptance: the hello-plans:key-grants `key` and `key-reactions` scenarios pass headless, with no Lua error in the log.
