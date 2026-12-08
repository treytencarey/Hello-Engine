## Why

The first live look at `sidebar/marketplace` found three problems: a mod opened inside the list panel at the list's scroll position (the bottom); paging needed a "Load more" row; and the keyword pills showed only VR keywords, because manifest keywords are free-form and mostly used once.

## What Changes

- **A search box replaces the keyword pills.** The panel asks `/mods?q=<text>`. The pills, `sidebar/marketplace/pill` and the `sidebar/marketplace/keywords` answer go.
- **A mod opens in its own panel:** new `sidebar/marketplace/detail = { repo, module_root, slug }`, a `sidebar/panel` beside the list, starting at the top. One at a time: another row replaces it, and the open row closes it. The `back` and `more` row kinds go.
- **`sidebar`'s Escape and hide close any entity carrying `sidebar/button/open`**, no longer requiring `sidebar/button`. The open mod's row carries it, so Escape closes the mod's panel first, then the marketplace. Every existing panel's button already has both, so nothing else changes.
- **Infinite scroll replaces "Load more":** the next page is asked when the list is within 128 px of its end, or shorter than the panel, once per page after the current page answered with `has_more`.

## Impact

- Lands after the Site's `/mods` accepts `q`.
- `sidebar`'s manifest and `test_sidebar` gain the Escape rule and a case for it.
