# Converting existing code to the mod standard

DRAFT. Proposed, not yet approved.

How to bring a game or a world that was written as scripts up to the mod standard: what to read, how to take stock of the code, how to decide the mods, the order to work in, and how to prove each step. The rules are in `mod-standard.md`, and how to rate one mod is in `mod-audit.md`; this page is the procedure for a whole codebase.

Use it when a repository's Lua is one large mod joined by `require`, when files add systems as a side effect of being required, or when a hot reload loses or doubles what the game built.

## What you need

- `mod-standard.md`, read in full, its Common mistakes and its Design review checklist included.
- `mod-audit.md`, for the ratings and the report form.
- `new-world.md`, if the repository is a world.
- The engine's `lua-standards-v2.md`: how the registry loads a mod, and Lifetime (what a reload reaps, and the require chain).
- The engine's Lua API reference, for what each name and method is today.
- The repository's own agent instructions. Where they disagree with the standard, don't pick one: give the owner both locations.
- The engine version the repository runs on. Where the standard says "In the engine, not yet in a release" or "Today differs", check that version before you rely on the rule.

### Reading them through Hello MCP

An agent without the engine's checkouts reads all of this through the Hello Knowledge server:

- `list_repos`: the repositories and branches whose knowledge you can read.
- `list_documents` with the prefix `agent-docs/`, then `get_document` for each standard. Read the standard whole. A search result is not a reading of it.
- `search_knowledge`: to find the rule for one form once you have read the standard ("a removed edge reads the old value", "an entity as a table key").
- `get_mod` and `list_mods`: a library mod's manifest, before you use the mod or replace code with it.
- `find_providers`: which mod provides a component. If the code writes a component another mod provides, it is writing that mod's data (Ownership).
- `resolve_mods`: the dependency closure, load order and conflicts of the mods you plan to put on one entity.

Once the repository's own `agent-docs/` and manifests are synced, the manifests you write as you convert are searchable by the next session. Write each one with its mod.

## Signs that code needs converting

Each of these means the code works around the standard's model. The section names are `mod-standard.md`'s.

| What you see | Section | What it becomes |
|---|---|---|
| A file whose top level adds systems, pulled in by a `require` whose result is never used | A mod file; State | It is a mod. Its text moves into the folder named for the component it serves. |
| `M.attach(app, ...)`, or any function that calls `app:add_systems` | Systems | Top-level systems of the mod that owns them. An argument that picks a variant becomes a data field. |
| A spawn behind "does one exist already?", with `["core/script/owner"] = false` | Systems | A spawn on the component's `added` edge, `ChildOf` what it belongs to, carrying the mod's marker. No guard, no opt-out. |
| State kept on a child that opts out so a reload won't delete it | State | The state moves to the carrier or to a Lua resource. The child is rebuilt from it. |
| A module-level local that changes after load: a scene cache, a pool, handles, a flag | State | A sub-component, a Lua resource, or a handle in a component field. A table computed once from constants may stay. |
| A table of functions handed from one file to another, or functions patched onto a shared table | Goal; State | Queries, request entries and messages. One mod owns the job and the others write keyed plain data into its component. |
| Ids kept in a list for a later despawn, a table keyed by entity, `tostring(id)` as a key, an owner field that is scanned for | Links between entities | `ChildOf` and a marker, found among `Children`. Any other link is a declared relationship. |
| `os.getenv`, or a file probe, in game code | State | Component fields the entry script writes, and `core/config` for settings. |
| State copied to the other side by hand: snapshot, encode, apply | Components | `core/net/sync`, declared. |
| A component name in a variable or a table field | Components | The string literal at every use. |
| `if q:is_empty() then return end`, or a value remembered to compare against next frame | Systems; Queries and writes | An edge query, a run condition, or a component that exists while the state is on. |
| One mod's code assigning into another mod's component | Ownership | A request entry the owning mod serves. |
| Tests that load files by path from one folder, or that stub the engine's types | Tests | A suite in each mod's `tests/`, run by the engine. |

## 1. Settle the scope first

Ask the owner before reading far:

