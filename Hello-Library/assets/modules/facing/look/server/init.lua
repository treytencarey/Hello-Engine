-- The server decides which way a character faces: the variant it carries is synced, with its
-- tuning (the server's value crosses whole).

return {
    ["core/net/sync"] = {
        authority = "server",
    },
}
