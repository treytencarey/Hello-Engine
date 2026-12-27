Implements hello-plans:key-clip-on-clients

## Why

`key/lock/clip` gives a clip's animation root its `animation/clip` on the server only. `animation/clip`'s client half copies the server's record (name, speed, time) only onto a node that already holds `animation/clip`, so a client's copy of a root the lock gave a clip never plays it: the door swings on the server and stands still on screen, its collider in the way. Found on screen in Backrooms' Level 0 (a key door). The library's K21 is headless and server-side, so it passed. The measurement and the choice are in the master.

## What Changes

- `key/lock/clip`: the readying (target, root, the clip given and taken back) moves to the shared half, on both sides; the server alone writes the speed, which `animation/clip`'s record carries to clients.

## Capabilities

Specs stay in the store: hello-plans:key-clip-on-clients (`key-reactions`).

## Impact

`Hello-Library/assets/modules/key/lock/clip/{shared,server}/init.lua`, `key/lock/clip/agent-docs/manifest.md`, a client-side case in `key/tests/`. `key/lock`, `zone/key` and `animation/clip` unchanged. Backrooms rechecks on screen after.
