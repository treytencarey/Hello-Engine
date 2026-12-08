---
depends_on: [sidebar, sidebar/panel, ui/style, core/http]
conflicts_with: []
exposes: [sidebar/marketplace, sidebar/marketplace/state, sidebar/marketplace/button, sidebar/marketplace/view, sidebar/marketplace/detail, sidebar/marketplace/row, sidebar/marketplace/page, sidebar/marketplace/record]
keywords: [mod store, browse mods, find mods, search mods, mod catalogue, public mods, mod listing]
---

# sidebar/marketplace

A sidebar panel, "Marketplace", for browsing the mods that exist in public repositories, as the Hello Site lists them. It has a search field, shows the mods a page at a time, and asks for the next page as the list scrolls near its end. A mod's manifest opens in a panel of its own beside the list. It reads the Site's public routes through `core/http` on the carrier. It holds no key, has no server half and syncs nothing.

## Components

- `sidebar/marketplace = { url, width, page_size }` on the local player, beside `sidebar`. `player/client` adds and removes it. Declared defaults:
  - `url = "https://helloengine.dev/api/marketplace"`, the Site's marketplace routes. A world or suite points it elsewhere by giving `url` at spawn or by carrier defaults.
  - `width = 320`, the list panel's width in pixels.
  - `page_size = 20`, how many mods each page asks for (the Site caps it at 50).
- `sidebar/marketplace/state = { open, search, typing, detail }` on the carrier. This mod adds it when the carrier arrives, if the carrier has none. A reload keeps it.
  - `open`: whether the panel is open.
  - `search`: the text the last Enter kept, at most 64 bytes and trimmed; absent for all mods.
  - `typing`: true while the search field is open.
  - `detail = { repo, module_root, slug }`: the mod whose panel is open; absent for none.
  - Closing the panel resets the state to `{ open = false }`, so the panel opens again on all mods with no mod open. The state goes with the carrier, and with `sidebar`, as a part of that name.
- `sidebar/marketplace/button`: marks this mod's `sidebar/button` (`icon = "icons/marketplace.png"`, `title = "Marketplace"`, `order = 4`, right after GitHub), in the bar.
- `sidebar/marketplace/view = { mods, has_more, offset, error }` on the list panel. The list panel is a `sidebar/panel` (`width` from the carrier, `title = "Marketplace"`) in the container, and is there only while the panel is open.
  - `mods = { { repo, module_root, slug, summary } }`: the mods held so far, in the Site's order.
  - `has_more`: whether the Site holds more.
  - `offset`: the offset of the last page asked for.
  - `error`: what went wrong with the last page, absent when nothing did.
