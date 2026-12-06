---
standard: agent-docs/mod-standard.md
audit: agent-docs/mod-audit.md
default_sections: ["Goal: a mod is an isolated unit", "Mod boundaries", "Common mistakes", "Design review checklist"]
---
# Hello mod standard: the rules that hold in every mod

A mod's Lua memory is private. It shares with other mods only through the engine: components that hold plain data, and events. Full text: [mod-standard.md](mod-standard.md).

1. **No other mod's file.** A mod may `require` only its own stateless function file and core's JSON library. It never requires another mod's file, with one exception: a sub-mod may require its parent's `shared/*.lua` files holding only functions on plain values (no state, systems, queries or component names). To use another mod, write a request into that mod's component; to learn a fact, query it. ([State](mod-standard.md#state), [Ownership](mod-standard.md#ownership))
2. **One job per mod.** A mod does one job and is named for it. A parent never names its children, and no mod filters on another mod's marker. Checks that several mods need go in a base mod they extend, never in a file they share. ([Mod boundaries](mod-standard.md#mod-boundaries))
3. **State on entities, never in Lua memory.** Per-entity state lives on the entity, in the mod's components. State that belongs to no entity is the mod's Lua resource, made through `Commands`. No module-level locals holding state, no globals, no `define_resource`, no table keyed by entity. ([State](mod-standard.md#state))
4. **Plain data.** Component values are tables, strings, numbers, booleans, entity values and handles, never functions. Component and set names are string literals at every use. An entity is stored only as an entity value, never as a number. ([Components](mod-standard.md#components))
5. **Who adds, removes.** The mod that adds a component removes it, and its design says when. A write never recreates something its owner removed. ([Ownership](mod-standard.md#ownership))
6. **Configuration is data.** Tunable numbers are fields on the mod's own component, with declared defaults. A mod never reads the environment or the launch arguments; they arrive as component data. ([State](mod-standard.md#state))
7. **Spawned entities belong somewhere.** What a mod spawns is a child of what it belongs to and carries the mod's own marker. ([Links between entities](mod-standard.md#links-between-entities))
8. **Systems declare what they touch.** Every system declares its parameters (no `World`) and is added at the file's top level. A mod spawns from an `added` edge or `Startup`, never at its top level. ([Systems](mod-standard.md#systems))
9. **A manifest per mod.** Every mod has `agent-docs/manifest.md`, matching the code as it is now. ([Docs](mod-standard.md#docs))

## Before and after

- **Before** designing a mod, changing a mod's boundaries, or moving code between mods: read the standard's Mod boundaries, State and Common mistakes sections, then list the rules that apply. Through Hello's knowledge server, `get_standard` returns them.
- **Before** calling the work done: check it against the [Design review checklist](mod-standard.md#design-review-checklist) and audit each changed mod with [mod-audit.md](mod-audit.md). A mod that runs is not yet a mod that complies.
