Implements hello-plans:standards-delivery, tasks 1.x. Not before the lead's go.

## 1. The brief

- [x] 1.1 Draft the brief: `standard-brief.draft.md` in this change (2026-11-29, 2,987 characters).
- [x] 1.2 The lead approves the rule list (2026-11-29).
- [x] 1.3 Move the draft to `agent-docs/standard-brief.md`; its links become relative to `agent-docs/` as written. Commit and push to `library-v3`. Done in 65ded6f, with the five pending mod-standard.md lines the brief cites (launch arguments, reload state).

## 2. Acceptance

- [x] 2.1 The body is at most 4,000 characters; every `default_sections` entry is a `##` heading of `mod-standard.md`; every rule in the body is in `mod-standard.md`.
- Validate: `node -e "const t=require('fs').readFileSync('agent-docs/standard-brief.md','utf8');console.log(t.replace(/^---[\s\S]*?---\n/,'').length)"` prints at most 4000; compare `default_sections` with `grep '^## ' agent-docs/mod-standard.md`.