- `sidebar/marketplace/detail = { repo, module_root, slug }` on the mod's panel. The mod's panel is a `sidebar/panel` (`width = 360`, `title` = the mod's slug) in the container, beside the list. It is there while `state.detail` names a mod and the list is open. Only one is open at a time: choosing another mod despawns it and spawns a new one, whose scroll starts at the top.
- `sidebar/marketplace/row = { index, kind }`: a row in a panel's scroll area. `kind` is `search`, `mod` or `note`.
  - In the list, row 1 is the search field. It reads "Search: all mods" or "Search: <search>", and "Search: <text>_" in the accent colour while typing. A row per mod follows (mod `n` is row `n + 1`), then a note ("Loading...", "No mods found." or the error) where one applies.
  - Every mod is its own row. Where two rows share a name, each shows its `module_root`.
  - The open mod's row carries `sidebar/button/open = { order }`, which the sidebar draws `icon_active`. It keeps its `order` when the rows are spawned again.
  - In the mod's panel, row 1 is a note holding the record: its name, its repository and module folder, its keywords and its manifest text.
- The answers, on the carrier, each written by `core/http` for an entry of the same name in the carrier's `core/http`: `sidebar/marketplace/page` and `sidebar/marketplace/record`. Each is `{ status, body, error }`, `body` the Site's JSON.
- `core/http` on the carrier. This mod adds it when it has none, and writes only its own two entries in it.

## Systems

| Schedule | Set | Purpose |
|----------|-------|---------|
| First | `sidebar/marketplace/init` | Give a new carrier its state, if it has none, and give it a new one if `sidebar` going took it |
| First | `sidebar/marketplace/removed` | When `sidebar/marketplace` is taken off an entity that stays, take its two entries out of `core/http`, and `core/http` with them when nothing else is left in it |
| Update | `sidebar/marketplace/add_button` | On a new bar or a new local carrier, spawn the button in the bar, if there is none. A run condition over those edges skips it otherwise |
| Update | `sidebar/marketplace/restore` | When the sidebar has made a new button an icon, open it if the state says the panel was open |
| Update | `sidebar/marketplace/open` | When the button is opened, spawn the list panel in the container and save it open. On a state or view edge, keep the mod's panel to `state.detail`: spawn it, replace it, or despawn it |
| Update | `sidebar/marketplace/close` | When a button still here is closed, despawn the list panel and save it closed. When a mod's row still here loses `sidebar/button/open` (Escape, or the sidebar closing), clear `state.detail` |
| Update | `sidebar/marketplace/ask` | While the search field is open, type into it: Enter keeps the text as `search` and starts the list again from offset 0 when it changed; Escape closes the field. Once the current page has answered with more to come and the list is laid out, ask for the next page when the list is within 128 px of its end or shorter than its panel. Keep the carrier's `core/http` entries to the addresses the panel wants: the view's page while it is open, and `/mod` while a mod is open. An entry the panel no longer wants is taken out, and the new one written once its answer has gone. Closed, every entry goes. Open with no view (a reload rebuilding it), nothing changes |
| Update | `sidebar/marketplace/receive` | When the page answers the address the view asks for, keep the mods before its offset and add its mods, with `has_more`, or its error |
| Update | `sidebar/marketplace/render` | On a change to the view, the state or an answer, or a new scroll area, spawn the rows of both panels again; title them |

## Use

```lua
-- the player's client half, for its local player
commands:entity(player):insert_if_new({ sidebar = {}, ["sidebar/marketplace"] = {} })

-- a world or suite that reads another Site
commands:spawn({ ..., ["sidebar/marketplace"] = { url = "http://localhost:4321/api/marketplace" } })
```

The addresses it asks, built only from `url` and typed values, each value percent-encoded:

```
<url>/mods?q=<search>&offset=<integer>&limit=<page_size>     (no q for all mods)
<url>/mod?repo=<repo>&module_root=<module_root>&slug=<slug>   (from a listed row)
```

## Notes

- Nothing crosses the network. The panel is a root `init.lua`, its components are sub-components no server half declares, and the Site's routes are public: no key, header or token is in any entry.
- **Search.** A click on the search field opens it, as git/panel's Folder field opens. A key typed adds its character (the space bar included), up to 64 bytes, and Backspace takes the last character whole. The text being typed lives on the field's own text, which a rebuild reads back, so `state.search` changes only on Enter. Enter on unchanged text asks nothing. The panel shows only in the open sidebar, which holds UI input, so game keys don't fire while it is typed into. The sidebar's own Escape still fires, so Escape while typing also closes the newest open thing.
- **A mod's panel.** A click on a mod's row opens its panel. A click on another row replaces it, and a click on the open row closes it. Its row carries `sidebar/button/open` with an `order` above the open ones', so the sidebar's Escape closes the mod's panel before the list, and closing the sidebar closes both. Closing the mod's panel asks nothing again, and the list stays as it was.
- **Infinite scroll.** Where the list ends is its layout, so a VM with no window (a headless one) never asks past the first page. The rows are spawned again on each change, and their text is measured a frame after they are first laid out. The next page waits until the last mod's row and its text have their size, so a list measured before its text is never taken for a short one. Each page is asked once.
- **A reload** takes the button, both panels and their rows, and leaves the state, the entries and their answers. The new list panel opens by the path a click takes and shows the standing answers, asking nothing again. The mod's panel comes back from `state.detail`, its row marked again. A list grown by scrolling comes back as its first page, which is asked again. A mod whose row is not in that first page keeps its panel, but no row holds `sidebar/button/open` for it, so Escape skips it; it closes with the list.
- `core/http` asks an entry once. A new search, page or record takes the old entry out and writes the new one the next frame, after `core/http` has cleared the old answer. An answer still in flight when its entry is replaced can land as the new entry's answer: `core/http` has no request id.
- Errors show as text: the Site's own `error`, else the request's, else `HTTP <status>`.
- Suites:
  - `test_marketplace.lua`, headless. The suite answers for the Site through `core/http`'s seam: it marks each entry sent between `core/http/clear` and `core/http/send`, and answers it with an `HttpResponse`. It types as Bevy's `KeyboardInput` and presses Escape through `input`.
  - `test_marketplace_scroll.lua`, windowed: the list's layout, scrolled with Bevy's `Pointer<Scroll>`.
