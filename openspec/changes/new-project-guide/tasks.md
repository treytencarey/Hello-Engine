Implements hello-plans:new-project-guide, tasks 1.x. The lead's go: 2026-11-29.

## 1. Verify the entry

- [x] 1.1 In a fresh scratch folder on the current engine, run a local entry (`host_this_folder.lua`, `join_this_folder.lua`) and a boot spawning `core/world/library/hello`, `map/default`, `player/spawner` and the peer declarations (`new-world.md`). A player spawns on the map, a second local player joins, and neither log has a Lua error. Done 2026-11-29 on hello 0.8.0-beta.2: the host and a second player each get a player, with no Lua runtime errors. It needs the library on disk (HELLO_LIBRARY_ROOT relative to assets/, or Hello-Library beside the project); a full path on another drive fails silently.
- [x] 1.2 Compare with `mod-conversion.md`'s form (`core/world/flip`). Make the two agree, or have each say why it differs. Done: mod-conversion.md names the host form; the first world needs no flip.

## 2. The guide

- [x] 2.1 Write `agent-docs/new-project.md` to the outline in hello-plans:new-project-guide design D2. Each code block is a file as run in 1.1. The scope key is `github:<owner>/<name>:<branch>`, with owner and name in lower case. The `AGENTS.md` template takes `repo` from `git remote get-url origin`, never a fixed name. Done in 76b8114 (17 KB; code blocks checked byte for byte against the run files).
- [x] 2.2 `Hello/assets/host_this_folder.lua`: the launch line becomes `hello --script host_this_folder.lua --host`. Done: the lead ruled 2026-11-30 to track it; force-added (Hello/ stays in .git/info/exclude).

## 3. Acceptance

- [x] 3.1 Grep the guide for private repository names, plan ids, people's names and local paths: none. Done: the only hit is the owner handle in the Hello-Engine clone URL.
- [x] 3.2 Commit and push to `library-v3` (the owner's commit); `npm run knowledge -- status` in Hello-MCP shows the new head. Done: pushed 76b8114; sync confirmed 2026-11-30, when a live get_standard call served library-v3 at 76b8114.
- [ ] 3.3 After Hello-MCP deploys its pointer: in an empty scratch repository with an `origin`, a fresh agent told only "start a new Hello project" reads the guide (`npm run knowledge -- usage <owner/repo>` shows `get_document` with its path) and produces a world that meets the guide's "Done when".
