## 1. The mods

Every mod with `agent-docs/manifest.md` and suites under `tests/`, a hot-reload case in each, every case mutation-checked.

- [x] 1.1 `pass_through`: the collision group on both sides; suite (two bodies pass, both still meet the floor)
- [x] 1.2 `zone`: shapes, `sight`, `zone/inside`, `zone/entered` and `zone/left`, a player spawned inside, a player despawned; suite
- [x] 1.3 `zone/pass_through`: `pass_through` while inside, off once outside every such zone; suite
- [x] 1.4 `stats`, `stats/health`, `stats/stamina`: entries, rates, change requests, the owner's prediction; a suite with a stat of the suite's own beside them; a still stat leaves `stats/now` unchanged
- [x] 1.5 `avatar/look`, `facing/look`: the chain turned on every screen, the body turned past the limit; a case with no first-person camera
- [x] 1.6 `hide_head`: the head hidden on its owner's screen only; suite
- [x] 1.7 `voice`: server and client suites (a shared channel far apart, different channels, two writers, none)
- [x] 1.8 `key`, `key/lock`, `zone/key`: holders and keys below a player; anyone-needs by query (a holder spawned after the lock, one taken away); user-needs given on a press into `key/lock/given`, before or after the anyone-needs are met; `hold` live and latch; `consume` with `key/used`; the `locked` entry for locks with no user-need; the HUD's words on a refused press
- [x] 1.9 The library's mod index and README list the new mods

Acceptance: walking in and out of a zone, a two-plate lock open only while both are held, a key brought and used up (before the plates and after), voice on a shared channel at full volume, a game's own stat, and a head turned with no first-person camera, each in its suite. Validate from `Hello-Library/assets`, for each suite: `hello --script modules/<mod>/tests/<suite>.lua --host --headless` (client suites without `--host`).
