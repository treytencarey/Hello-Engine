## 1. transform/follow

- [x] 1.1 `transform/follow/init.lua`: the follower's translation is the offset turned by the parent's rotation undone, divided by the parent's `Transform.scale` per axis (zero scale gives 0).
- [x] 1.2 Manifest: `offset` world space under any parent scale; the "scale is not undone" note replaced by the change.
- [x] 1.3 `transform/follow/tests/test_follow.lua`: a parent at (1, 0, 0), turned a quarter about Y and scaled 0.5, with `offset = { 0.3, 2, 0 }`: the follower at (1.3, 2, 0) with world rotation the identity; the unscaled cases unchanged.

## 2. scope/portal/view

- [x] 2.1 `scope/portal/view/client/init.lua`: the label's height (local top + 0.5 m) converted to world space by the portal's world scale before it is written as `offset`.
- [x] 2.2 Manifest: the label's offset described in world space.
- [x] 2.3 Suite: a label over a portal scaled 2 whose drawn top is 1 m up in its own units stands 2.5 m above the portal in world space.

## 3. camera/3d

- [x] 3.1 `camera/3d/tests/test_camera_3d.lua`: an eye on a carrier scaled 0.85 with `camera/3d.offset = { 0, 0.66, 0.075 }` sits at the carrier's world position plus that offset.

- Acceptance: the store's `follow-offset` scenarios pass, and every `transform/follow`, `camera/**` and `scope/portal/**` suite passes. Validate with `hello --script <suite> --host --headless` from `Hello-Library/` for each suite.
