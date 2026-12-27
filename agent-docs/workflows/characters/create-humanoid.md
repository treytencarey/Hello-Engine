# Create or adapt a humanoid character for Hello Engine

Use this workflow for a playable character, NPC, avatar, stylized or anime model, or a replacement skin. Start from the last approved stage when revising an asset. A new outfit on an existing avatar usually needs garment and motion checks, with the approved body, skeleton and clip paths held fixed.

## Find the character skills with Hello MCP

Pass the current checkout's repository and branch to Hello MCP. Call `get_standard` before reviewing or writing Hello code. Use `search_knowledge` with `kind="guide"` for a topic or `list_documents` with prefix `agent-docs/skills/characters/`. Use `get_document` for each whole path below before using an example. A search result can cut a function in half. Record the returned source revision with the project.

| Need | Guide path |
|---|---|
| Proportions, body, hands and retopology | `agent-docs/skills/characters/anatomy-and-topology.md` |
| Stylized head, anime eyes, blinks, visemes | `agent-docs/skills/characters/stylized-face.md` |
| Hair locks, clothing and pose collisions | `agent-docs/skills/characters/hair-and-clothing.md` |
| Orthographic comparisons and visual acceptance | `agent-docs/skills/characters/visual-review.md` |
| Rigging, skinning, IK, retargeting and clips | `agent-docs/skills/characters/rig-and-motion.md` |
| UVs, textures, glTF, GLB and Hello playback | `agent-docs/skills/characters/hello-glb.md` |

## Establish the project contract

Record the target role, gameplay camera distances, world scale, rest pose, intended silhouettes, animation states, speech needs, optional VR and performance targets. Check asset rights, distribution terms and permitted dependencies. Keep private references and character files in the authorized project. Store shared methods here. Keep the runtime mod's interface in its own `agent-docs/manifest.md`.

Use one versioned directory per checkpoint with the source scene, guide revision, tools and versions, comparison images, unresolved defects and review decision. Keep the approved scene intact. Put only the runtime deliverables needed by the game under its owning mod. Check the project's actual layout first.

## Work through the stages

1. Agree on the design and what needs owner approval. Obtain consistent front, side, back and three-quarter references plus head, hair, clothing and a neutral A-pose. Mark inferred features. Resolve conflicts between views before sculpting.
2. Establish proportion and volume. Compare fitted base meshes against the brief before committing topology. Model the body, head and features, hands, hair, garments and accessories. Run visual review after each major change. Pause at the agreed gates, typically body, head, hair and completed character.
3. Finalize topology, UVs, materials and shading. Preserve the high source and editable construction. Resolve topology-changing operations before creating final facial shapes. Approve the geometry before a production bind.
4. Fit the rig, author expressions and motions, stress the result and bake a dedicated delivery copy. Export a GLB. Validate it, import it into a fresh session and test the actual Hello world. Record visual, file and runtime results separately. Report skipped checks and their cause.

## Run the Blender examples

The guides target Blender 5.2 and use its Python modules or the standard library. No separate agent skill installer is required. Review the function, supply the project's inputs, and run it through a local Blender bridge or save it with its call in a project script. For example, from a shell with Blender on PATH, use the following command with your own paths.

```text
blender --background review-copy.blend --python-exit-code 1 --python check.py
```

A background process reads the saved file. Keep edits and exports in separate copies. Print or save each result alongside the images. Never use a file-opening or scene-resetting job in an artist's unsaved live session. A missing capability is a reason to report a gap and seek an approved alternative before changing tools.

## Revisions and handoff

After a topology edit, repeat weight, shape, UV, normal and motion checks. After renaming bones or nodes, retest all affected clips and rig discovery. After changing materials, repeat comparison renders in Hello. Deliver editable source, texture files, rig and clips, morph and material inventory, GLB, asset permissions, runtime mapping and validation evidence. Identify which decisions still need approval.
