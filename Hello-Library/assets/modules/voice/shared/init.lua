-- Voice in a world: each speaker is heard by distance and from their side, or at full volume
-- between two players sharing a channel (`voice/channels`), however far apart. It decides this and
-- no more: the library's `voip` carries the sound. The server says who is sent each voice
-- (server/init.lua), and each client how loud it plays in each ear (client/init.lua).
--
-- voice = {
--     near = <metres: full volume this close>,
--     far = <metres: silent from here on>,
--     side = <0 to 1: how much quieter a voice straight to one side is in the other ear>,
--     margin = <metres past `far` the server still sends a voice, for who walks in before it looks again>,
--     every = <seconds between the server's looks at who is near whom>,
-- }
--     on an entity of the world, beside `voip`; server, synced to everyone
-- voice/looked = { at }   server only: when it last looked (the server's time)
-- voice/channels = { [<writer>] = "<channel>" }
--     on a player, server, synced to everyone: each writer (a radio, a party, an intercom) adds
--     and removes only its own entry

return {
    defaults = {
        voice = { near = 3, far = 20, side = 0.6, margin = 3, every = 0.25 },
    },
}
