## 1. key/lock/clip

- [x] 1.1 A client-side case first, red now: a scene node with `key/lock` + `key/lock/clip` and a root with no authored clip; the lock opened on the server. The client's copy of the root holds `animation/clip` listing the clip, at the server's speed; a late joiner's copy too. Use a host and a client, or a client-side suite fed the server's records, as `animation/clip/tests/test_clip_node.lua` is.
- [x] 1.2 `key/lock/clip/{shared,server}/init.lua`: the readying (target, root, give, re-give, take back) in the shared half, on both sides; a client gives at `-speed`; the server alone writes the speed. Header comments and `key/lock/clip/agent-docs/manifest.md` (Systems, Notes, "every client plays it").
- [x] 1.3 Cases: the client case green, and red with the readying on the server only. K19, K19b, K20, K21, K21b and K8 in `key/tests/test_key.lua` still green; `animation/clip`'s suites still green.

Test command, from `Hello-Library/assets`: `hello --script modules/key/tests/test_key.lua --host --headless`, plus the client case's command (or `E:/Hello-Rust2/core-v3/scripts/run-lua-module-tests.ps1 -Filter key`).

Acceptance: the hello-plans:key-clip-on-clients `key-reactions` scenarios pass, with no Lua error in the log.
