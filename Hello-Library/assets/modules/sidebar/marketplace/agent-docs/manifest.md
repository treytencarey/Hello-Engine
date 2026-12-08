---
depends_on: [sidebar, sidebar/panel, ui/style, core/http]
conflicts_with: []
exposes: [sidebar/marketplace, sidebar/marketplace/state, sidebar/marketplace/button, sidebar/marketplace/view, sidebar/marketplace/row, sidebar/marketplace/pill, sidebar/marketplace/page, sidebar/marketplace/record, sidebar/marketplace/keywords]
keywords: [mod store, browse mods, find mods, mod catalogue, public mods, mod listing]
---

# sidebar/marketplace

A sidebar panel, "Marketplace", for browsing the mods that exist in public repositories, as the Hello Site lists them. It shows keyword pills, a page of mods at a time with "Load more", and a mod's manifest inside the panel with a Back row. It reads the Site's public routes through `core/http` on the carrier. It holds no key, has no server half and syncs nothing.

## Components

- `sidebar/marketplace = { url, width, page_size }` on the local player, beside `sidebar`. `player/client` adds and removes it. Declared defaults:
  - `url = "https://helloengine.dev/api/marketplace"`, the Site's marketplace routes. A world or suite points it elsewhere by giving `url` at spawn or by carrier defaults.
  - `width = 320`, the panel's width in pixels.
  - `page_size = 20`, how many mods each page asks for (the Site caps it at 50).
- `sidebar/marketplace/state = { open, keyword, detail }` on the carrier. This mod adds it when the carrier arrives, if the carrier has none. A reload keeps it.
  - `open`: whether the panel is open.
  - `keyword`: the chosen pill's keyword, absent for "all".
  - `detail = { repo, module_root, slug }`: the mod whose manifest is shown, absent for the list.
  - Closing the panel resets it to `{ open = false }`, so the panel opens again on "all" and the list. It goes with the carrier, and with `sidebar`, as a part of that name.
- `sidebar/marketplace/button`: marks this mod's `sidebar/button` (`icon = "icons/marketplace.png"`, `title = "Marketplace"`, `order = 4`, right after GitHub), in the bar.
- `sidebar/marketplace/view = { mods, has_more, offset, error }` on the panel, a `sidebar/panel` (`width` from the carrier, `title = "Marketplace"`) in the container, there only while the panel is open.
  - `mods = { { repo, module_root, slug, summary } }`: the mods held so far, in the Site's order.
  - `has_more`: whether the Site holds more.
  - `offset`: the offset of the last page asked for.
  - `error`: what went wrong with the last page, absent when nothing did.
- `sidebar/marketplace/row = { index, kind }`: a row in the panel's scroll area. `kind` is `mod`, `more`, `note` or `back`.
  - In the list: row 1 is a note holding the pills, then a row per mod (mod `n` is row `n + 1`), then a note ("Loading...", "No mods found." or the error) and "Load more..." where they apply.
  - In a mod's detail: row 1 is Back, and row 2 is a note holding the record: its name, its repository and module folder, its keywords and its manifest text.
  - Every mod is its own row. Where two rows share a name, each shows its `module_root`.
- `sidebar/marketplace/pill = { keyword }`: a pill in the list's first row. "all" has no `keyword`; the others are the Site's `/keywords` answer, its 12 most common. The chosen one is drawn `icon_active`.
- The answers, on the carrier, each written by `core/http` for an entry of the same name in the carrier's `core/http`: `sidebar/marketplace/keywords`, `sidebar/marketplace/page` and `sidebar/marketplace/record`. Each is `{ status, body, error }`, `body` the Site's JSON.
- `core/http` on the carrier. This mod adds it when it has none, and writes only its own three entries in it.

## Systems

| Schedule | Set | Purpose |
|----------|-------|---------|
| First | `sidebar/marketplace/init` | Give a new carrier its state, if it has none, and give it a new one if `sidebar` going took it |
| First | `sidebar/marketplace/removed` | When `sidebar/marketplace` is taken off an entity that stays, take its three entries out of `core/http`, and `core/http` with them when nothing else is left in it |
| Update | `sidebar/marketplace/add_button` | On a new bar or a new local carrier, spawn the button in the bar, if there is none. A run condition over those edges skips it otherwise |
| Update | `sidebar/marketplace/restore` | When the sidebar has made a new button an icon, open it if the state says the panel was open |
| Update | `sidebar/marketplace/open` | When the button is opened, spawn the panel in the container and save it open |
| Update | `sidebar/marketplace/close` | When a button still here is closed, despawn the panel and save it closed |
| Update | `sidebar/marketplace/ask` | Keep the carrier's `core/http` entries to the addresses the panel wants: `/keywords` and the view's page while it is open, and `/mod` while a mod is shown. An entry the panel no longer wants is taken out, and the new one written once its answer has gone. Closed, every entry goes. Open with no view (a reload rebuilding it), nothing changes |
| Update | `sidebar/marketplace/receive` | When the page answers the address the view asks for, keep the mods before its offset and add its mods, with `has_more`, or its error |
| Update | `sidebar/marketplace/render` | On a change to the view, the state or an answer, or a new scroll area, spawn the rows and pills again; title the panel |

## Use

```lua
-- the player's client half, for its local player
commands:entity(player):insert_if_new({ sidebar = {}, ["sidebar/marketplace"] = {} })

-- a world or suite that reads another Site
commands:spawn({ ..., ["sidebar/marketplace"] = { url = "http://localhost:4321/api/marketplace" } })
```

The addresses it asks, built only from `url` and typed values, each value percent-encoded:

```
<url>/keywords
<url>/mods?keyword=<a keyword from /keywords>&offset=<integer>&limit=<page_size>   (no keyword for "all")
<url>/mod?repo=<repo>&module_root=<module_root>&slug=<slug>                       (from a listed row)
```

## Notes

- Nothing crosses the network. The panel is a root `init.lua`, its components are sub-components no server half declares, and the Site's routes are public: no key, header or token is in any entry.
- The asks stand on the carrier while the panel is open. A reload takes the button, the panel and its rows, and leaves the state, the entries and their answers. The new panel opens by the path a click takes and shows the standing answers, asking nothing again. A list grown by "Load more" comes back as its first page, which is asked again.
- Back returns to the list the view still holds, on the same keyword. The page's entry stood while the record was shown, so nothing is asked.
- `core/http` asks an entry once. A new keyword, page or record takes the old entry out and writes the new one the next frame, after `core/http` has cleared the old answer. An answer still in flight when its entry is replaced can land as the new entry's answer: `core/http` has no request id.
- Errors show as text: the Site's own `error`, else the request's, else `HTTP <status>`.
- Suite: `test_marketplace.lua`, headless. The suite answers for the Site through `core/http`'s seam: it marks each entry sent between `core/http/clear` and `core/http/send`, and answers it with an `HttpResponse`.
