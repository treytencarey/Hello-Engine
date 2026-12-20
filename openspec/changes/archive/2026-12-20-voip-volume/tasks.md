## 1. Who is sent a voice

- [x] 1.1 `voip/server/init.lua`: the relay (:169-232) builds each sender's listeners from its participant's `voip/listeners` (design 1), each once; the header documents the component; taken off when a player is no participant here any more (:152-162)
- [x] 1.2 `voip/tests/test_voip_relay.lua`: one of two listed; two writers' lists added up, once each; an empty list, nobody, the speaker still stamped; no component, everyone; an entry `true` adds nobody and is logged; an observer on a list is sent nothing; silenced and listed, nobody; a listed player who left; a hot reload

## 2. How loud, in each ear

- [x] 2.1 `voip/client/mix.lua` (new): `volume(entries)` (design 2, 3), answering left, right and the names of bad entries; `block(parts, takes, rate)`, where each part is a source's 960-sample block with its starting and ending gains, answering the packed mix (design 6, 7, 8); the sum, clamp, resampling and packing moved from `voip/client/init.lua:371-403`
- [x] 2.2 `voip/client/init.lua`: `["voip/volume"] = {}` beside `voip/participant/local` (:109), taken off with it when a participant goes (:134); the receiving step (:331-334) drops the frames of a participant at 0; the mixer (:366-405) passes each source's gains and drops a buffer after its block down to 0; the speaker opened in stereo (:423); the header documents the component

## 3. Suites and manifest

- [x] 3.1 `voip/tests/test_mix.lua` (new): no entries, two multiplied, a number with a pair, entries past 0 and 1, a string and NaN; a block at gain 1 unchanged in both ears, left only, from 0.8 to 0.7 in a line, two sources on opposite sides, the clamp, the average for one channel, 44,100 Hz
- [x] 3.2 `voip/tests/test_voip_client.lua`: a remote participant gets an empty `voip/volume`, and one already written is kept; at 0 no decoder opens and nothing is written; going to 0 writes one block more and no further; back above 0 primes and plays; muted at volume 1 is silent; an entry removed plays again; a hot reload
- [x] 3.3 Each new case mutation-checked (the fix taken out, the case fails)
- [x] 3.4 `voip/agent-docs/manifest.md`: `exposes`, both components, the relay, Receiving, Playback, the measured cost, an example of each under Use
- [x] 3.5 Two clients by ear: one speaks while the other's entry goes 1 → 0 → 1 and left → right, slowly and at once: no click

Acceptance: from `Hello-Library/assets`, `hello --script modules/voip/tests/test_mix.lua --host --headless`, and the same for `test_voip_client.lua`, `test_voip_panel.lua`, `test_voip_participants.lua`, `test_voip_relay.lua`, `test_voip_silence.lua`, `test_voip_speaking.lua` and `test_base64.lua`: `ALL TESTS PASSED`, no Lua errors in `logs/`. On an engine with the stereo speaker and on one without.
