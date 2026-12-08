## 1. Sidebar

- [x] 1.1 `sidebar`: Escape (`sidebar/toggle`) and `sidebar/hide` match any entity with `sidebar/button/open`; its manifest says so; a `test_sidebar` case where an entity without `sidebar/button` is closed by Escape, with one mutation.

## 2. Panel

- [x] 2.1 Search box in place of the pills; `/mods?q=`; drop `sidebar/marketplace/pill`, the `/keywords` ask and answer, and `state.keyword` in favour of the typed search.
- [x] 2.2 `sidebar/marketplace/detail` panel, one at a time, the row carrying `sidebar/button/open` while it is open; drop the `back` and `more` row kinds.
- [x] 2.3 Infinite scroll as in design.md.
- [x] 2.4 The manifest: the names gone and added, the Escape behaviour.

## 3. Suites

- [x] 3.1 `test_marketplace.lua`, headless, one mutation per changed case:
  - M2 a search asks `q` from offset 0, once per change;
  - M4 closing the detail asks nothing again and keeps the list;
  - M7a two rows sharing a slug open their own `module_root` records;
  - D1 the row carries `sidebar/button/open` while its detail is open, and Escape closes the detail first, then the panel;
  - the other cases kept.
- [x] 3.2 `test_marketplace_scroll.lua`, windowed: M3 scrolling near the end asks the next page once; the mutation drops the near-end check.
  Run from the engine source tree: `scripts/run-lua-module-tests.ps1 -Filter <suite> -AssetsDir <this checkout>/Hello-Library/assets`; `test_sidebar` the same way.

Acceptance: all cases green, each mutation failing its case.
