Implements hello-plans:mod-keywords (tasks 3.1–3.2). The design (D1–D4, the seed list in D3) and the spec are in that change; this change covers only this repository.

## What Changes

- `agent-docs/mod-standard.md`, Docs: the manifest front matter may list `keywords`, the words people use for what the mod does, not its own name.
- Keywords added to the library manifests named in the master's seed list.

## Impact

Manifests only, plus one Docs line. Push after the Hello knowledge server's parser deploys; before that, `keywords` shows as an unknown key in the check run.
