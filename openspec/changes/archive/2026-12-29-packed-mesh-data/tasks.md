## 1. lod/auto

- [x] 1.1 Read packed: each attribute and the indices alone in their run, then unpack a slice each unit into flat lists (`Hello-Library/assets/modules/lod/auto/client/init.lua`, the read phase; design, decision 1).
- [x] 1.2 Build packed: pack a slice of each level's vertices each unit, join once, insert alone in its run; indices as `U32` (same file, the build phase; design, decision 2).
- [x] 1.3 The look counts triangles from the index string's length (same file, the look walk; design, decision 3).
- [x] 1.4 Suites and manifest: `tests/test_lod_auto.lua` reads levels in the packed form; `tests/test_lod_auto_large.lua` A17 and A18 stay under 33 ms longest; `agent-docs/manifest.md` Cost and Garbage restated. (Done on hello-rust2 `70d5be04`, `target/iter/hello.exe`: A17 17.5 ms longest, 2.0 ms mean; A18 16.4 ms, 1.5 ms; with tables 15.6 and 17.9 ms, 2.3 and 1.5 ms. Meshes are read through `get`, so the `read` bookkeeping for the mod's own change marks went. `test_lod_auto` 36/36: A11 now waits for the flat grid, whose turn came after the props one run in two; new A1 every attribute for every vertex a level names, A12 an 800-triangle grid on 16-bit indices, A16 no triangle of no area; 10 mutations of the packed paths all red.)

## 2. avatar/ragdoll

- [x] 2.1 Unpack positions, joint indices and weights at the boundary; read through `get`, not `get_mut` (`Hello-Library/assets/modules/avatar/ragdoll/client/init.lua`, `plan_for`; design, decision 4).
- [x] 2.2 Suites and manifest: `tests/test_ragdoll_any.lua` and the rest pass; `agent-docs/manifest.md` names the form.

## 3. Measure

- [x] 3.1 Repeat the Backrooms prologue measurement with `lod/auto` alone and with `texture/mipmaps`; write the longest frame and the count over 33 ms here. Done 2026-12-29 on the installed dev build (`v0.8.0-dev`, release profile, hello-rust2 `ceb42f07`, which holds `70d5be04`), the method and probe of the 2026-12-29 measurement (Backrooms `core-v3-prologue` `e32be4b`, headless, 150 s), no other hello running for lod and both: none 239 fps, 18 over 33 ms, longest 134 ms (other hello processes were still ending as it began); lod 162 fps, 16 over 33 ms (4 over 50), longest 123 ms, done 41 s, its own Lua 2.6 ms watching and 1.8 ms working a frame on average; both 119 fps, 54 over 33 ms (22 over 50, 2 over 100), longest 132 ms, mipmaps done 115 s and lod 124 s. The baseline (installed release build, table code): none 296 fps, 6, 116 ms; lod 163 fps, 14, 74 ms, done 39 s; both 127 fps, 42 (17 over 50, 1 over 100), 120 ms, done 89 and 115 s. Packed data leaves the prologue about where tables had it: lod alone the same in frame rate and frames over 33 ms, its longest frame 49 ms longer; both somewhat worse (12 more over 33 ms, mipmaps done 26 s later). An earlier run on `target/iter/hello.exe` (opt-level 1) and one on a loaded machine are not counted.

## 4. animation/clip

- [x] 4.1 A clip's length is a method on that engine build, whose `get` answers an `AnimationClip` in place: `asset.duration` becomes `asset:duration()` (`Hello-Library/assets/modules/animation/clip/shared/init.lua:254`, `apply`). Without it seeks and backward plays go wrong; with it `test_clip`, `test_clip_node`, `test_clip_server` and `test_clip_windowed` pass (tried on hello-rust2 `70d5be04`, 2026-12-29).

Acceptance: every `lod`, `avatar/ragdoll` and `animation/clip` suite passes on the engine build with packed mesh data, with no Lua errors. Validate with the engine repository's `scripts/run-lua-module-tests.ps1 -NoBuild -Exe <the engine build> -LibraryRoot <this checkout's Hello-Library> -Filter 'modules.lod|ragdoll|animation.clip'`.
