Implements hello-plans:standards-delivery (this repository's part, tasks 1.x).

## Why

The mod standard (`agent-docs/mod-standard.md`) is 84 KB. An agent that reads it in pieces through search can take one rule's allowance for the whole rule. An agent that never searches never sees it. Agents need the rules that hold in every mod before they start, in a few lines, with the full text one call away.

## What Changes

- Adds `agent-docs/standard-brief.md`, served to agents when they connect to the Hello knowledge server. It is public, like the rest of `agent-docs/`.
  - **Front matter:**
    - `standard: agent-docs/mod-standard.md`;
    - `audit: agent-docs/mod-audit.md`;
    - `default_sections`: the `##` headings returned when the full standard is asked for without naming a section. Proposed: "Goal: a mod is an isolated unit", "Mod boundaries", "Common mistakes", "Design review checklist".
  - **Body:** at most 4,000 characters, and only rules `mod-standard.md` already states, each linking to its section. It ends with two duties: read the standard before designing or changing mod boundaries, and pass `mod-audit.md` before calling the work done.
- **The brief's contract for later edits:**
  - Renaming the standard or the audit means updating the front matter, nothing else.
  - A heading named in `default_sections` that is renamed must be renamed there too.
  - Every edit to a rule in `mod-standard.md` checks whether the brief quotes it.

## Impact

- `agent-docs/standard-brief.md` (new). No other file changes.
- The rule list is approved by the lead before it is pushed, because the standard is a DRAFT.
