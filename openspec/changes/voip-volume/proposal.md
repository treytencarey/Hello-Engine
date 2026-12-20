Implements hello-plans:voip-volume

## Why

`voip` plays every other participant at full volume, in the middle, and its server sends every voice to every client. A game can't make a voice fade with distance, come from a side, or carry further for two players who share a channel, and a modified client can listen to anyone in the world. The only controls are the player's own mute (`voip/participant/local.local_muted`), which is on or off, and the server's silence, which is for everyone.

## What Changes

- `voip/listeners = { [<writer>] = { <player>, ... } }` on a participant, on the server, never synced. The relay sends their voice to the players on any list, and to no one else. With no entry, to everyone, as today.
- `voip/volume = { [<writer>] = <0..1> | { left, right } }` on a remote participant's replica, on the listener's client, never synced. Each mod writes and removes its own entry, as askers do in `avatar/hands`. The participant plays at the product of the entries in each ear, and at full volume with none.
- At 0 in both ears, their frames are dropped before decoding.
- A change is spread over one 20 ms block, so it makes no click.
- The speaker opens in stereo where the engine has it (`Speakers`' `channels = 2`), and plays the average of both ears where it doesn't.
- Additive: a world that writes neither hears what it hears today. Mute, silence, the speaking sign and the panel are unchanged.

## Impact

`Hello-Library/assets/modules/voip/`: both halves, a new stateless file `client/mix.lua`, the manifest and the suites. The stereo speaker is an engine change that comes first; nothing here fails without it.