- **Which ways of running the game must still work.** Old code often holds several implementations of one job (a solo path and a hosted path, a prototype transport beside the engine's net). A path that is going is deleted, not converted, and deleting it first removes whole findings and the branches that served it.
- **Whether behaviour may change.** Splitting one system into many changes the order work happens in. A seeded simulation, a fixed substep or a port that must match an original needs that order named with sets, or an explicit decision that it may drift.
- **What saved data must still load.**

Record the answers where the next session will find them. Don't infer them.

## 2. Take stock

Make one row per Lua file. This table is what the rest of the work is planned from.

| File | Kind today | Components read and written, as written | Requires, and required by | Side | State it holds |
|---|---|---|---|---|---|

Kinds: systems at top level; systems added inside a function; stateless function file; data file; stateful module; entry script.

Then count the patterns, so the size of the job is known before it starts. Search for `core/script/owner`, `attach(`, `getenv`, `is_empty() then return`, module-level `local x = {}`, `tostring(` near `id()`, `require(` below the first statement, and `add_systems` at any indent.

Note the files many others require. They are the hard part, and they are cut last (step 4).

For a large codebase, split it by area and audit each area with `mod-audit.md`. Every finding carries a file and a line. Say what you did not read.

## 3. Decide the mods

- **One job each, named for it.** The component's name is the mod's path.
- **Start from the components the code already has.** A family of names under one prefix is usually a mod that wants to exist.
- **A file folds into the mod whose component it serves.** In a networked world the simulation and its view are one mod's halves. Where nothing crosses the network the mod is a root `init.lua`, and a view that only draws another mod's data is its own mod: a display mod does not also run the simulation (Mod boundaries).
- **What may stay a plain file:** a mod's own stateless function file, required only from that mod. A table of constants and the pure functions over it qualify.
- **A file many would-be mods require has to dissolve.** By what it holds:
  - a table of data (item stats, level tables): an asset with a loader, or the owning mod's declared defaults or resource, which the others read;
  - a fact about the world (the floor height, whether a line is clear): one mod owns it, and the others ask with a keyed request entry or read its component, or use the engine's own query (a physics ray cast);
  - vector and rotation helpers: Bevy's math;
  - a callback that reports a moment: a message, or an entity event;
  - "do this to that thing" (damage): a request entry in the component of the mod that owns the value.
- **Many of one kind.** Variants that differ only by numbers are data on one mod. Kinds with their own behaviour are each a mod extending a base, one child per entity (Mod boundaries).
- **A file is not a unit.** Don't plan as if each old file must land in exactly one mod. One file may split across mods. A job whose parts have their own lifecycle becomes a mod with sub-mods under its path. Several would-be mods that turn out to be one job, or that all need the same thing, are consolidated into one shared mod the others ask through its component. Treat the list as a starting point and record each change to it as a mod is cut.
- **Write the boundaries down** before cutting: each mod's component, its form (root or halves), the files that fold into it, what it asks of others and what others ask of it. Check the list against the Design review checklist, and show it to the owner.

If a shared pure library still looks unavoidable, that is a question for the standard's owner, not a local exception.

## 4. Order of work

1. **Delete** what the scope removed.
2. **Launch and configuration**, because everything reads them (Entry scripts, below).
3. **One mod at a time out of the big file**, with the game running after each. What is left of the big file keeps shrinking until it is gone.
   - First the leaves, which nothing requires: HUD pieces, views, audio.
   - Then the owners of state.
   - Last the files with many requirers. By then their requirers are mods and the interface each needs is known.
4. **One mod per change**, complete: its code, its manifest, its suite, its tests moved, and the old file and its requires deleted. Tools and tests that address files by path break on the first move, so fix them in the same change.

Don't sweep the whole codebase for style (constants, hand-written math). Fix a mod's style while cutting that mod.

## Deleting a path

What step 4.1 takes, learned from removing a hosted mode and a LAN mode from a game that kept its solo mode:

- **Find every flag that picks the path, and its value in the mode that stays.** A role, a "hosted" boolean computed at load, a session object. Replace each test with that value and delete the dead arm. `role == "solo"` becomes true, `guest` becomes false, and the code left over is the surviving mode with no branches.
- **An object rebuilt every frame in the surviving mode holds no state.** It can go whole, with every `x.remote`, `x.frame` and `x.held` that hung off it.
- **Keep the value the surviving mode had.** Folding `flag and a or b` can turn a stored `false` into `nil`. In component data that is a change.
- **The default launch may be the path you are deleting.** Read the launcher. Point the no-argument launch at what stays.
- **Then sweep for what only the deleted code used:** files nothing requires any more; functions on a surviving file that only the deleted files called (decoders, snapshot appliers, "peer" helpers); parameters only it passed; component names in tag lists; `:after()` and `:before()` against sets only it joined; queries for components only it added.
- **Trim tests and tools, don't only delete them.** A test of a surviving file often has a few lines that push its result through the deleted transport. Remove those lines and keep the test.
- **Optional callbacks may stay unset for now.** Where models guard a callback (`w.other_pilot and w.other_pilot(p)`), stop setting it and remove the guards when that model's mod is cut. Record that they are left.
- **Make bulk removals with exact-match replacements that refuse to write unless each matches the expected number of times.** A removal that silently misses leaves a half-cut branch.
- **Check it by running the mode that stays** on a scratch save, so the player's own save is untouched. Stop only the process you started. Compare the log's warnings with a run from before the change: the same set means nothing new broke at load. Say plainly that a run with no input does not exercise firing or a district change.

## 5. Converting one mod

1. **Make the folder** at the component's path: `init.lua`, or the halves, with `agent-docs/` and `tests/`.
2. **Systems to the top level**, each with its declared parameters and its own set. Requires at the top. Names as literals.
3. **Place every piece of state.** For each module local and each field of a table the file keeps:
   - about one entity: a sub-component on it;
   - about the world: a Lua resource made with `commands:init_resource` on the mod's `added` edge;
   - a handle: a field of a component, which also keeps the asset alive;
   - a memo of constants: it may stay.
4. **Spawn on the `added` edge.** Each entity is a child of what it belongs to and carries the mod's marker. Delete the "exists?" guards and every `["core/script/owner"] = false`, except on an entity that must outlive its spawner, and give that one a named despawn.
5. **Replace each call across the boundary.** Every `require` of another mod's file, and every function others call in this one, becomes a component read, a request entry, a message or an event. The Ownership and Mod boundaries sections say which.
6. **Declare** defaults, sync and relationships in the return value. Remove the guards for fields that now have defaults.
7. **Take out environment and file reads.** Configuration arrives as fields of the mod's component.
8. **Write the manifest** from the code as it now is.
9. **Write the suite**, with a hot-reload case if the mod spawns or adds on an edge, loads assets, or keeps its own markers (Tests).
10. **Delete the old file** and every `require` of it. Run the game and read the log.

## Settings and other per-player options

A game's options file (mouse, keys, graphics) is a mod extending `core/config`: `return { base = "core/config" }`, and the file in root's vault arrives as `<mod>/config` on the carrier. Keep the defaults, the limits and the pure functions over an options table in the mod's own file, with a `complete(stored)` that fills and validates a column and a `stored(table)` that writes one back; a system on the column's `added` and `changed` edges completes an incomplete column, so the file always holds every field. The menu that edits options writes the whole column; a write is followed by core's read-back of the file, so a consumer sees two `changed` edges for one write. Nothing reads the options before the column exists: the game's bootstrap waits for it.

## Files a game keeps

A game's save, reports and exports are files, and only root calls the file globals (`lua-standards-v2.md`, Across VMs). A world-side mod that writes a save breaks that rule, so the disk half is a request to root: the world spawns `{ ["<game>/save/write"] = { writes = { { path, bytes } } }, Request = {} }` and root answers `<game>/save/write/reply` on it. Make each method component a mod of its own (`<game>/save/write/init.lua`), as `core/player/session/signin` is: root loads it when the request's component appears, and no carrier is needed at root. Keep the file format (banks, checksums, which candidate is newest) in the game's own code as pure functions over bytes, and have the mod move bytes only, under one folder it refuses to leave. Binary bytes cross as hex. On the answering side, query every request without a reply (`with = { "<method>", "RequestFrom" }, without = { "<method>/reply" }`), not the `added` edge: the mod loads when the first request's component appears, and that edge can pass in the same frame. A write becomes asynchronous: the game commits in memory when it queues the write and shows the reply's failure, rather than rolling back. The registry probes the `/reply` names as mod paths and gives up after 15 s; that is noise.

## A HUD of widgets

A HUD root and its pieces follow the sidebar's shape: one root entity carrying the root mod's component, the root mod putting each widget's component beside it, and each widget a sub-mod that spawns its nodes under the root on its own component's `added` edge and draws them every frame. No "mounted" marker and no opt-out: a widget's file reload reaps its nodes and the edge fires again. While the simulation is still one file, give the widgets plain data to draw (one table the simulation fills at the end of its step, with the text already composed) rather than letting them require the simulation's tables; when the simulation's owners become mods, the widgets read their components and the table goes. In a suite, a field cannot be removed by passing nil in a table: use a sentinel the fixture turns into nil.

## Sound

A game's sound is one mod owning the mixer (a Lua resource made on its carrier's `added` edge, kept across a reload so decoded clips stay) and the device, fed by one message name whose `kind` field says what arrived: a cue to play with an optional world position, the listener each frame, the music's scene each frame, a change in the threat to warn about. The rules that choose a cue from game state (which hit is a core strike, when a reload seats, which enemy's charge is nearest) are the game's, not the mixer's: keep them in a writer-side file beside the simulation and move them with the mods that own that state. A caption the mixer produces goes on the carrier as a component, where the HUD reads it.

