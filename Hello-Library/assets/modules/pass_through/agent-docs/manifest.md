---
depends_on: []
conflicts_with: []
exposes: [pass_through]
keywords: [walk through players, ghost players, no player collision, shared spawn, safe area, collision groups]
---

# pass_through

Bodies that walk through each other. A body carrying `pass_through` passes through every other body carrying it, and still meets the map and every body without it: players sharing one spawn point, or standing in a safe area (`zone/pass_through`).

It puts the body in Rapier collision group 31 alone and leaves group 31 out of its filters. A pair is filtered when either body's memberships miss the other's filters, so two such bodies never meet; a body with Rapier's default groups (every group) is in 31's filters and accepts 31, so it meets them, and so does a body in any other group (a limb of `avatar/ragdoll`, in 32), as group 31 is all `pass_through` leaves out.

## Components

- `pass_through = {}`: on a body, written by the server (`zone/pass_through` puts it on the players in a safe area; any mod may give it and take it off) and synced to every client (`server/init.lua`). Every client's copy of every body needs it, not only the owner's body, which its client simulates.
- It writes `CollisionGroups3d` on that body, on both sides (`shared/`): added, `memberships` becomes group 31 alone and `filters` the body's own without 31 (Rapier's default, every group, for a body with none); taken off an entity that stays, `memberships` is every group again and `filters` takes 31 back. The rest of the filters stay as another mod left them: `avatar/ragdoll` leaves its group out of a limp character's filters and puts it back, and a body that meets nothing (a fall's empty filters) meets nothing still. bevy_rapier ignores the removal of collision groups, so the groups are written, not the component removed.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| Update (both) | `pass_through/groups` | On `pass_through` added: memberships group 31, filters without 31 |
| First (both) | `pass_through/removed` | On `pass_through` removed from an entity with `CollisionGroups3d`: memberships every group, filters with 31 |

## Use

```lua
-- on the server: this player walks through others that have it
commands:entity(player):insert({ pass_through = {} })
commands:entity(player):remove("pass_through")
```

## Notes

- Backrooms' copy used group 32 and filtered group 1 alone. In the library group 32 is `avatar/ragdoll`'s (its `tune.group`), whose limbs a `pass_through` body then walked through, and the ragdoll's putting 32 back into a limp character's filters would have let two `pass_through` bodies meet. Group 31 is used by nothing else in the library (searched 2026-12-25).
- Memberships are replaced, not composed: a mod that gives a body memberships of its own (a body only some sensors see) loses them while it has `pass_through`, and gets every group back after. None in the library does.
- A mod writing the body's `CollisionGroups3d` in the same frame as this one reads the value both started from, and the later insert wins.
- A body whose memberships were not every group is in every group once it is taken off.

## Tests

`tests/test_pass_through.lua` (host, headless), player-shaped capsules starting 0.1 m apart over a floor: P1 two plain capsules push apart (the control) · P2 two with it stay overlapping and stand on the floor · P3 one with it and one without push apart · P4 one with it and a body in group 32 push apart · P5 filters narrowed by another mod stay narrowed with it and after, and empty filters stay empty · P6 a hot reload of the shared half: the pair still overlaps and no groups change · P7 taken off one of the pair: every group again, and they push apart · P8 synced from the server.
