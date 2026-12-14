-- The server half: `avatar` is added by the server (`player`) and its tuning crosses to every client.
-- `avatar/hands` is each client's own and never crosses.
return {
    ["core/net/sync"] = {
        authority = "server",
    },
}
