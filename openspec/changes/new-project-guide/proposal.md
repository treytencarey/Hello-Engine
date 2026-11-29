Implements hello-plans:new-project-guide (this repository's part, tasks 1.x). That change holds the design (D2 is the approved outline) and the spec (`new-project-guide`).

## Why

An agent starting a new Hello project finds how to write a mod (`mod-standard.md`) and how a world's boot declares itself (`new-world.md`), but nothing on what a project repository contains, how to run it locally, what never to commit, or how to wire its own agent to the knowledge server.

## What Changes

- Adds `agent-docs/new-project.md`, public like the rest of `agent-docs/`, to the approved outline. It covers what a project is, what to have before starting, the layout and `.gitignore`, the local entry scripts and the scope key, the boot (linking `new-world.md`), a first mod with its manifest and suite, an `AGENTS.md` template, running and tests, next steps, and "Done when". It links the standard, the audit and `new-world.md`, and restates none of them.
- `new-world.md` stays as it is, linked from the guide.
- `Hello/assets/host_this_folder.lua`: its comment's launch line becomes the two-argument form, `hello --script host_this_folder.lua --host`. The `=` form runs the script but loads no mod.
- If the guide's entry form and `mod-conversion.md`'s `core/world/flip` form differ, they are made to agree, or each says why it differs.

## Impact

- `agent-docs/new-project.md` (new); a comment in `Hello/assets/host_this_folder.lua`; possibly `agent-docs/mod-conversion.md`.
- The guide names no private repository, plan, person or local path.
