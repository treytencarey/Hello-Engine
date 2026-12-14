## Context

At `dd25ff6`, `transform/follow` writes `translation = undo * offset` with `undo` the inverse of the parent's rotation (`transform/follow/init.lua:27-31`); propagation then scales it by the parent's scale. Its manifest says both "world space" (`agent-docs/manifest.md:15`) and "a scaled parent scales the offset" (:42). Followers: the eyes of `camera/3d`, `camera/2d` and the `camera/vr` mirror, whose offsets are world space, and `scope/portal/view`'s label, whose offset is read from the portal's local bounds (`scope/portal/view/client/init.lua:488-500`).

## Decisions

- **Undo the scale in `transform/follow`.** Translation becomes `(undo * offset) / scale`, per axis, with `scale` the parent's `Transform.scale`; an axis of zero scale gives 0. Dividing in each caller would repeat the correction and leave the component's contract false; an opt-in field would keep a behaviour only the label relies on.
- **The portal label converts its own height** by the portal's world scale (its `GlobalTransform` scale's y), the one caller that relied on the old placement.
- **Out of scope:** the follower's own size under a scaled parent, and a non-root parent's one-frame lag.

## Risks

A world that tuned a camera offset by eye on a scaled carrier sees the eye move; the manifest names the change.
