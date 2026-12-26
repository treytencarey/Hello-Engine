-- hide_head's server half. The mod works on the owner's client alone, but a game adds it on the
-- server, and the server learns its sync (to the owner alone) only from a half of its own.

return {
    ["core/net/sync"] = {
        authority = "server",
        target = "owner",
    },
}
