-- pass_through's server half: the work is in `shared/`; this half syncs the component to every
-- client, as each client's copy of every body needs the groups for its own body to miss them.

return {
    ["core/net/sync"] = {
        authority = "server",
    },
}
