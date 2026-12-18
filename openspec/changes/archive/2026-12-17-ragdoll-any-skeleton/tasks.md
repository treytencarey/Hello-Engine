## 1. Fixtures

Needs the engine build that reads `Mesh:attribute` and `Assets<SkinnedMeshInverseBindposes>`; check with `hello --version` and a one-line script.

- [x] 1.1 `Hello-Library/assets/modules/avatar/tests/fixtures/`: a skinned four-legged model (`quadruped.gltf`, with an idle clip that holds its rest pose) and a copy drawn twice as wide about its bones (`quadruped_wide.gltf`), plus the generator that writes them, committed beside them.

## 2. The part

- [x] 2.1 `avatar/ragdoll/client/init.lua`: bones from the skin's joints; the per-mesh analysis (dominant joint, joint space, bodies chosen and merged, capsules from the vertices), cached per mesh asset; the fallback to skeleton sizing.
- [x] 2.2 Joints: cone-limited spherical by default, the rig's presets when it is ready, `tune.joints` by bone name. `avatar/ragdoll/palm` and `tune.radius` removed; `shared/init.lua`'s defaults updated (`share`, `min_length`, `max_bodies`, `percentile`, `cone`, `fade`, `joints`).
- [x] 2.3 No `avatar` or rig required: the systems' queries drop them; the fade reads `avatar.fade.out_time` or `tune.fade`. `avatar/client/init.lua`'s attach keeps bringing the rig for a ragdoll entry.

## 3. Suites and documents

- [x] 3.1 `avatar/ragdoll/tests/test_ragdoll.lua`: the existing cases kept on the humanoid fixture (RD1-RD8, with RD1 no longer counting eleven bodies and the palm checks replaced by "no finger bone has a body"); a knee bending about the rig's axis alone.
- [x] 3.2 `avatar/ragdoll/tests/test_ragdoll_any.lua` (headless): the four-legged fixture with no `avatar` goes limp and lies still with no bone under the floor; the wide copy's bodies thicker bone for bone; the analysis time printed and under 50 ms on the Mixamo fixture.
- [x] 3.3 Manifests: `avatar/ragdoll` (components, tuning table, systems, the analysis and its cost), `avatar`, `avatar/rig`.

## 4. The model's own joint limits (added during implementation)

- [x] 4.1 `avatar/ragdoll/client/init.lua`, `shared/plan.lua`: `avatar/ragdoll/joint` on a bone, from the component or else the bone's glTF extras, between `tune.joints` and the rig's presets; hinge limits from the bone's rest (`Plan.fold`, `body.rest`); `Plan.joint` reads either form; `of.limits`. `shared/init.lua`'s `joints` comment.
- [x] 4.2 Fixtures: the hind shins carry a hinge in their extras, and a `crouch` clip (`make_quadruped.js`). `test_ragdoll_any.lua`: AQ6 (the hinges from the extras, from rest when crouched, under `tune.joints` and a mod's component, settled on their axis within their limits), AQ7 (the fold, plain math).
- [x] 4.3 `avatar/ragdoll` manifest: the component, a Joints section, a Blender example.

## 5. Mod standard (found in review)

- [x] 5.1 `avatar/ragdoll/client/init.lua`: the plans in a Lua resource (`avatar/ragdoll/plans`, made in `avatar/ragdoll/init`); no table keyed by entity and no hand walk up `ChildOf` (bones by name, `iter_ancestors`); component names written out where used; `held.rest` kept from an earlier start through a reload.
- [x] 5.2 `test_ragdoll_any.lua`: AQ8, the client file reloaded while two bodies lie limp (as many bodies again, none kept or doubled; the plan not analysed again; `held.rest` kept). Manifest: the resource, the reload, bones by name.

Acceptance: the master's `ragdoll-any-skeleton` scenarios and the `avatar-ragdoll` library scenarios pass; every `avatar`, `avatar/*`, `vr/avatar` and `player` suite still passes with no Lua errors. Validate from `Hello-Library/`: `hello --script modules/avatar/ragdoll/tests/test_ragdoll.lua --host --headless`, `hello --script modules/avatar/ragdoll/tests/test_ragdoll_any.lua --host --headless`, then the other avatar and player suites.
