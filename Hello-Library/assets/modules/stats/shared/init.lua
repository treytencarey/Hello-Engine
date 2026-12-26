-- stats' shared half: its defaults, on both sides, so a `stats` a client is given before the
-- server's arrives (a suite, a game with no server half) is whole too. The server holds the stats
-- (`server/`); the owner's client predicts its own (`client/`).

return {
    defaults = {
        stats = { rebase = 1, snap = 2, ease = 0.2, of = {} },
    },
}
