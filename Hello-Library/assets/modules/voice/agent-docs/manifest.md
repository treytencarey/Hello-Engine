---
depends_on: [voip, camera]
conflicts_with: []
exposes: [voice, voice/looked, voice/channels]
keywords: [proximity voice, voice chat, radio, party chat, intercom, channel, distance, stereo]
---

# voice

Voice in a world: each speaker is heard by distance and from the side they stand on, or, between two players sharing a channel (`voice/channels`: a radio, a party, an intercom), at full volume however far apart. It decides this and carries no sound: the engine library's `voip` does, and has two places for it, one entry per writing mod. On the server this mod writes who is sent each voice (`voip/listeners["voice"]`); on each client, how loud each other player plays in each ear (`voip/volume["voice"]`).

It is the one mod that says how a voice reaches a listener. `voip/volume` multiplies its writers' entries, which suits reasons to be quieter (a slider), so another way to be heard is a channel here, which a mod of its own writes (a radio while it is on, a party while its players are in it); `voice` reads nothing else to decide.

## Turning it on

Beside `voip`, on the same entity of the world, on the server:

```lua
commands:spawn({ voip = {}, voice = {}, ChildOf = root })
```

Without `voice`, `voip` has everyone heard everywhere at full volume.

## Components

- `voice = { near, far, side, margin, every }`: server, synced to everyone.

  | Field | Meaning | Default |
  |-------|---------|---------|
  | `near` | metres; full volume this close | 3 |
  | `far` | metres; silent from here on | 20 |
  | `side` | 0 to 1; how much quieter a voice straight to one side is in the other ear, so that ear never falls silent | 0.6 |
  | `margin` | metres past `far` the server still sends a voice, for a player who walks in between two looks | 3 |
  | `every` | seconds between the server's looks | 0.25 |

- `voice/looked = { at }`: server only, on the same entity: when the server last looked.
- `voice/channels = { [<writer>] = "<channel>" }`: on a player, written on the server, synced to everyone (the server half adds the entry to the player's `core/net/sync` while it has channels, and takes it out when they go). Each writer adds and removes only its own entry, by its own name (`["item/radio"] = "radio"`), through `entry("voice/channels"):or_default():and_modify(...)`. A channel is a string; two players share a channel when any entry of one equals any entry of the other. A player with none is heard by distance only.
- It writes the entry `voice` in the library's `voip/listeners` (server, on each participant: a list of players) and `voip/volume` (client, on each other participant: `{ left, right }`), and takes both out when the last `voice` goes. Other mods' entries are left alone.

## What is heard

- **By distance:** 1 within `near`, 0 from `far`, between them the square of the straight line (11.5 m: 0.25), as loudness falls faster at first than a straight line and ends softly.
- **By side:** the ear turned away is lowered by up to `side`, by how far round the speaker is from the listener's right and left. Ahead, behind, above and below have no side, and within half a metre it fades out. The listener's right is their camera's (`camera/lens`): the headset's in VR.
- **By channel:** two players sharing any channel: 1 in each ear, however far apart. One on a channel alone does nothing. Nobody overhears another pair's channel: a third player near one of them hears that one by distance, as ever.
- Walls do not muffle a voice.

## Systems

| Schedule | Set | Purpose |
|----------|-----|---------|
| Update (server), before `voip/server`, every `every` seconds, and at once when a participant arrives or a player's `voice/channels` is added, changed or removed | `voice/listeners` | Each participant's list: the others within `far + margin`, and those sharing a channel with them |
| First (server) | `voice/sync` | On `voice/channels` added (or a changed `core/net/sync`), with a sync table: its entry, from the server; on `voice/channels` removed from a player that stays: the entry goes |
| Update (client), before `voip/client`, every frame while another participant is here | `voice/volume` | Each other participant's volume in each ear, in hundredths, so a still pair changes nothing; 1 in each ear for one sharing a channel with this client's player |
| First (each side), on `voice` removed with none left | `voice/removed` | This mod's entries go |

## Notes

- A newcomer is listed before the relay passes on any frame of theirs, and has a volume before the mixer reads one, so nobody is heard at full volume for a moment as they arrive.
- The client alone decides loudness, so a changed client could hear a voice it is sent at full volume; it is sent none from past `far + margin`.
- `voip` plays in stereo on an engine whose speakers take two channels, else the average of the ears. With a library whose `voip` has no `voip/listeners` and `voip/volume`, this mod changes nothing: everyone hears everyone.

## Files

| File | Purpose |
|------|---------|
| `shared/init.lua` | The defaults, on both sides |
| `shared/channels.lua` | Whether two players share a channel; plain, used by both halves |
| `server/init.lua` | Who is sent a voice; declares the sync of `voice` |
| `client/init.lua` | How loud it is in each ear |
| `tests/test_voice.lua` | The server's suite |
| `tests/test_voice_client.lua` | The client's suite |

## Tests

Both run `--host --headless` from `Hello-Library`, over the library's real `voip`.

`tests/test_voice.lua` (real frames through the relay, read where it sends them on): L1 near sent, far not (no channels) · L2 within the margin, past it · L3 walking in and out; standing still writes nothing · L4 one on a channel; both on one channel 100 m apart, at once, the channels synced; different channels; two writers, one taken out; the channels taken off, their sync entry gone · L5 a newcomer speaking at once, far off, heard by nobody · L6 another mod's list kept and added · L7 a player gone · L8 a hot reload · L9 `voice` taken off.

`tests/test_voice_client.lua` (the library's first-person camera; the samples packed for the speaker): E1 the fade · E2 the side · E3 the listener turns · E4 what plays, ear by ear · E5 a shared channel 100 m off, different channels, a second writer, none · E6 nothing written while still; never a moment without an entry · E7 another mod's entry kept · E8 a hot reload · E9 no camera, no side · E10 `voice` taken off.
