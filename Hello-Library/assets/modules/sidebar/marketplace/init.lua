-- A sidebar panel, "Marketplace", listing the mods of public repositories as the Hello Site lists
-- them: keyword pills, a page of mods at a time with "Load more", and a mod's manifest inside the
-- panel with a Back row. It reads the Site's public routes through `core/http` on the carrier, so it
-- holds no key, has no server half and syncs nothing. Every address is built from `url` and the
-- panel's own typed values, each percent-encoded.
--
-- sidebar/marketplace = {
--     url = <the Site's marketplace routes, ".../api/marketplace">,
--     width = <panel width in pixels>,
--     page_size = <mods asked for per page>,
-- }
--
-- sidebar/marketplace/state = {
--     open = <whether the panel is open>,
--     keyword = <the chosen pill's keyword; absent for "all">,
--     detail = { repo, module_root, slug }, <the mod whose manifest is shown; absent for the list>
-- }
--
-- sidebar/marketplace/button = {}
--
-- sidebar/marketplace/view = {
--     mods = { { repo, module_root, slug, summary } },
--     has_more = <whether the Site holds more>,
--     offset = <offset of the last page asked for>,
--     error = <what the Site or the request said went wrong; absent when nothing did>,
-- }
--
-- sidebar/marketplace/row = {
--     index = <position among the rows>,
--     kind = <"mod", "more", "note" or "back">,
-- }
--
-- sidebar/marketplace/pill = {
--     keyword = <the keyword it chooses; absent for "all">,
-- }
--
-- core/http answers, on the carrier: sidebar/marketplace/keywords, sidebar/marketplace/page and
-- sidebar/marketplace/record.

local On = require("bevy::ecs::prelude::On")
local Pointer = require("bevy::picking::prelude::Pointer")
local Click = require("bevy::picking::prelude::Click")
local json = require("modules/core/dkjson.lua")

