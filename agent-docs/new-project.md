# Starting a Hello project

How to start a new project on the current Hello engine and library: what the repository holds, how to run it on this machine, and when it is done. The rules for mods are in [mod-standard.md](mod-standard.md), the review in [mod-audit.md](mod-audit.md), and a world's boot contract in [new-world.md](new-world.md). This guide links them and restates none of them.

## 1. What a project is

A project is a repository of Lua mods that Hello hosts as a world. The world's `assets/` tree comes first and the engine library follows it, so a mod at a library mod's path shadows that mod. Shadow only on purpose, and say so in the mod's manifest.

## 2. Before you start

- The GitHub repository exists and is the checkout's `origin`. The `repo` argument on every Hello MCP call and the world's scope key both come from it (`git remote get-url origin`).
- Hello MCP is connected (`list_repos` answers). If it isn't, stop and send the user to [AI Agents](https://helloengine.dev/docs/ai-agents).
- The engine (`hello`) is installed from [helloengine.dev](https://helloengine.dev).
- The engine library is on this disk. A local run starts the library from a folder: the installed engine ships none, and without one the world boots with no map and no player, and nothing says why. Clone Hello-Engine beside the project (`git clone https://github.com/treytencarey/Hello-Engine.git`, branch `main`), and set `HELLO_LIBRARY_ROOT` to its `Hello-Library` folder, relative to the project's `assets/`: `../../Hello-Engine/Hello-Library`. A full path on a different drive from the project fails the same way. With no variable set, the engine looks for `Hello-Library` beside the project.

## 3. The layout

```
AGENTS.md                        the agent guide (section 8)
CLAUDE.md                        one line: read AGENTS.md
.gitignore                       section 4
assets/
  host_this_folder.lua           hosts this folder as a local world and joins it
  join_this_folder.lua           a second local player
  modules/world/boot/            the world's boot: server/ and client/ halves, agent-docs/
  modules/<mod>/                 each mod: client/, server/, shared/, tests/, agent-docs/
```

`--script` paths are relative to `assets/`. The standard's rules apply to everything under `assets/modules/`. The two entry scripts are not mods.

## 4. `.gitignore`

```
.mcp.json
assets/config/
.hello/
logs/
assets/worktrees/
.mods-cache/
assets/.mods-cache/
hello.exe
*.pdb
/assets/modules/git/
/assets/modules/oauth/
/assets/shaders/
/assets/modules/test_fixtures/
```

- `.mcp.json`: holds the Hello MCP key.
- `assets/config/`: this machine's configuration, including the player's saved session.
- `.hello/`: the engine's caches and library landings.
- `logs/`: every run writes one here.
- `assets/worktrees/`: checkouts of other branches the engine makes.
- The two `.mods-cache/` lines: streamed-mod caches.
- `hello.exe`, `*.pdb` and the three `/assets/...` engine folders: a copied engine and the files copied in beside it, to launch from the checkout. Engine files, not world content.
- `/assets/modules/test_fixtures/`: fixtures suites generate at run time.

## 5. The local entry scripts

The local way in, for development: it hosts this folder as a world and joins it, and contacts no Gateway or registry. Both files go in `assets/` as written, with your scope key.

The scope key is `github:<owner>/<name>:<branch>`. Owner and name come from `origin`, in lower case, and the branch keeps its case. `https://github.com/Acme/Space-Game.git` on `main` is `github:acme/space-game:main`.

`assets/host_this_folder.lua`:

```lua
-- The process entry for a local run, for development. It does what the engine's `core/main.lua`
-- does, but spawns no Gateway: it hosts this folder as a world and joins it, so nothing contacts a
-- Gateway or the registry. This folder's own `world/boot` runs in that world as usual. For
-- multiplayer beyond this machine, host a pushed branch through a Hello Gateway instead.
--
-- From the repository root:
--   hello --script host_this_folder.lua --host

require("modules/core/init.lua")
require("modules/core/root_setup.lua")

-- github:<owner>/<name>:<branch>, owner and name in lower case, from `git remote get-url origin`.
local SCOPE_KEY = "github:example-owner/my-world:main"

-- The world, and what puts a world on screen, as the engine's boot does: the compositor claim, the
-- active world, and history (which names the active world).
app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({
        ["core/world/instance"] = {
            mode = "server",
            scope_key = SCOPE_KEY,
            asset_root = "",
        },
        ["core/script/owner"] = false,
        ["core/net/sync"] = false,
    })
    commands:spawn({ ["core/compositor/active"] = {}, WorldShared = {} })
    commands:spawn({ ["core/world/active"] = {}, WorldShared = {} })
    commands:spawn({ ["core/world/history"] = {}, ["core/script/owner"] = false, ["core/net/sync"] = false })
end)

-- Join once the hosted world is ready.
app:add_systems(Update, {
    Query[{ with = { "core/world/status" } }],
    Query[{ with = { "core/world/instance" } }],
    Commands,
}, function(statuses, pins, commands)
    for _, p in ipairs(pins:iter()) do
        if p:get("core/world/instance").mode == "client" then return end
    end
    for _, s in ipairs(statuses:iter()) do
        local row = s:get("core/world/status")
        if row.scope_key == SCOPE_KEY and row.mode == "server" and row.status == "ready" and row.port then
            local ip = (row.ports and row.ports.ip) or "127.0.0.1"
            commands:spawn({
                ["core/world/scope/home"] = { scope_key = SCOPE_KEY, home = "" },
                WorldShared = {},
                ["core/script/owner"] = false,
                ["core/net/sync"] = false,
            })
            commands:spawn({
                ["core/world/instance"] = {
                    mode = "client",
                    scope_key = SCOPE_KEY,
                    endpoint = ip .. ":" .. tostring(row.port),
                    ip = ip,
                    port = row.port,
                },
                ["core/script/owner"] = false,
                ["core/net/sync"] = false,
            })
            print("[HOST_THIS_FOLDER] joining " .. SCOPE_KEY .. " at " .. ip .. ":" .. tostring(row.port))
            return
        end
    end
end)
```

`assets/join_this_folder.lua`:

```lua
-- A second player on this machine: joins the world `host_this_folder.lua` hosts, as its own process
-- and window, for local multiplayer checks. It hosts nothing.
--
-- From the repository root, once the host is up (its log says
-- "[HOST_THIS_FOLDER] joining ... at 127.0.0.1:<port>"):
--   hello --script join_this_folder.lua
-- Another port than 5000: set HELLO_JOIN_PORT.

require("modules/core/init.lua")
require("modules/core/root_setup.lua")

-- The same key as host_this_folder.lua.
local SCOPE_KEY = "github:example-owner/my-world:main"
local IP = "127.0.0.1"
local PORT = tonumber(get_env and get_env("HELLO_JOIN_PORT") or nil) or 5000

app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({ ["core/compositor/active"] = {}, WorldShared = {} })
    commands:spawn({ ["core/world/active"] = {}, WorldShared = {} })
    commands:spawn({ ["core/world/history"] = {}, ["core/script/owner"] = false, ["core/net/sync"] = false })
    commands:spawn({
        ["core/world/instance"] = {
            mode = "client",
            scope_key = SCOPE_KEY,
            endpoint = IP .. ":" .. tostring(PORT),
            ip = IP,
            port = PORT,
        },
        ["core/script/owner"] = false,
        ["core/net/sync"] = false,
    })
    print("[JOIN_THIS_FOLDER] joining " .. SCOPE_KEY .. " at " .. IP .. ":" .. tostring(PORT))
end)
```

## 6. The boot

The two halves spawn the engine library, the library's `map/default` (a flat ground with a spawn point), `player/spawner` (a player for each client, on that point) and the peer declarations. [new-world.md](new-world.md) says why each declaration matters and how to choose the lists.

`assets/modules/world/boot/server/init.lua`:

```lua
-- The world's boot, server half: the engine library, a map with a spawn point (the library's
-- `map/default`), a player for each client on that point, and what a portal into this world is
-- shown and admits. See agent-docs/new-world.md.

app:add_systems(First, { Query[{ added = { "world/boot" } }], Commands }, function(boots, commands)
    for _, e in ipairs(boots:iter()) do
        commands:spawn({ ["core/world/library/hello"] = { order = 1 }, ChildOf = e:id() })
        commands:spawn({ ["map/default"] = {}, ChildOf = e:id() })
        commands:spawn({ ["player/spawner"] = {}, ChildOf = e:id() })
        commands:spawn({
            ["core/net/peer/expose"] = { components = "all" },
            ["core/net/peer/accept"] = { components = "all" },
            ["core/net/sync"] = false,
            ChildOf = e:id(),
        })
    end
end):in_set("world/boot")

return { base = "git/world/served" }
```

`assets/modules/world/boot/client/init.lua`:

```lua
-- The world's boot, client half: what each player's own copy needs and the server does not send.
-- Here, the look of its UI: the dark theme, which `ui/style` colours every node from.

app:add_systems(First, { Query[{ added = { "world/boot" } }], Commands }, function(boots, commands)
    for _, e in ipairs(boots:iter()) do
        commands:spawn({ ["ui/theme/dark"] = {}, ChildOf = e:id() })
    end
end):in_set("world/boot/client")

return { base = "git/world/served" }
```

The boot is a mod: give it `agent-docs/manifest.md` too, naming what it spawns in `depends_on`.

## 7. Your first mod

Before designing it, read the standard (`get_standard`). The rules that hold in every mod come first there. The mod's folder:

```
assets/modules/spin/
  shared/init.lua                runs on both sides; client/ and server/ for one side
  tests/test_spin.lua
  agent-docs/manifest.md
```

`assets/modules/spin/shared/init.lua`:

```lua
-- Turns its entity about the vertical axis, at `speed` radians a second, on each side. Nothing is
-- synced: each side turns its own copy.
--
-- spin = { speed = <radians per second> }

local Time = require("bevy::time::Time")
local Quat = require("bevy::math::Quat")

app:add_systems(Update, {
    Res[Time],
    Query[{ with = { "spin", Mut["Transform"] } }],
}, function(time, spinners)
    local dt = time:delta_secs()
    for _, e in ipairs(spinners:iter_mut()) do
        local speed = e:get("spin").speed
        local transform = e:get_mut("Transform")
        transform.rotation = Quat.mul_quat(Quat.from_rotation_y(speed * dt), transform.rotation)
    end
end):in_set("spin")

return {
    defaults = {
        spin = { speed = 1 },
    },
}
```

The manifest, in the standard's shape (Docs):

````markdown
---
depends_on: []
conflicts_with: []
exposes: [spin]
---

# spin

Turns its entity about the vertical axis. Each side turns its own copy; nothing is synced.

## Components

- `spin = { speed }`: radians a second, default 1.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| Update (both) | `spin` | Turns each `spin` entity's `Transform` by `speed` × the frame's time |

## Use

```lua
commands:spawn({ spin = { speed = 2 }, Transform = {}, ChildOf = boot:id() })
```

## Notes

- Suite: `tests/test_spin.lua`, headless.
````

A suite is an entry script that drives the mod and checks the real effect (the standard's Tests section):

`assets/modules/spin/tests/test_spin.lua`:

```lua
-- --host
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Time = require("bevy::time::Time")

local suite = helpers.create_suite("SpinSuite")

app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({ ["core/world/net"] = { mode = "server" }, ["core/net/sync"] = false })
    commands:spawn({
        ["zz/spinner"] = { name = "given" },
        spin = { speed = 2 },
        Transform = {},
        ["core/net/sync"] = false,
    })
    commands:spawn({
        ["zz/spinner"] = { name = "default" },
        spin = {},
        Transform = {},
        ["core/net/sync"] = false,
    })
end)

local function spinner(world, name)
    for _, e in ipairs(world:query({ with = { "zz/spinner", "spin", "Transform" } })) do
        if e:get("zz/spinner").name == name then
            return e
        end
    end
end

-- The angle turned about Y, from the rotation's quaternion.
local function angle(e)
    local r = e:get("Transform").rotation
    return 2 * math.atan(r.y, r.w)
end

local phase, clock = "wait", 0

app:add_systems(Update, { World, Res[Time] }, function(world, time)
    clock = clock + time:delta_secs()

    if phase == "wait" and clock > 0.5 then
        local given, default = spinner(world, "given"), spinner(world, "default")
        suite.assert_test("S1_a_missing_speed_gets_the_default",
            default ~= nil and default:get("spin").speed == 1, "")
        local a, b = angle(given), angle(default)
        suite.assert_test("S2_it_turns", a > 0.1, string.format("given turned %.3f rad", a))
        suite.assert_test("S3_twice_the_speed_turns_twice_as_far",
            b > 0 and math.abs(a / b - 2) < 0.1, string.format("%.3f / %.3f", a, b))
        phase = "done"
        suite.finish("SpinSuite")
    end

    if phase ~= "done" and clock > 10 then
        suite.assert_test("S0_reached_" .. phase, false, "stuck in phase '" .. phase .. "' for 10 s")
        phase = "done"
        suite.finish("SpinSuite")
    end
end):in_set("zz/spin_suite")
```

Before calling the mod done, audit it with [mod-audit.md](mod-audit.md).

## 8. `AGENTS.md`

Copy this as the project's `AGENTS.md`, with the first line about your project. `CLAUDE.md` is one line: `Read [AGENTS.md](AGENTS.md): it is this repository's agent guide.`

````markdown
# Agent guide

A world on the Hello engine, made of Lua mods. Every coding agent reads this file.

## Knowledge: Hello MCP

The engine's standard, its Lua API and every core and library mod's documentation come from Hello MCP, not from local files. If it isn't connected, stop and tell the user to set it up (https://helloengine.dev/docs/ai-agents).

On every Hello MCP call, pass `repo` as the `owner/name` of `git remote get-url origin`, and the current branch (`git branch --show-current`).

- Before designing or changing a mod: `get_standard`.
- Before calling the work done: audit each changed mod with `agent-docs/mod-audit.md` (`get_document`).
- A library mod: `get_mod`. Load order and dependencies: `resolve_mods`. Which mod provides a component: `find_providers`.

## This repository

- Each mod has `agent-docs/manifest.md`. Keep it matching the code.
- A mod here at a library mod's path shadows it. Only on purpose, and the manifest says so.
- Never commit what `.gitignore` lists: `.mcp.json` holds a key, `assets/config/` this machine's session.

## Running it

From the repository root:

- `hello --script host_this_folder.lua --host` hosts and joins. It needs `HELLO_LIBRARY_ROOT` set to the engine library's folder, relative to `assets/`. `--script <path>` is two arguments, never `--script=<path>`.
- A second player: `hello --script join_this_folder.lua`.
- A suite: `hello --script modules/<mod>/tests/test_<name>.lua --host --headless`. Green is `ALL TESTS PASSED` and no Lua errors in `logs/`.
````

## 9. Running it and tests

From the repository root:

- Host and join: `hello --script host_this_folder.lua --host`, with `HELLO_LIBRARY_ROOT` set (section 2). Write `--script <path>` as two arguments: with `--script=<path>` the script runs, but no mod loads, and nothing says so.
- A second player, in another window, once the host logs `[HOST_THIS_FOLDER] joining ... at 127.0.0.1:5000`: `hello --script join_this_folder.lua`. Another port: set `HELLO_JOIN_PORT`. The second player gets the library from the host, so it needs no library of its own.
- A suite: `hello --script modules/<mod>/tests/test_<name>.lua --host --headless`. A suite that needs a window says so in its first ten lines and runs without `--headless`.
- Each run writes `logs/hello-<time>.log`. A suite is green only on its `ALL TESTS PASSED` line, with no Lua errors in the log.

## 10. Next

- Install the Hello Knowledge GitHub App on the repository, so its own `agent-docs/` and manifests are served to its agents ([AI Agents](https://helloengine.dev/docs/ai-agents)).
- To let players beyond this machine in, host a pushed branch through a Hello Gateway ([Getting Started](https://helloengine.dev/docs/getting-started)).

## 11. Done when

- `hello --script host_this_folder.lua --host` boots the world, and a player spawns on the map.
- A second local player joins and sees the first.
- Neither log has a Lua error.
- Every mod, the boot included, has a manifest matching its code.
- Every mod passes [mod-audit.md](mod-audit.md).