## Hot reload: what has to be true

For every converted mod:

- Editing the mod's file while the game runs takes what the file spawned and rebuilds it exactly once. Nothing is lost and nothing is doubled.
- What a player would notice losing survives the edit, because it lives on the carrier or in a resource and not on something the reload reaps.
- No "exists?" guard is left, and no opt-out except for entities that outlive their spawner.
- An edit re-runs only the mod that owns the file. A file required by many mods re-runs all of them, which is one more reason such files dissolve.

Check it the way the Tests section says: a real reload of the mod's own file, under the mod's own component, and a count of what it built before and after. A harness that copies the files into a stand-in mod proves the stand-in.

## Entry scripts

A launch script is an entry script, not a mod (`lua-standards-v2.md`). Keep it to three things: it loads core, it reads what the launch was given, and it spawns the carriers with that configuration as component data. It holds no game logic, requires no mod's file, and adds no system beyond the spawn.

Its reload does not reap what it spawned, since only files the mod registry loaded as mods are reaped. So nothing a live edit should rebuild belongs in it.

A per-launch value (which level, a seed) is read once in the entry script, from the launch's arguments, and passed as a field of the carrier's component (State). A mod's settings come through `core/config`. No mod reads the environment or the arguments.

Write the mods so that the entry script is the only part that knows how the game was launched. A world that later hosts the same game then adds the same carriers and changes no mod.

