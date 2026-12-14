Implements hello-plans:avatar-hand-reach

## Why

A game that puts something in a player's hand needs the arm to hold it and the fingers to close round it, on desktop as in VR, with one hand or two. The library has the IK that poses an arm to a hand point and the finger curls, but both live under `vr/avatar` and take their input only from a tracked headset. Desktop players must load no mod under `vr/`, so they cannot use them at all.

## What Changes

- **New `avatar`**: the posable body, not VR.
  - `avatar/hands = { [<asker>] = { priority, left?, right? } }`: keyed standing requests on a body. Each hand is `{ p?, r?, elbow?, curl?, pose? }` in the body's own space. Per hand, the highest-priority entry giving a place (`p`, `r`, `elbow`) places it, and the highest-priority entry giving fingers (`curl` or `pose`) closes them. Ties go to the asker's name in order. Each asker writes and removes its own key. The library never syncs it.
  - `avatar = { max_stretch, elbow, fade, detail }`: the tuning, moved from `vr/avatar`.
  - `avatar/rig`, `avatar/arms`, `avatar/fingers`: `vr/avatar/rig`, `vr/avatar/arms` and `vr/avatar/fingers`, moved and renamed with their tuning.
    - The arms take the winning place. An `elbow` direction replaces the computed pole.
    - The fingers take the winning curls (thumb to pinky, 0 to 1), or a **hand pose**: `pose = "<path to a posed model>"`, a one-frame model of the same skeleton whose bones below the hand give each finger segment's rotation.
  - `avatar/solver`: the hand weights (fading as entries come and go), `posed`, `size` and `floor`. Set `avatar/torso` runs before the arms.
  - Attach: the rig and the parts come with the first hand entry, so a body with none pays for no rig.
- **`vr/avatar`** keeps the headset's part: the synced pose, head, spine (joining `avatar/torso`), legs, calibration, `hide_head`, panel and debug. On every client it writes `avatar/hands["vr/avatar"]` at priority 10 from the pose: each tracked controller's place and its trigger and grip curls. It no longer adds a rig or the arm and finger parts, and `vr/avatar/solver` keeps only `w_head` and `w_legs`.
- **`player`** adds `avatar` with itself on every player and removes it with itself. `player/vr` is unchanged.
- **BREAKING:** `vr/avatar/rig`, `vr/avatar/arms`, `vr/avatar/fingers` and their components are renamed under `avatar/`. `vr/avatar.max_stretch`, `elbow` and `fade` move to `avatar`. A world that tuned them renames them.

## Capabilities

### New Capabilities

None here: the contract (`avatar-hands`) is specified in hello-plans:avatar-hand-reach.

### Modified Capabilities

None.

## Impact

- New `Hello-Library/assets/modules/avatar/` (client, shared, `rig/`, `arms/`, `fingers/`, tests, agent-docs).
- `vr/avatar/client/init.lua`, `vr/avatar/shared/init.lua`, `vr/avatar/spine/init.lua`, `vr/avatar/legs/init.lua`, `vr/avatar/debug`, `vr/avatar/panel`, and their manifests and suites. `vr/avatar/rig`, `arms` and `fingers` are deleted after the move.
- `player/server/init.lua` and the `player` manifest.
