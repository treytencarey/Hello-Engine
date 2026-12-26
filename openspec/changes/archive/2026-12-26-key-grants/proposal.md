Implements hello-plans:key-grants

## Why

`key` is one list of names per holder, so a zone cannot give its key to the players standing in it, and two sources on one holder erase each other; and nothing reacts to `key/lock/open`, so every game writes its own door. The owner chose (2026-12-26) keys held by source, granted and taken away by what gives them, used up by their source, and reactions as kinds of `key/lock`. The why, the alternatives and the contracts are in the master.

## What Changes

- **BREAKING** `key = { [<source>] = { "<name>", ... } }`: one entry per source; a holder holds the union.
- `key/lock` reads the union, and `key/used` carries the entry's `source`; it never changes an entry.
- `zone/key = { name }` grants `key["zone/key/<zone>"]` to each player inside and takes it back; a consumed grant is spent until that player leaves (`zone/key/spent`). `min` and the node's own key go.
- New `key/lock/clip = { clip, target, speed }`, a kind of `key/lock`: the clip plays forward while the lock is open, backward while closed.

## Capabilities

Specs stay in the store: hello-plans:key-grants (`key`, `key-reactions`).

## Impact

`Hello-Library/assets/modules/key/` (shared, server, manifest, `tests/test_key.lua`), `key/lock/` (shared, server, manifest), `zone/key/` (shared, server, manifest), new `key/lock/clip/`. Readers outside the library: Backrooms' `item/key` (uncommitted, changed in its own session after this lands).