### A game that ran at root

A game written as a `--script` launch at root has no player, no net and no world, so the library's player, sidebar, cameras and portals cannot apply to it, and the code grows substitutes: its own eye, a client net with nothing behind it, vault holders for the account panel. Don't convert the substitutes. Host the game as a world instead, from the same entry script, in the form of `new-project.md`'s `host_this_folder.lua`: a server `core/world/instance` for the launch folder, a client instance once the server's status is ready, and the screen's entities (`core/compositor/active`, `core/world/active`, `core/world/history`). The first world a process joins needs no `core/world/flip`: its client is not an observer, so the server spawns its player and history puts it on screen. A flip is for moving to another world once one is on screen. The world's boot halves spawn the engine library, `player/spawner`, a spawn point and the peer declarations (`new-world.md`), and the game's carrier. The stock player then carries the sidebar and `camera/first_person`, the compositor's pose bridge sees the stock eye through portals, and the substitutes are deleted.

Pass the launch's options into the worlds as data: one `WorldShared` record (`<game>/launch`) spawned by the entry script, which the boot copies onto the carrier. The boot and the record can arrive in either order, so watch both edges, and put the carrier's component on the boot entity with `insert_if_new` so a boot reload is idempotent. Expect the first run's log to show the registry asking the libraries for every component name that has no mod folder yet; it is a list of what is not a mod, and it shortens as the conversion goes.

## Verifying

- After each step, the smallest check that answers the question: run the game, use the job that moved, and read the log for load errors and Lua errors (`mod-audit.md`, step 6). A mod that fails to load is often silent on screen.
- Each mod's suite, with a mutation that turns it red.
- A mod is done when `mod-audit.md` finds no must-fix in it.

## What goes to the owner

- A conflict between the repository's instructions and the standard, with both locations.
- A gap in the engine: a binding Lua cannot reach. Ask for it. If the game must work around it meanwhile, keep the workaround in one place and record why.
- A rule the standard doesn't have. Propose it; don't invent it locally.
- Any change in behaviour the conversion would cause.

## Common traps

- **Keeping the opt-out because a reload would delete state.** The state is in the wrong place. Move it to the carrier and let the reload rebuild the rest.
- **Converting a path that should have been deleted.** Ask first.
- **Moving a mod without its tests.** Tests that reach every file through one folder break together.
- **Leaving the shared file "for now".** Every mod that still requires it reloads with it and still shares its memory.
- **A view that reads the simulation's Lua tables.** It works only where both are loaded. The view reads components.
- **Renaming without moving.** A component named `<game>/<thing>` with no folder at that path is neither a mod nor a mod's sub-component, so nothing removes it.
- **Writing the manifest ahead of the code.** A manifest describes the mod as it is.
- **Reporting a reload as working without making one.** Say what was run and what was only read.