-- RFC 3986's unreserved characters stay; every other byte is written as %XX.
local function encode(text)
    return (text:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function page_url(base, keyword, offset, limit)
    local query = string.format("offset=%d&limit=%d", math.floor(offset), math.floor(limit))
    if keyword ~= nil then
        query = "keyword=" .. encode(keyword) .. "&" .. query
    end
    return base .. "/mods?" .. query
end

local function record_url(base, detail)
    return base .. "/mod?repo=" .. encode(detail.repo) .. "&module_root=" .. encode(detail.module_root)
        .. "&slug=" .. encode(detail.slug)
end

-- An answer's body as JSON, or nil. The explicit nil metatables keep dkjson's tables plain.
local function decoded(answer)
    if type(answer.body) ~= "string" or answer.body == "" then return nil end
    local value = json.decode(answer.body, 1, nil, nil, nil)
    if type(value) ~= "table" then return nil end
    return value
end

-- What went wrong with an answer, or nil: the Site's own `error`, else the request's, else its status.
local function failure(answer, body)
    if answer.status == 200 and body ~= nil then return nil end
    if body ~= nil and type(body.error) == "string" and body.error ~= "" then return body.error end
    if type(answer.error) == "string" and answer.error ~= "" then return answer.error end
    return "HTTP " .. tostring(answer.status)
end

-- What the panel keeps through a reload lives on the carrier, which a reload leaves alone, while
-- everything this mod spawned goes. `sidebar` taken off the carrier takes this state with it, as a
-- part of its name, and leaves the carrier: a closed panel starts again.
app:add_systems(First, {
    Query[{
        added = { "sidebar/marketplace" },
        optional = { "sidebar/marketplace/state" },
    }],
    Query[{
        removed = { "sidebar/marketplace/state" },
        with = { "sidebar/marketplace" },
    }],
    Commands,
}, function(carriers, stripped, commands)
    for _, e in ipairs(carriers:iter()) do
        if not e:has("sidebar/marketplace/state") then
            commands:entity(e:id()):insert({ ["sidebar/marketplace/state"] = { open = false } })
        end
    end
    for _, e in ipairs(stripped:iter()) do
        commands:entity(e:id()):try_insert({ ["sidebar/marketplace/state"] = { open = false } })
    end
end):in_set("sidebar/marketplace/init")

-- `sidebar/marketplace` taken off an entity that stays: its asks leave `core/http`, which takes
-- their answers. `core/http` goes too when nothing else asks through it, as this mod added it.
app:add_systems(First, {
    Query[{ removed = { "sidebar/marketplace" } }],
    Query[{ with = { Mut["core/http"] } }],
    Commands,
}, function(removed, asking, commands)
    local gone = {}
    for _, e in ipairs(removed:iter()) do
        gone[#gone + 1] = e:id()
    end
    for _, e in ipairs(asking:iter_many_mut(gone)) do
        local http = e:get_mut("core/http")
        http["sidebar/marketplace/keywords"] = nil
        http["sidebar/marketplace/page"] = nil
        http["sidebar/marketplace/record"] = nil
        if next(http) == nil then
            commands:entity(e:id()):try_remove("core/http")
        end
    end
end):in_set("sidebar/marketplace/removed")

-- The button goes in the bar for an owned carrier of the panel: on a new bar (the sidebar built
-- or reloaded), and on the panel itself (added, given to this client, or this mod reloaded).
app:add_systems(Update, {
    Query[{ with = { "sidebar/marketplace" } }],
    Query[{ with = { "sidebar/bar" } }],
    Query[{ with = { "sidebar/marketplace/button" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(carriers, bars, buttons, own, commands)
    local bar = bars:iter()[1]
    if bar == nil or not buttons:is_empty() then return end
    for _, n in ipairs(own:iter()) do
        for _, _ in ipairs(carriers:iter_many(n:get("core/net/owns"))) do
            commands:spawn({
                ["sidebar/button"] = { icon = "icons/marketplace.png", title = "Marketplace", order = 4 },
                ["sidebar/marketplace/button"] = {},
                ChildOf = bar:id(),
            })
            return
        end
    end
end):in_set("sidebar/marketplace/add_button"):run_if({
    Query[{ added = { "sidebar/bar" } }],
    Query[{
        ["or"] = {
            added = { "sidebar/marketplace", "core/net/owner" },
            changed = { "core/net/owner" },
        },
        with = { "sidebar/marketplace", "core/net/owner" },
    }],
}, function(new_bars, new_carriers)
    return not new_bars:is_empty() or not new_carriers:is_empty()
end)

-- A new button that was open before a reload opens again, by the path a click takes. It waits for the
-- sidebar to make it an icon: an icon drawn active reacts to `sidebar/button/open` on a node.
app:add_systems(Update, {
    Query[{
        added = { "Node" },
        with = { "sidebar/marketplace/button" },
    }],
    Query[{ with = { "sidebar/marketplace", "sidebar/marketplace/state" } }],
    Query[{ with = { "sidebar/button/open" } }],
    Commands,
}, function(icons, carriers, open_buttons, commands)
    for _, icon in ipairs(icons:iter()) do
        local carrier = carriers:iter()[1]
        local state = carrier and carrier:get("sidebar/marketplace/state")
        if state ~= nil and state.open then
            local order = 0
            for _, o in ipairs(open_buttons:iter()) do
                order = math.max(order, o:get("sidebar/button/open").order)
            end
            commands:entity(icon:id()):insert({ ["sidebar/button/open"] = { order = order + 1 } })
        end
    end
end):in_set("sidebar/marketplace/restore")

app:add_systems(Update, {
    Query[{
        added = { "sidebar/button/open" },
        with = { "sidebar/marketplace/button" },
    }],
    Query[{ with = { "sidebar/container" } }],
    Query[{ with = { "sidebar/marketplace", Mut["sidebar/marketplace/state"] } }],
    Commands,
}, function(opened, containers, carriers, commands)
    for _, _ in ipairs(opened:iter()) do
        local container = containers:iter()[1]
        local carrier = carriers:iter_mut()[1]
        if container ~= nil and carrier ~= nil then
            local config = carrier:get("sidebar/marketplace")
            commands:spawn({
                ["sidebar/panel"] = { width = config.width },
                ["sidebar/marketplace/view"] = { mods = {}, has_more = false, offset = 0 },
                ChildOf = container:id(),
            })
            if not carrier:get("sidebar/marketplace/state").open then
                carrier:get_mut("sidebar/marketplace/state").open = true
            end
        end
    end
end):in_set("sidebar/marketplace/open")

-- Only a button still here closing is someone closing the panel. A reload takes the button too, and
-- its edge comes the same: that closes nothing, because the panel is to come back. Closed, the
-- panel starts again on "all" and the list.
app:add_systems(Update, {
    Query[{
        removed = { "sidebar/button/open" },
        with = { "sidebar/marketplace/button" },
    }],
    Query[{ with = { "sidebar/marketplace/button" } }],
    Query[{ with = { "sidebar/marketplace/view" } }],
    Query[{ with = { Mut["sidebar/marketplace/state"] } }],
    Commands,
}, function(closed, buttons, views, states, commands)
    local ids = {}
    for _, b in ipairs(closed:iter()) do
        ids[#ids + 1] = b:id()
    end
    for _, _ in ipairs(buttons:iter_many(ids)) do
        for _, view in ipairs(views:iter()) do
            commands:entity(view:id()):try_despawn()
        end
        for _, row in ipairs(states:iter_mut()) do
            row:get_mut("sidebar/marketplace/state"):set_if_neq({ open = false })
        end
    end
end):in_set("sidebar/marketplace/close")

-- Each ask is a `core/http` entry on the carrier, named after the answer it wants, and stands while
-- the panel is open, so a reload finds it answered. `core/http` asks an entry once: one whose
-- address the panel no longer wants is taken out first, and the new one is written once its answer
-- has gone, the next frame. While the panel is open with no view (a reload rebuilding it), nothing
-- is touched.
app:add_systems(Update, {
    Query[{
        with = { "sidebar/marketplace", "sidebar/marketplace/state" },
        optional = {
            "core/http",
            "sidebar/marketplace/keywords",
            "sidebar/marketplace/page",
            "sidebar/marketplace/record",
        },
    }],
    Query[{ with = { "sidebar/marketplace/view" } }],
    Commands,
}, function(carriers, views, commands)
    local view = views:iter()[1]
    for _, carrier in ipairs(carriers:iter()) do
        local state = carrier:get("sidebar/marketplace/state")
        if view ~= nil or not state.open then
            local config = carrier:get("sidebar/marketplace")
            local held = carrier:has("core/http") and carrier:get("core/http") or {}
            local wanted = {}
            if state.open then
                local shown = view:get("sidebar/marketplace/view")
                wanted["sidebar/marketplace/keywords"] = config.url .. "/keywords"
                wanted["sidebar/marketplace/page"] = page_url(config.url, state.keyword, shown.offset, config.page_size)
                if state.detail ~= nil then
                    wanted["sidebar/marketplace/record"] = record_url(config.url, state.detail)
                end
            end
            local changes = {}
            for _, name in ipairs({ "sidebar/marketplace/keywords", "sidebar/marketplace/page", "sidebar/marketplace/record" }) do
                local entry = held[name]
                if entry ~= nil and entry.url ~= wanted[name] then
                    changes[name] = false
                elseif entry == nil and wanted[name] ~= nil and not carrier:has(name) then
                    changes[name] = { url = wanted[name], method = "GET" }
                end
            end
            if next(changes) ~= nil then
                commands:entity(carrier:id()):entry("core/http"):or_default():and_modify(function(http)
                    for name, change in pairs(changes) do
                        if change then
                            http[name] = change
                        else
                            http[name] = nil
                        end
                    end
                end)
            end
        end
    end
end):in_set("sidebar/marketplace/ask"):after("sidebar/marketplace/close"):run_if({
    Query[{ changed = { "sidebar/marketplace/view" } }],
    Query[{ removed = { "sidebar/marketplace/view" } }],
    Query[{ changed = { "sidebar/marketplace/state" } }],
    Query[{
        changed = { "core/http" },
        with = { "sidebar/marketplace" },
    }],
    Query[{
        ["or"] = {
            removed = {
                "sidebar/marketplace/keywords",
                "sidebar/marketplace/page",
                "sidebar/marketplace/record",
            },
        },
    }],
}, function(views, closed, states, asks, cleared)
    return not views:is_empty() or not closed:is_empty() or not states:is_empty() or not asks:is_empty()
        or not cleared:is_empty()
end)

-- A page answered for the address the view asks for is added after the mods held before its
-- offset. Folding it again gives the same list, so a rebuilt view reads the standing answer.
app:add_systems(Update, {
    Query[{
        with = { "sidebar/marketplace", "sidebar/marketplace/state", "core/http", "sidebar/marketplace/page" },
    }],
    Query[{ with = { Mut["sidebar/marketplace/view"] } }],
}, function(carriers, views)
    local carrier = carriers:iter()[1]
    local view = views:iter_mut()[1]
    if carrier ~= nil and view ~= nil then
        local config = carrier:get("sidebar/marketplace")
        local state = carrier:get("sidebar/marketplace/state")
        local entry = carrier:get("core/http")["sidebar/marketplace/page"]
        local answer = carrier:get("sidebar/marketplace/page")
        local shown = view:get("sidebar/marketplace/view")
        if entry ~= nil and answer.status ~= nil and #shown.mods >= shown.offset
            and entry.url == page_url(config.url, state.keyword, shown.offset, config.page_size) then
            local body = decoded(answer)
            local problem = failure(answer, body)
            local mods = {}
            for i = 1, shown.offset do
                mods[i] = shown.mods[i]
            end
            if problem == nil then
                for _, m in ipairs(type(body.mods) == "table" and body.mods or {}) do
                    if type(m) == "table" and type(m.repo) == "string" and type(m.module_root) == "string"
                        and type(m.slug) == "string" then
                        mods[#mods + 1] = {
                            repo = m.repo,
                            module_root = m.module_root,
                            slug = m.slug,
                            summary = type(m.summary) == "string" and m.summary or "",
                        }
                    end
                end
            end
            view:get_mut("sidebar/marketplace/view"):set_if_neq({
                mods = mods,
                has_more = problem == nil and body.has_more == true,
                offset = shown.offset,
                error = problem,
            })
        end
    end
end):in_set("sidebar/marketplace/receive"):after("sidebar/marketplace/ask"):run_if({
    Query[{ changed = { "sidebar/marketplace/page" } }],
    Query[{ added = { "sidebar/marketplace/view" } }],
}, function(answered, views)
    return not answered:is_empty() or not views:is_empty()
end)

-- The rows and pills are spawned again on each change; there are a page or a few of them. The list
-- is row 1, a note holding the pills, then a row per mod, then a note and "Load more" as they apply.
-- A mod's detail is row 1, Back, and row 2, a note holding its record.
app:add_systems(Update, {
    Query[{ with = { "sidebar/marketplace/view", Mut["sidebar/panel"] } }],
    Query[{
        with = { "sidebar/marketplace", "sidebar/marketplace/state" },
        optional = {
            "core/http",
            "sidebar/marketplace/keywords",
            "sidebar/marketplace/page",
            "sidebar/marketplace/record",
        },
    }],
    Query[{ with = { "sidebar/panel/scroll" } }],
    Query[{ with = { "sidebar/marketplace/row" } }],
    Commands,
}, function(views, carriers, scrolls, shown_rows, commands)
    local view = views:iter_mut()[1]
    local carrier = carriers:iter()[1]
    local parts = view and scrolls:iter_descendants(view:id()) or {}
    local scroll = scrolls:iter_many(parts)[1]
    if carrier ~= nil and scroll ~= nil then
        local config = carrier:get("sidebar/marketplace")
        local state = carrier:get("sidebar/marketplace/state")
        local held = carrier:has("core/http") and carrier:get("core/http") or {}
        local list = view:get("sidebar/marketplace/view")

        for _, old in ipairs(shown_rows:iter_many(parts)) do
            commands:entity(old:id()):despawn()
        end

        local count = 0
        local function row(kind, background, hover)
            count = count + 1
            local spawned = commands:spawn({
                ["sidebar/marketplace/row"] = { index = count, kind = kind },
                Button = {},
                Node = {
                    width = { Percent = 100 },
                    flex_shrink = 0,
                    flex_direction = "Column",
                    row_gap = { Px = 2 },
                    padding = { left = { Px = 8 }, right = { Px = 8 }, top = { Px = 6 }, bottom = { Px = 6 } },
                },
                ["ui/style"] = { background = background, hover = hover },
                ChildOf = scroll:id(),
            })
            if kind ~= "note" then
                spawned:observe(On[Pointer[Click]], {
                    Query[{ with = { "sidebar/marketplace/row" } }],
                    Query[{ with = { Mut["sidebar/marketplace/state"] } }],
                    Query[{ with = { Mut["sidebar/marketplace/view"] } }],
                }, function(event, clicked, states, open_views)
                    local slot = clicked:get(event.entity)
                    local holder = states:iter_mut()[1]
                    local open = open_views:iter_mut()[1]
                    if slot ~= nil and holder ~= nil and open ~= nil then
                        local data = slot:get("sidebar/marketplace/row")
                        local showing = open:get("sidebar/marketplace/view")
                        if data.kind == "mod" then
                            local m = showing.mods[data.index - 1]
                            if m ~= nil then
                                holder:get_mut("sidebar/marketplace/state").detail = {
                                    repo = m.repo,
                                    module_root = m.module_root,
                                    slug = m.slug,
                                }
                            end
                        elseif data.kind == "back" then
                            holder:get_mut("sidebar/marketplace/state").detail = nil
                        elseif data.kind == "more" and showing.has_more and showing.offset < #showing.mods then
                            open:get_mut("sidebar/marketplace/view").offset = #showing.mods
                        end
                    end
                end)
            end
            return spawned:id()
        end
        local function line(parent, text, role, size)
            commands:spawn({
                Text = { text = text },
                TextFont = { font_size = size },
                ["ui/style"] = { text = role },
                ChildOf = parent,
            })
        end

        if state.detail ~= nil then
            line(row("back", "row_alt", "row_hover"), "Back", "accent", 12)
            local note = row("note", "row_bg", nil)
            local entry = held["sidebar/marketplace/record"]
            local answer = carrier:has("sidebar/marketplace/record") and carrier:get("sidebar/marketplace/record") or nil
            if entry == nil or answer == nil or answer.status == nil or entry.url ~= record_url(config.url, state.detail) then
                line(note, "Loading...", "text_dim", 12)
            else
                local body = decoded(answer)
                local problem = failure(answer, body)
                if problem ~= nil then
                    line(note, problem, "text_bad", 11)
                else
                    line(note, tostring(body.slug or state.detail.slug), "text", 14)
                    line(note, tostring(body.repo or state.detail.repo) .. " " .. tostring(body.module_root or state.detail.module_root), "text_dim", 10)
                    local words = {}
                    for _, w in ipairs(type(body.keywords) == "table" and body.keywords or {}) do
                        if type(w) == "string" then words[#words + 1] = w end
                    end
                    if #words > 0 then
                        line(note, table.concat(words, ", "), "accent", 10)
                    end
                    line(note, type(body.manifest) == "string" and body.manifest or "", "text", 11)
                end
            end
        else
            local pills = row("note", "row_bg", nil)
            commands:entity(pills):insert({
                Node = {
                    width = { Percent = 100 },
                    flex_shrink = 0,
                    flex_direction = "Row",
                    flex_wrap = "Wrap",
                    column_gap = { Px = 4 },
                    row_gap = { Px = 4 },
                    padding = { left = { Px = 4 }, right = { Px = 4 }, top = { Px = 4 }, bottom = { Px = 8 } },
                },
            })
            local words = {}
            local entry = held["sidebar/marketplace/keywords"]
            local answer = carrier:has("sidebar/marketplace/keywords") and carrier:get("sidebar/marketplace/keywords") or nil
            if entry ~= nil and answer ~= nil and answer.status ~= nil then
                local body = decoded(answer)
                if failure(answer, body) == nil then
                    for _, k in ipairs(type(body.keywords) == "table" and body.keywords or {}) do
                        if type(k) == "table" and type(k.keyword) == "string" and k.keyword ~= "" then
                            words[#words + 1] = k.keyword
                        end
                    end
                end
            end
            for i = 0, #words do
                local keyword = words[i]
                local chosen = state.keyword == keyword
                local pill = commands:spawn({
                    ["sidebar/marketplace/pill"] = { keyword = keyword },
                    Button = {},
                    Node = {
                        flex_shrink = 0,
                        padding = { left = { Px = 8 }, right = { Px = 8 }, top = { Px = 3 }, bottom = { Px = 3 } },
                    },
                    BorderRadius = {
                        top_left = { Px = 10 }, top_right = { Px = 10 },
                        bottom_left = { Px = 10 }, bottom_right = { Px = 10 },
                    },
                    ["ui/style"] = { background = chosen and "icon_active" or "icon_bg", hover = "icon_hover" },
                    ChildOf = pills,
                })
                pill:observe(On[Pointer[Click]], {
                    Query[{ with = { "sidebar/marketplace/pill" } }],
                    Query[{ with = { Mut["sidebar/marketplace/state"] } }],
                    Query[{ with = { Mut["sidebar/marketplace/view"] } }],
                }, function(event, clicked, states, open_views)
                    local chose = clicked:get(event.entity)
                    local holder = states:iter_mut()[1]
                    if chose ~= nil and holder ~= nil then
                        local picked = chose:get("sidebar/marketplace/pill").keyword
                        if holder:get("sidebar/marketplace/state").keyword ~= picked then
                            holder:get_mut("sidebar/marketplace/state").keyword = picked
                            for _, open in ipairs(open_views:iter_mut()) do
                                open:get_mut("sidebar/marketplace/view"):set_if_neq({ mods = {}, has_more = false, offset = 0 })
                            end
                        end
                    end
                end)
                line(pill:id(), keyword or "all", chosen and "text" or "text_dim", 11)
            end

            -- Where two rows share a name, each shows its module folder.
            local names = {}
            for _, m in ipairs(list.mods) do
                names[m.slug] = (names[m.slug] or 0) + 1
            end
            for i, m in ipairs(list.mods) do
                local entry_row = row("mod", i % 2 == 1 and "row_alt" or "row_bg", "row_hover")
                line(entry_row, m.slug, "text", 13)
                if names[m.slug] > 1 then
                    line(entry_row, m.module_root, "accent", 10)
                end
                if m.summary ~= "" then
                    line(entry_row, m.summary, "text_dim", 10)
                end
            end

            local page = held["sidebar/marketplace/page"]
            local page_answer = carrier:has("sidebar/marketplace/page") and carrier:get("sidebar/marketplace/page") or nil
            local answered = page ~= nil and page_answer ~= nil and page_answer.status ~= nil
                and page.url == page_url(config.url, state.keyword, list.offset, config.page_size)
            if list.error ~= nil then
                line(row("note", "row_bg", nil), list.error, "text_bad", 11)
            elseif not answered then
                line(row("note", "row_bg", nil), "Loading...", "text_dim", 12)
            elseif #list.mods == 0 then
                line(row("note", "row_bg", nil), "No mods found.", "text_dim", 12)
            end
            if list.has_more and list.offset < #list.mods then
                line(row("more", "row_bg", "row_hover"), "Load more...", "text_dim", 12)
            end
        end

        if view:get("sidebar/panel").title == nil then
            view:get_mut("sidebar/panel").title = "Marketplace"
        end
    end
end):in_set("sidebar/marketplace/render"):after("sidebar/marketplace/receive"):run_if({
    Query[{ changed = { "sidebar/marketplace/view" } }],
    Query[{ changed = { "sidebar/marketplace/state" } }],
    Query[{ added = { "sidebar/panel/scroll" } }],
    Query[{
        ["or"] = {
            changed = {
                "sidebar/marketplace/keywords",
                "sidebar/marketplace/page",
                "sidebar/marketplace/record",
            },
        },
    }],
}, function(views, states, scrolls, answers)
    return not views:is_empty() or not states:is_empty() or not scrolls:is_empty() or not answers:is_empty()
end)

return {
    defaults = {
        ["sidebar/marketplace"] = {
            url = "https://helloengine.dev/api/marketplace",
            width = 320,
            page_size = 20,
        },
    },
}
