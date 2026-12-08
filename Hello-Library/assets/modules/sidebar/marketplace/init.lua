-- A sidebar panel, "Marketplace", listing the mods of public repositories as the Hello Site lists
-- them: a search field, the mods a page at a time, the next page asked as the list scrolls near its
-- end, and a mod's manifest in a panel of its own beside the list. It reads the Site's public routes
-- through `core/http` on the carrier, so it holds no key, has no server half and syncs nothing.
-- Every address is built from `url` and the panel's own typed values, each percent-encoded.
--
-- sidebar/marketplace = {
--     url = <the Site's marketplace routes, ".../api/marketplace">,
--     width = <panel width in pixels>,
--     page_size = <mods asked for per page>,
-- }
--
-- sidebar/marketplace/state = {
--     open = <whether the panel is open>,
--     search = <the text the last Enter kept, at most 64 bytes; absent for all mods>,
--     typing = <true while the search field is open>,
--     detail = { repo, module_root, slug }, <the mod whose panel is open; absent for none>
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
-- sidebar/marketplace/detail = { repo, module_root, slug }: the mod's own panel.
--
-- sidebar/marketplace/row = {
--     index = <position among the rows of its panel>,
--     kind = <"search", "mod" or "note">,
-- }
--
-- core/http answers, on the carrier: sidebar/marketplace/page and sidebar/marketplace/record.

local On = require("bevy::ecs::prelude::On")
local Pointer = require("bevy::picking::prelude::Pointer")
local Click = require("bevy::picking::prelude::Click")
local KeyboardInput = require("bevy::input::keyboard::KeyboardInput")
local MessageReader = require("bevy::prelude").MessageReader
local json = require("modules/core/dkjson.lua")

-- The mod's panel is wider than the list: a manifest's lines are long.
local DETAIL_WIDTH = 360
-- The Site reads at most 64 characters of a search; 64 bytes are never more.
local SEARCH_MAX = 64
-- The next page is asked when the list is scrolled to within this many pixels of its end.
local NEAR_END = 128

-- RFC 3986's unreserved characters stay; every other byte is written as %XX.
local function encode(text)
    return (text:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function page_url(base, search, offset, limit)
    local query = string.format("offset=%d&limit=%d", math.floor(offset), math.floor(limit))
    if search ~= nil then
        query = "q=" .. encode(search) .. "&" .. query
    end
    return base .. "/mods?" .. query
end

local function record_url(base, detail)
    return base .. "/mod?repo=" .. encode(detail.repo) .. "&module_root=" .. encode(detail.module_root)
        .. "&slug=" .. encode(detail.slug)
end

local function same_mod(a, b)
    return a ~= nil and b ~= nil and a.repo == b.repo and a.module_root == b.module_root and a.slug == b.slug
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

-- The search field's text: what is being typed shows with a caret.
local function search_text(search, typing, draft)
    if typing then return "Search: " .. (draft or search or "") .. "_" end
    return "Search: " .. (search or "all mods")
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

-- The mod's panel stands while the state names a mod and the list is open: one at a time, beside
-- the list. Another mod chosen takes the old panel and spawns a new one, which starts at the top.
app:add_systems(Update, {
    Query[{ with = { "sidebar/marketplace", "sidebar/marketplace/state" } }],
    Query[{ with = { "sidebar/marketplace/view" } }],
    Query[{ with = { "sidebar/marketplace/detail" } }],
    Query[{ with = { "sidebar/container" } }],
    Commands,
}, function(carriers, views, details, containers, commands)
    local carrier = carriers:iter()[1]
    local state = carrier and carrier:get("sidebar/marketplace/state") or {}
    local wanted = state.open and not views:is_empty() and state.detail or nil
    local standing = false
    for _, d in ipairs(details:iter()) do
        if not standing and same_mod(d:get("sidebar/marketplace/detail"), wanted) then
            standing = true
        else
            commands:entity(d:id()):try_despawn()
        end
    end
    local container = containers:iter()[1]
    if wanted ~= nil and not standing and container ~= nil then
        commands:spawn({
            ["sidebar/panel"] = { width = DETAIL_WIDTH },
            ["sidebar/marketplace/detail"] = { repo = wanted.repo, module_root = wanted.module_root, slug = wanted.slug },
            ChildOf = container:id(),
        })
    end
end):in_set("sidebar/marketplace/open"):run_if({
    Query[{ changed = { "sidebar/marketplace/state" } }],
    Query[{ added = { "sidebar/marketplace/view" } }],
    Query[{ removed = { "sidebar/marketplace/view" } }],
}, function(states, opened, closed)
    return not states:is_empty() or not opened:is_empty() or not closed:is_empty()
end)

-- Only a button still here closing is someone closing the panel. A reload takes the button too, and
-- its edge comes the same: that closes nothing, because the panel is to come back. Closed, the
-- panel starts again on all mods, with no mod open.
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

-- The open mod's row carries `sidebar/button/open`, so the sidebar's Escape closes the mod's panel
-- before the list. Only a row still here losing it is a close: the rows are spawned again on each
-- change, and a despawned row's edge closes nothing.
app:add_systems(Update, {
    Query[{
        removed = { "sidebar/button/open" },
        with = { "sidebar/marketplace/row" },
    }],
    Query[{ with = { "sidebar/marketplace/row" } }],
    Query[{ with = { Mut["sidebar/marketplace/state"] } }],
}, function(closed, rows, states)
    local ids = {}
    for _, r in ipairs(closed:iter()) do
        ids[#ids + 1] = r:id()
    end
    for _, _ in ipairs(rows:iter_many(ids)) do
        for _, row in ipairs(states:iter_mut()) do
            if row:get("sidebar/marketplace/state").detail ~= nil then
                row:get_mut("sidebar/marketplace/state").detail = nil
            end
        end
    end
end):in_set("sidebar/marketplace/close")

-- The search field: what the player types while it is open. The text being typed lives on the
-- field's own text, which a rebuild reads back, so the kept search changes only on Enter, which asks
-- the list again from its start; Escape closes the field and keeps the search it had. The panel is
-- open only in the open sidebar, which holds UI input, so game keys don't fire while it is typed into.
app:add_systems(Update, {
    MessageReader[KeyboardInput],
    Query[{ with = { "sidebar/marketplace", Mut["sidebar/marketplace/state"] } }],
    Query[{ with = { Mut["sidebar/marketplace/view"] } }],
    Query[{ with = { "sidebar/marketplace/row" } }],
    Query[{ with = { Mut["Text"] } }],
}, function(keys, carriers, views, rows, texts)
    local events = keys:read()
    local carrier = carriers:iter_mut()[1]
    local view = views:iter_mut()[1]
    if carrier == nil or view == nil then return end
    local field = nil
    for _, row in ipairs(rows:iter_many(rows:iter_descendants(view:id()))) do
        if row:get("sidebar/marketplace/row").kind == "search" then
            field = texts:iter_many_mut(texts:iter_descendants_depth_first(row:id()))[1]
        end
    end
    local s = carrier:get("sidebar/marketplace/state")
    local draft = field and field:get("Text"):match("^Search: (.*)_$") or s.search or ""
    local typing = s.typing == true
    for _, ev in ipairs(events) do
        if typing and ev.state == "Pressed" then
            local key = ev.logical_key
            -- A character key reads back as a one-item list, its `SmolStr` inside.
            -- The space bar is a named key.
            local typed = type(key) == "table" and key.Character ~= nil and (key.Character[1] or key.Character) or nil
            if key == "Space" then typed = " " end
            if type(typed) == "string" then
                if typed ~= "" and not typed:find("%c") and #draft + #typed <= SEARCH_MAX then draft = draft .. typed end
            elseif key == "Backspace" then
                -- the last character, with a UTF-8 character's continuation bytes
                draft = draft:match("^(.-)[^\128-\191]?[\128-\191]*$") or ""
            elseif key == "Escape" then
                typing = false
                carrier:get_mut("sidebar/marketplace/state").typing = nil
            elseif key == "Enter" then
                typing = false
                local search = draft:match("^%s*(.-)%s*$")
                if search == "" then search = nil end
                local kept = carrier:get_mut("sidebar/marketplace/state")
                kept.typing = nil
                if kept.search ~= search then
                    kept.search = search
                    view:get_mut("sidebar/marketplace/view"):set_if_neq({ mods = {}, has_more = false, offset = 0 })
                end
            end
        end
    end
    if field ~= nil and typing then
        field:get_mut("Text"):set_if_neq(search_text(nil, true, draft))
    end
end):in_set("sidebar/marketplace/ask"):run_if({
    Query[{ with = { "sidebar/marketplace/state" } }],
}, function(states)
    for _, row in ipairs(states:iter()) do
        if row:get("sidebar/marketplace/state").typing then return true end
    end
    return false
end)

-- The next page, once the current one has answered with more to come, when the list is scrolled to
-- within NEAR_END of its end, or is shorter than its panel. The list's layout says where its end is;
-- before there is one (no window, or not laid out yet), nothing is asked.
app:add_systems(Update, {
    Query[{ with = { Mut["sidebar/marketplace/view"] } }],
    Query[{
        with = { "sidebar/panel/scroll" },
        optional = { "ComputedNode" },
    }],
    Query[{
        with = { "sidebar/marketplace/row" },
        optional = { "ComputedNode" },
    }],
    Query[{
        with = { "Text" },
        optional = { "ComputedNode" },
    }],
}, function(views, scrolls, rows, texts)
    local view = views:iter_mut()[1]
    if view == nil then return end
    local shown = view:get("sidebar/marketplace/view")
    if not shown.has_more or shown.error ~= nil or #shown.mods <= shown.offset then return end
    local area = scrolls:iter_many(scrolls:iter_descendants(view:id()))[1]
    local node = area and area:get("ComputedNode")
    if node == nil or node.size == nil or node.size.y <= 0 then return end
    -- The rows are spawned again on each change, and their text is measured a frame after they are
    -- first laid out: the layout holds them all once the last mod's row and its text have their size.
    -- Until then the end measured is not the list's, and nothing is asked.
    local last, last_index = nil, 0
    for _, r in ipairs(rows:iter_many(rows:iter_descendants(area:id()))) do
        local data = r:get("sidebar/marketplace/row")
        if data.kind == "mod" and data.index > last_index then last, last_index = r, data.index end
    end
    local laid = last and last:get("ComputedNode")
    if last_index ~= #shown.mods + 1 or laid == nil or laid.size.y <= 0 then return end
    for _, t in ipairs(texts:iter_many(texts:iter_descendants(last:id()))) do
        local measured = t:get("ComputedNode")
        if measured == nil or measured.size.y <= 0 then return end
    end
    local room = math.max(0, node.content_size.y - node.size.y)
    if area:get("sidebar/panel/scroll").offset >= room - NEAR_END then
        view:get_mut("sidebar/marketplace/view").offset = #shown.mods
    end
end):in_set("sidebar/marketplace/ask"):run_if({
    Query[{ with = { "sidebar/marketplace/view" } }],
}, function(views)
    return not views:is_empty()
end)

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
                wanted["sidebar/marketplace/page"] = page_url(config.url, state.search, shown.offset, config.page_size)
                if state.detail ~= nil then
                    wanted["sidebar/marketplace/record"] = record_url(config.url, state.detail)
                end
            end
            local changes = {}
            for _, name in ipairs({ "sidebar/marketplace/page", "sidebar/marketplace/record" }) do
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
            and entry.url == page_url(config.url, state.search, shown.offset, config.page_size) then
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

-- The rows are spawned again on each change; there are a page or a few of them. The list is row 1,
-- the search field, then a row per mod (mod n is row n + 1), then a note where one applies. The open
-- mod's row carries `sidebar/button/open`, keeping the order it had. The mod's panel is one note
-- holding its record.
app:add_systems(Update, {
    Query[{
        with = { Mut["sidebar/panel"] },
        optional = { "sidebar/marketplace/view", "sidebar/marketplace/detail" },
    }],
    Query[{
        with = { "sidebar/marketplace", "sidebar/marketplace/state" },
        optional = {
            "core/http",
            "sidebar/marketplace/page",
            "sidebar/marketplace/record",
        },
    }],
    Query[{ with = { "sidebar/panel/scroll" } }],
    Query[{
        with = { "sidebar/marketplace/row" },
        optional = { "sidebar/button/open" },
    }],
    Query[{ with = { "sidebar/button/open" } }],
    Query[{ with = { "Text" } }],
    Commands,
}, function(panels, carriers, scrolls, shown_rows, open_ones, texts, commands)
    local carrier = carriers:iter()[1]
    if carrier == nil then return end
    local config = carrier:get("sidebar/marketplace")
    local state = carrier:get("sidebar/marketplace/state")
    local held = carrier:has("core/http") and carrier:get("core/http") or {}

    local function row(scroll, count, kind, background, hover, extra)
        local parts = {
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
            ChildOf = scroll,
        }
        for k, v in pairs(extra or {}) do parts[k] = v end
        local spawned = commands:spawn(parts)
        if kind ~= "note" then
            spawned:observe(On[Pointer[Click]], {
                Query[{ with = { "sidebar/marketplace/row" } }],
                Query[{ with = { Mut["sidebar/marketplace/state"] } }],
                Query[{ with = { "sidebar/marketplace/view" } }],
            }, function(event, clicked, states, open_views)
                local slot = clicked:get(event.entity)
                local holder = states:iter_mut()[1]
                local open = open_views:iter()[1]
                if slot ~= nil and holder ~= nil and open ~= nil then
                    local data = slot:get("sidebar/marketplace/row")
                    local s = holder:get("sidebar/marketplace/state")
                    if data.kind == "search" then
                        if not s.typing then holder:get_mut("sidebar/marketplace/state").typing = true end
                    elseif data.kind == "mod" then
                        local m = open:get("sidebar/marketplace/view").mods[data.index - 1]
                        if m ~= nil and same_mod(s.detail, m) then
                            holder:get_mut("sidebar/marketplace/state").detail = nil
                        elseif m ~= nil then
                            holder:get_mut("sidebar/marketplace/state").detail = {
                                repo = m.repo,
                                module_root = m.module_root,
                                slug = m.slug,
                            }
                        end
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

    local view, detail = nil, nil
    for _, p in ipairs(panels:iter_mut()) do
        if p:has("sidebar/marketplace/view") then view = view or p end
        if p:has("sidebar/marketplace/detail") then detail = detail or p end
    end
    local parts = view and scrolls:iter_descendants(view:id()) or {}
    local scroll = scrolls:iter_many(parts)[1]
    if scroll ~= nil then
        local list = view:get("sidebar/marketplace/view")

        -- What was being typed, and the open row's order, carry over to the new rows.
        local draft, kept_order = nil, nil
        local going = {}
        for _, old in ipairs(shown_rows:iter_many(parts)) do
            local data = old:get("sidebar/marketplace/row")
            if data.kind == "search" then
                local t = texts:iter_many(texts:iter_descendants_depth_first(old:id()))[1]
                draft = t and t:get("Text"):match("^Search: (.*)_$")
            end
            if old:has("sidebar/button/open") and same_mod(list.mods[data.index - 1], state.detail) then
                kept_order = old:get("sidebar/button/open").order
            end
            going[old:id()] = true
            commands:entity(old:id()):despawn()
        end
        if kept_order == nil then
            kept_order = 0
            for _, o in ipairs(open_ones:iter()) do
                if not going[o:id()] then kept_order = math.max(kept_order, o:get("sidebar/button/open").order) end
            end
            kept_order = kept_order + 1
        end

        local count = 1
        local field = row(scroll:id(), count, "search", state.typing and "bg" or "row_bg", "row_hover")
        line(field, search_text(state.search, state.typing, draft), state.typing and "accent" or "text_dim", 12)

        -- Where two rows share a name, each shows its module folder.
        local names = {}
        for _, m in ipairs(list.mods) do
            names[m.slug] = (names[m.slug] or 0) + 1
        end
        for i, m in ipairs(list.mods) do
            count = count + 1
            local extra = nil
            if same_mod(m, state.detail) then
                extra = { ["sidebar/button/open"] = { order = kept_order } }
            end
            local entry_row = row(scroll:id(), count, "mod", i % 2 == 1 and "row_alt" or "row_bg", "row_hover", extra)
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
            and page.url == page_url(config.url, state.search, list.offset, config.page_size)
        if list.error ~= nil then
            count = count + 1
            line(row(scroll:id(), count, "note", "row_bg", nil), list.error, "text_bad", 11)
        elseif not answered then
            count = count + 1
            line(row(scroll:id(), count, "note", "row_bg", nil), "Loading...", "text_dim", 12)
        elseif #list.mods == 0 then
            count = count + 1
            line(row(scroll:id(), count, "note", "row_bg", nil), "No mods found.", "text_dim", 12)
        end

        if view:get("sidebar/panel").title == nil then
            view:get_mut("sidebar/panel").title = "Marketplace"
        end
    end

    local detail_parts = detail and scrolls:iter_descendants(detail:id()) or {}
    local detail_scroll = scrolls:iter_many(detail_parts)[1]
    if detail_scroll ~= nil then
        local mod = detail:get("sidebar/marketplace/detail")
        for _, old in ipairs(shown_rows:iter_many(detail_parts)) do
            commands:entity(old:id()):despawn()
        end
        local note = row(detail_scroll:id(), 1, "note", "row_bg", nil)
        local entry = held["sidebar/marketplace/record"]
        local answer = carrier:has("sidebar/marketplace/record") and carrier:get("sidebar/marketplace/record") or nil
        if entry == nil or answer == nil or answer.status == nil or entry.url ~= record_url(config.url, mod) then
            line(note, "Loading...", "text_dim", 12)
        else
            local body = decoded(answer)
            local problem = failure(answer, body)
            if problem ~= nil then
                line(note, problem, "text_bad", 11)
            else
                line(note, tostring(body.slug or mod.slug), "text", 14)
                line(note, tostring(body.repo or mod.repo) .. " " .. tostring(body.module_root or mod.module_root), "text_dim", 10)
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
        if detail:get("sidebar/panel").title ~= mod.slug then
            detail:get_mut("sidebar/panel").title = mod.slug
        end
    end
end):in_set("sidebar/marketplace/render"):after("sidebar/marketplace/receive"):run_if({
    Query[{ changed = { "sidebar/marketplace/view" } }],
    Query[{ changed = { "sidebar/marketplace/state" } }],
    Query[{ added = { "sidebar/panel/scroll" } }],
    Query[{
        ["or"] = {
            changed = {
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
