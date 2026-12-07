## Context

`mod_registry` cleans up after a mod by marker: when a mod's component leaves a parent that stays, it despawns the parent's descendants carrying one of the mod's sub-components (`agent-docs/mod-standard.md`, Systems, the rule beginning "A child entity a mod spawns despawns with its parent entity"). The registry cannot tell an entity the mod spawned from one it only marked, so the marker alone decides. See proposal.md - Why for the creature mods that lost a model's body this way.

## Goals / Non-Goals

**Goals:**
- An agent writing a mod that changes entities it did not spawn learns where its state goes and who undoes its changes.
- An auditor has a checklist item that finds the mistake.

**Non-Goals:**
- Changing `mod_registry`'s cleanup (no code change).
- Rewriting `agent-docs/mod-conversion.md`, whose state table still says "a sub-component on it" for state about one entity; a follow-up.

## Decisions

- **A rule in the standard, not a registry change.** Teaching the registry which entities a mod spawned would need it to record every spawn per mod and still guess for entities another mod or a scene loader spawned. The marker rule is simple and already relied on for cleanup, so the standard names its other side instead.
- **Placed right after the despawn rule.** The sentence reads as the despawn rule's consequence, so it sits beside it in Systems. The proposal names "Links between entities"; the rule lives in Systems, and placement follows the rule.
- **State on the carrier, as entity values.** Entity values are cleaned up by the engine when the entity they name despawns (Entity values), so the carrier's record never dangles, and the carrier is what the mod owns. A Lua table keyed by entity is ruled out by the standard (checklist item 9).
- **The audit item in `mod-audit.md`'s step 2 list.** That list is where an auditor looks hardest; the Design review checklist's items 9 and 10 already cover entity values and removal in general.

## Risks / Trade-offs

- [A mod stopping with its last carrier might lose its undo along with its systems] → The standard says a mod unloads in `Last` of the frame after its last carrier left, "so its own `removed` cleanups have run first" (Systems). The creature mods' `On[Remove]` observers rely on the same ordering; their tests are what prove it.
- [mod-conversion.md still points converted mods at a sub-component for per-entity state] → Named as a follow-up in Non-Goals.
