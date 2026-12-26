## 1. zone: a carried zone sees past its carrier

- [x] 1.1 `Hello-Library/assets/modules/zone/server/init.lua` `holds` (and its callers, which pass the zone's root): the ray's `predicate` skips colliders whose root ancestor is the tested player, or the zone's root when that root has `player`
- [x] 1.2 `Hello-Library/assets/modules/zone/tests/test_zone.lua`: a cone that must see, a child of a player at its eye inside its capsule: another player in the clear held; one behind a wall not; a map's zone that must see behind its own map's wall still not; each case mutation-checked
- [x] 1.3 `Hello-Library/assets/modules/zone/agent-docs/manifest.md`: the carried zone in Components, `zone/polled` and Tests

Acceptance: the `zone` scenarios of hello-plans:zone-sight-carried pass headless, with no Lua error in the log. Validate from `Hello-Library/assets`: `hello --script modules/zone/tests/test_zone.lua --host --headless`.
