---
depends_on: [sidebar, sidebar/panel, ui/style, vr/avatar, vr/avatar/debug]
conflicts_with: []
exposes: [vr/avatar/panel, vr/avatar/panel/state, vr/avatar/panel/button, vr/avatar/panel/view, vr/avatar/panel/status, vr/avatar/panel/toggle, vr/avatar/panel/measure, vr/avatar/panel/seat]
keywords: [avatar, vr, debug, panel, skeleton, calibration, height, seated]
---

# vr/avatar/panel

The Avatar panel, in the sidebar of this client's own player in VR: how the body's tracking stands (the rig found, its unmapped roles, the head's and hands' tracking), the player's height measured into `vr/avatar/calibration`, a "Seated" switch that raises the tracking space (`camera/vr/lift`) so a seated player stands, and switches for `vr/avatar/debug` on this client's own player. `player/vr` adds it with the other VR tools and takes it off when VR ends. Local UI: never synced (the calibration it writes is `vr/avatar`'s, synced from this client; the lift is `camera/vr`'s, never synced).

## Components

- `vr/avatar/panel = { interval, width }` on the local player. `interval` (0.25 s) is how often an open panel refreshes, `width` (300) its pixels.
- `vr/avatar/panel/state = { open, skeleton, targets, poles, others, measure_at, seated }` on the player: whether the panel is open, the switches, when a measurement under way is taken (seconds of the app's clock; `false` when none), and whether "Seated" is on (not kept between sessions). Kept on the carrier so the panel stays open through this mod's reload.
- `vr/avatar/panel/button = {}`: its button in the sidebar's bar ("Avatar", `icons/vr.png`, order 3).
- `vr/avatar/panel/view = { next }`: the open panel (`sidebar/panel`), and when it next refreshes.
- `vr/avatar/panel/status = { line }`: a status line (1 the rig, 2 its unmapped roles, 3 the tracking, 4 the calibration: the countdown, the height and scale, or "Uncalibrated: scale 1"; 5 "Seated: view raised <y> m" or "Standing").
- `vr/avatar/panel/toggle = { part }`: a switch (`skeleton`, `targets`, `poles` or `others`, labelled "Other players"), drawn `accent` while on.
- `vr/avatar/panel/measure = {}`: the "Measure height" button. A click starts a 3 s countdown to stand up straight.
- `vr/avatar/panel/seat = {}`: the "Seated" switch, drawn `accent` while on. A click flips `seated` in the state.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| First | `vr/avatar/panel/init` | On the panel added, or its state stripped: a closed state with every switch off |
| Update | `vr/avatar/panel/add_button` | On a new bar or the panel on an owned player: its button in the bar |
| Update | `vr/avatar/panel/restore` | A new button whose panel was open before a reload opens again, by the path a click takes |
| Update | `vr/avatar/panel/open` | Its button opened: the panel in the sidebar's container, state `open` |
| Update | `vr/avatar/panel/close` | Its button, still here, closed: the panel despawned, state closed |
| Update, after `vr/avatar/panel/close` | `vr/avatar/panel/refresh` | Timed, while open: the status lines, the Measure button, the Seated switch and the debug switches, spawned once and rewritten in place; a click on a switch flips it in the state, a click on Measure sets `measure_at` 3 s ahead |
| Update | `vr/avatar/panel/measure` | Timed, while a measurement is under way. When `measure_at` passes: the headset's height above the body's floor (`vr/avatar/pose/live`'s head, the model's offset and the body's scale) is `height`, and `height` over the rig's `eye_height` at the size the world draws the model is `scale`, written as `vr/avatar/calibration` on the player; out of 0.5 to 2.5 m or 0.5 to 2, nothing is written and a line is printed |
| First | `vr/avatar/panel/seat` | On the state changing or the panel removed. `seated` on with no lift: `camera/vr/lift.y` = the standing eye height (the calibration's `height`, or the rig's `eye_height` at the size the world draws the model) less the headset's height above the body's floor now; under 0.1 m or over 1.2 m, or with no tracked body or no `camera/vr`, nothing is written, a line is printed and `seated` goes off. `seated` off: the lift is taken off, and so it is when the panel goes (this mod adds it, so it takes it off) |
| First | `vr/avatar/panel/apply` | On the switches changing or the panel removed: `vr/avatar/debug` on the player set to the switches (`others` included), or taken off with every part off ("Other players" alone draws nothing) and once the panel is gone (this mod adds it, so it takes it off) |

## Notes

- The measurement is the headset's height above the floor because `camera/vr.height` puts the tracking floor at the body's floor. Measuring seated takes the seated height; measuring with "Seated" on takes the raised one, the standing height it was raised to.
- The lift is measured once, when the switch goes on. A calibration made afterwards does not change it: switch off and on again.
- Suite: `tests/test_avatar_panel.lua`, headless, by real clicks: the status, the switches on every avatar and one arriving later, all off, the measurement's countdown and calibration, "Seated" refused at standing height, raising the rig and taken off again, kept through a reload and gone with the panel, a reload while open, and the panel taken off.
