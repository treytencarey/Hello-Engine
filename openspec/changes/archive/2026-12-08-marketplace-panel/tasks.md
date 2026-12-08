## 1. The panel

- [x] 1.1 `Hello-Library/assets/modules/sidebar/marketplace/init.lua`, client-only, in the sidebar panel form of `sidebar/file_browser/client/init.lua` (sets `…/init`, `/add_button`, `/restore`, `/open`, `/close`, `/ask`, `/render`), with exactly these names:
  - `sidebar/marketplace { url, width, page_size }`, the carrier on the local player; declared defaults `url` = the Hello Site's production `…/api/marketplace`, `width = 320`, `page_size = 20`;
  - `sidebar/marketplace/state { open, keyword, detail }` on the carrier;
  - `sidebar/marketplace/button` with `sidebar/button { icon = "icons/marketplace.png", title = "Marketplace", order = 4 }`;
  - `sidebar/marketplace/view { mods, has_more, offset, error }` on the open panel;
  - `sidebar/marketplace/row { index, kind }`, `kind` one of `mod`, `more`, `note`, `back`;
  - `sidebar/marketplace/pill { keyword }`;
  - `core/http` answers `sidebar/marketplace/page`, `sidebar/marketplace/record`, `sidebar/marketplace/keywords`.
  Keyword pills are the Site's `/keywords` answer plus "all"; "Load more" appends the next page; a row opens the mod's manifest inside the panel with a Back row; errors show as text. Every address is built from the carrier's `url` and typed values only (`keyword` from the answered list, integer `offset`/`limit`, `repo`/`module_root`/`slug` from a listed row), each percent-encoded. Every mod is its own row; where two rows share a name, each shows its `module_root`. No server half, nothing synced, no key.
- [x] 1.2 Its `agent-docs/manifest.md`.

## 2. Button order and the player

- [x] 2.1 `git/collaborators` moves to order 5, `sidebar/menu` to 6, `sidebar/people` to 7, with their manifests.
- [x] 2.2 `player/client` adds `sidebar/marketplace` beside `sidebar` and removes it with the others.

## 3. Suite

- [x] 3.1 `sidebar/marketplace/tests/test_marketplace.lua`, headless, the Site answered by the suite, one mutation per case proving it can fail:
  - M1 opening asks `/keywords` and page 0 once;
  - M2 a pill asks its keyword from offset 0;
  - M3 "Load more" appends;
  - M4 a row opens the record, and Back returns to the same page and keyword;
  - M5 an error shows its text;
  - M6 a reload keeps the panel and asks nothing twice;
  - M7 every address is built only from typed values, percent-encoded;
  - M7a two rows with one name in two module folders both show, each with its folder, and each opens its own record;
  - M8 nothing is synced and no component holds a key.
  Run from the engine source tree: `scripts/run-lua-module-tests.ps1 -Filter test_marketplace -AssetsDir <this checkout>/Hello-Library/assets`.

Acceptance: M1-M8 green, each mutation failing its case. Lands after the Site's routes are deployed.
