Implements hello-plans:game-mods-1

## Why

Games on Hello keep writing the same gameplay mods: stats, a player's head turning where it looks, hiding a first-person player's own head, players walking through each other in safe areas, voice by distance, areas that know who stands in them, and puzzle locks. The library has none of them, so each game writes its own and they drift.

## What Changes

New library mods:

- `zone`: a base for volumes (box, sphere, cone; optionally only what it can see from its node) that keeps who is inside (`zone/inside`) and says who came and went (`zone/entered`, `zone/left`). Each kind of zone is a sub-mod, `zone/<name>`, so a game adds its own kinds.
- `pass_through` (bodies that pass through each other and still meet the world) and `zone/pass_through` (the players in it get `pass_through`).
- `key`, `key/lock`, `zone/key`: keys as names on any holder (a player, an item it carries, a source in the world), and locks that find the keys they need themselves: by query anywhere in the world, or on the player who presses the lock and what it carries, given as it presses and used up or kept. Each need is "at least n holders of a name", all at once; a lock opens live or latched. A pressure plate is a `zone/key` that holds its key while enough players stand on it.
- `stats`, `stats/health`, `stats/stamina`: a stats base that names no stat, so a game registers its own as sub-mods; health and stamina as the common ones. The server holds them and the owner predicts its own; a UI reacts when `stats/now` changes, which it does only when a value does.
- `avatar/look` and `facing/look`: where a player looks, turning its neck and head down a chain of joints set per character, on every screen; past its limit the body turns. Any rig; no first-person camera needed. It joins the `avatar` family, which already poses a body's arms and fingers.
- `hide_head`: a player's own head hidden from its own first-person eye, on its own screen only.
- `voice`: who hears each speaker (`voip/listeners`) and how loud in each ear (`voip/volume`): by distance and side, or at full volume between players sharing a channel (`voice/channels`, one entry per writing mod: a radio, a party, an intercom).

Not changed: every existing library mod. `camera/look` (how a world is rendered) is unrelated to `avatar/look`; `avatar` itself is unchanged, and `avatar/look` needs no `avatar` component.

## Impact

New mods only, each with a manifest and suites. A game that already has a mod of one of these names keeps its own: a project's mod shadows the library's.
