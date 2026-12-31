## 2. hello-engine (library-v3), Part A

- [x] 2.1 Once 1.2 is in the engine build the library runs on: remove `lod/auto/fresh_slots` from `Hello-Library/assets/modules/lod/auto/client/init.lua`; its Systems row and "Fresh slots" note in `lod/auto/agent-docs/manifest.md` become one line saying core keeps every range's slot fresh. Add the same line to `lod/range/agent-docs/manifest.md`. Done 2026-12-31 on the installed dev build, which carries `core/visibility_range` and `core/world_defaults` (hello-rust2 `1edd4c76`): `lod/auto/fresh_slots` and its comment removed; the Systems row dropped and the note now one line, "Fresh slots are core's", the same line in `lod/range`
- [x] 2.2 W7 in `lod/auto/tests/test_lod_auto_visible.lua` stays, its comment naming core as what it proves. The suite header and the manifest's Tests line say so; W7 passes with no system of the mod's own (the rock covers 0.097% of the window before and after, 0% of pixels differ; no frame marked in the quiet second)

Acceptance: `lod/auto` W7 passes with core's module and no system of the mod's own. The large suite's frame budgets still hold. Validate with the engine binary, from `Hello-Library`: `hello.exe --script modules/lod/auto/tests/test_lod_auto_visible.lua --skip-update --host`, then `test_lod_auto.lua`, `test_lod_auto_large.lua`, `lod/range/tests/test_lod_range.lua`, and `collider/tests/test_mesh.lua`, `test_bb.lua`, each with `--host --headless`.

## 4. hello-engine (library-v3), Part B

- [x] 4.1 `texture/mipmaps/agent-docs/manifest.md` and `lod/auto/agent-docs/manifest.md`:
  - every windowed client world gets the mod by default, on its world entity;
  - a world opts out by removing it at boot, and why it must be at boot for `texture/mipmaps`;
  - a game's own carrier still works. Their Use sections lead with "nothing to add". Done 2026-12-31: opening paragraph, Components and Use in both, the opt-out snippet as `core/world_defaults`'s manifest gives it, that opting out takes both mods, and a carrier of one's own for a single mod or a VM the engine gives none

Acceptance: the manifests match 3.2's behaviour; no code change. Validate with `test_texture_mipmaps.lua` and `test_lod_auto.lua`, each with `--host --headless`, which still spawn their own carriers.

Validated 2026-12-31 on the installed dev build (hello-rust2 `1edd4c76`): `test_lod_auto_visible` 12/12 (windowed), `test_lod_auto` 36/36, `test_lod_auto_large` 7/7 (alone longest 19.4 ms, mean 2.47; with `texture/mipmaps` longest 29.9 ms, mean 2.11), `test_lod_range` 13/13, `collider/test_mesh` 18/18, `collider/test_bb` 16/16, `test_texture_mipmaps` 16/16; no Lua errors.
