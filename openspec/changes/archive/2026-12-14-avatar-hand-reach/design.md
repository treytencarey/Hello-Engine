## Context

At `e01f811`:

- Attach adds `vr/avatar/rig`, the solver, four parts and `lod` on a tracked pose only (`vr/avatar/client/init.lua:229-262`). The solver fades the weights from the pose's confidence and works out size and floor (:296-367).
- `vr/avatar/arms` reaches `pose.cl`/`pose.cr` (`arms/init.lua:196-197`). Its pole needs the shoulder, the hand and the frame from `pose.by` (:31-46, :190), never the head.
- `vr/avatar/fingers` curls from the pose's `fl`/`fr`.
- `vr/avatar/rig` depends only on `animation`.
- `animation/clip` has no bone masks.

## Decisions

- **Move the posable body out of `vr/`.** The rig finder, IK, pole, grip axes, forearm twist and curls have nothing VR in them, only their input does. Desktop players may load nothing under `vr/`. A copy in a desktop mod would drift from the original, so the parts move to `avatar` and the headset becomes one asker.
- **Keyed requests with a priority, in two groups per hand.** This is the standard's request-entry form (as `camera/view`). The place and the fingers compete separately, so VR keeps a hand's place while a game closes its fingers round an item. VR asks at 10, so a game's default 0 never moves a tracked hand.
- **The place has the VR pose's form**, so `vr/avatar` copies `cl`/`cr` across unchanged and `grip_axes` serves both.
- **The elbow hint** is a direction in body space replacing the computed pole for that arm. Two hands on a box want the elbows out, which the hand's place cannot say.
- **Hand poses are posed models, not clips.** `animation/clip` has no masks, so a hand clip would play over the whole body. `avatar/fingers` loads the model once, matches its bones below the hand to the rig's finger handles by name, and caches their local rotations in its Lua resource, keyed by path (state that belongs to no entity). A pose overrides `curl`, weighted by the hand's weight. Bones it does not name keep the clip.
- **`player` adds `avatar`.** VR and games both need it, so neither may own it. A `base` won't do either, because the standard allows one child per base on an entity. The rig comes only with a hand entry, so the cost on a desktop player is one client component.
- **The solver splits.** `avatar/solver` holds `w_hand_l`, `w_hand_r`, `posed`, `size` and `floor`. `vr/avatar/solver` keeps `w_head` and `w_legs`. Calibration grows the top node in `vr/avatar` before `avatar` reads the size.
- **Order.** `avatar` declares the set `avatar/torso` before `avatar/arms`. `vr/avatar/spine` joins it. `avatar` never names a `vr/` mod.

## Risks / Trade-offs

- The rename breaks a world that tuned the old names. The manifests say so.
- A pose model from another skeleton matches no bones and changes nothing. The manifest says a pose must come from the body's own skeleton.
- Every player carries `avatar`: client config with no rig until a hand is asked for.

## Migration

The move and the rename land in one step, since `vr/avatar`'s spine and legs read the rig under its new name.
