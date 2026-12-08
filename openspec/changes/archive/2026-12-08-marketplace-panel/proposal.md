## Why

The library's marketplace panel never worked: its world server queried a database with a key no host had, against a table that didn't match. Players should be able to browse the mods that exist in public repositories from the sidebar.

## What Changes

- **`sidebar/marketplace`, rebuilt to the mod standard** as one client-only file:
  - the panel on the local player;
  - keyword pills;
  - a page of mods with "Load more";
  - a mod's manifest inside the panel, with a Back row;
  - errors shown as text.
- **It reads the Hello Site's public marketplace routes through `core/http`.** It holds no key, has no server half and syncs nothing. Every address is built from the Site's base address and the panel's own typed values, percent-encoded.
- **The button takes order 4**, right after GitHub. Collaborators moves to 5, Menu to 6 and People to 7.
- **`player/client`** adds `sidebar/marketplace` beside `sidebar` and removes it with the others.
- **A headless suite** answers the Site itself.

## Capabilities

### New Capabilities

- `marketplace-panel`: the panel's components, what it asks and when, and what it shows.

## Impact

- **Approved names:** `sidebar/marketplace { url, width, page_size }`, `/state { open, keyword, detail }`, `/button`, `/view { mods, has_more, offset, error }`, `/row { index, kind }`, `/pill { keyword }`, and the answers `/page`, `/record` and `/keywords`.
- **The Site's address** is a declared default on the carrier, the production address, which a world or suite overrides through carrier defaults.
- **Keyword pills** are the Site's top 12 keywords plus "all".
- **Order:** it lands after the Site's routes are deployed; until then the panel shows the Site's error.
