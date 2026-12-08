-- The marketplace panel on a local player, driven headless with real clicks, keys typed as Bevy's
-- KeyboardInput, and Escape through `input`. The suite stands in for the Hello Site: each `core/http`
-- entry is marked sent before core/http sends it (Last, between its clear and its send), recorded,
-- and answered with an HttpResponse the next frame, by its address. An address the Site does not
-- know is answered 404 and fails M7. With no window there is no layout, so the list never scrolls
-- near its end and no next page is asked here: `test_marketplace_scroll.lua` measures that.
--
-- B1  the local player's panel has one "Marketplace" button in the bar, at order 4
-- M1  opening asks page 0 once, and shows the search field and the page
-- M7a two rows with one name in two module folders both show, each with its folder, and each
--     opens its own record
-- D1  a mod opens in its own panel, one at a time, its row carrying `sidebar/button/open`; Escape
--     closes the mod's panel first, then the list
-- M4  the open row clicked again closes the mod's panel, asking nothing again and keeping the list
-- M2  a search asks `q` from offset 0, once per change of text
-- M5  an error shows its text
-- M6  a reload keeps the panel as it was and asks nothing twice
-- M7  every address is built only from typed values, percent-encoded
-- M8  nothing is synced and no component holds a key
-- U1  the panel taken off its carrier takes its asks and answers
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local json = require("modules/core/dkjson.lua")
local bevy = require("bevy::prelude")
local Pointer = require("bevy::picking::prelude::Pointer")
local Click = require("bevy::picking::prelude::Click")
local KeyboardInput = require("bevy::input::keyboard::KeyboardInput")
local HttpResponse = require("hello::networking::HttpResponse")

local MessageReader, MessageWriter = bevy.MessageReader, bevy.MessageWriter

local suite = helpers.create_suite("MarketplaceSuite")
local T = suite.assert_test

local MOD_FILE = "assets/modules/sidebar/marketplace/init.lua"
local BASE = "http://zz.invalid/api/marketplace"
-- Typed key by key: "é" is one character of two bytes, and the space is a named key.
local ODD_KEYS = { "a", "&", "b", "=", "c", "/", "d", " ", "é" }
local ODD = table.concat(ODD_KEYS)
local ODD_ENCODED = "a%26b%3Dc%2Fd%20%C3%A9"

local original
local function finish()
    if original ~= nil then write_file_bytes(MOD_FILE, original) end
    suite.finish("MARKETPLACE")
end

local camera, player, own_net

app:add_systems(Startup, { Commands }, function(commands)
    own_net = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzmarket" },
        ["core/net/sync"] = false,
    }):id()
    commands:spawn({ ["ui/theme/dark"] = {} })
    camera = commands:spawn({ ["zz/camera"] = {} }):id()
    player = commands:spawn({
        ["zz/player"] = {},
        input = {},
        ["input/mode"] = { mode = "input/game" },
        sidebar = {},
        ["sidebar/marketplace"] = { url = BASE, page_size = 3 },
        ["core/net/sync"] = false,
    }):id()
end)

-- THE SITE
local function mod_row(repo, root, slug)
    return { repo = repo, module_root = root, slug = slug, summary = "About " .. slug, keywords = {}, sides = { "client" } }
end

local PAGES = {
    [BASE .. "/mods?offset=0&limit=3"] = { mods = {
        mod_row("zz/alpha", "modules/alpha", "alpha"),
        mod_row("zz/doors", "modules/a/door", "door"),
        mod_row("zz/doors", "modules/b/door", "door"),
    }, has_more = true },
    [BASE .. "/mods?q=" .. ODD_ENCODED .. "&offset=0&limit=3"] = { mods = {
        mod_row("zz/odd", "modules/odd one", "odd"),
    }, has_more = false },
}

local RECORDS = {}
for _, page in pairs(PAGES) do
    for _, m in ipairs(page.mods) do
        local function enc(s) return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end)) end
        RECORDS[BASE .. "/mod?repo=" .. enc(m.repo) .. "&module_root=" .. enc(m.module_root) .. "&slug=" .. enc(m.slug)] = {
            repo = m.repo, branch = "main", module_root = m.module_root, slug = m.slug, sides = { "client" },
            keywords = { "zz" }, depends_on = {}, conflicts_with = {}, exposes = {},
            manifest = "MANIFEST of " .. m.module_root,
        }
    end
end

local function site(url)
    if url == BASE .. "/mods?q=net%20code&offset=0&limit=3" then
        return 500, { error = "The marketplace is unavailable; try again later." }
    elseif PAGES[url] ~= nil then
        return 200, PAGES[url]
    elseif RECORDS[url] ~= nil then
        return 200, RECORDS[url]
    end
    return 404, { error = "zz unknown " .. url }
end

local ASKED = {}
local pending = {}

app:add_systems(Last, { World }, function(world)
    for _, e in ipairs(world:query({ with = { "core/http" }, optional = { "core/http/sent" } })) do
        local sent = e:get("core/http/sent") or {}
        local marks = {}
        for name, req in pairs(e:get("core/http") or {}) do
            if sent[name] == nil then
                marks[name] = true
                ASKED[#ASKED + 1] = { name = name, url = req.url, headers = req.headers, method = req.method }
                local status, body = site(req.url)
                if status == 404 then
                    T("M7_an_address_not_built_from_typed_values_percent_encoded", false, tostring(req.url))
                end
                pending[#pending + 1] = { entity = e:id(), answer = name, status = status, body = json.encode(body) }
            end
        end
        if next(marks) then e:patch({ ["core/http/sent"] = marks }) end
    end
end):in_set("zz/marketplace/site"):after("core/http/clear"):before("core/http/send")

app:add_systems(First, { MessageWriter[HttpResponse] }, function(responses)
    for _, r in ipairs(pending) do
        responses:write({ entity = r.entity, answer = r.answer, status = r.status, body = r.body, error = "" })
    end
    pending = {}
end):in_set("zz/marketplace/answer")

local reloads = 0
app:add_systems(Update, { MessageReader["core/hot_reload/file_changed"] }, function(changed)
    for _, event in ipairs(changed:read()) do
        if tostring(event.path):find("sidebar/marketplace/init.lua", 1, true) then reloads = reloads + 1 end
    end
end):in_set("zz/marketplace/reload_watch")

-- KEYS: typed into the search field as Bevy's KeyboardInput, one a frame; Escape goes through
-- `input` as the real key does, pressed one frame and released two frames later.
local typing_keys = {}
app:add_systems(Update, { MessageWriter[KeyboardInput] }, function(write)
    local k = table.remove(typing_keys, 1)
    if k ~= nil then write:write(k) end
end):in_set("zz/marketplace/keys")

local function type_key(char, logical)
    typing_keys[#typing_keys + 1] = { key_code = "KeyA", logical_key = logical or { Character = char }, state = "Pressed",
        text = char, ["repeat"] = false, window = camera }
end

local function type_text(keys)
    for _, k in ipairs(keys) do
        if k == " " then type_key(" ", "Space") else type_key(k) end
    end
end

local escape_frames = {}
app:add_systems(First, { World }, function(world)
    local ev = table.remove(escape_frames, 1)
    if ev ~= nil and ev.key_code ~= nil then world:write_message("input/synthetic_key", ev) end
end):in_set("zz/marketplace/escape")

local function escape()
    escape_frames[#escape_frames + 1] = { key_code = "Escape", state = "Pressed" }
    escape_frames[#escape_frames + 1] = {}
    escape_frames[#escape_frames + 1] = { key_code = "Escape", state = "Released" }
end

-- READING THE PANEL
local function click(commands, entity)
    commands:trigger(Pointer[Click], {
        entity = entity,
        pointer_location = { target = { None = { width = 0, height = 0 } } },
        event = { button = "Primary", hit = { camera = camera } },
    })
end

local function buttons(world)
    return world:query({ with = { "sidebar/marketplace/button" }, optional = { "sidebar/button", "sidebar/button/open", "ChildOf", "Node" } })
end

local function views(world)
    return world:query({ with = { "sidebar/marketplace/view" }, optional = { "sidebar/panel" } })
end

local function details(world)
    return world:query({ with = { "sidebar/marketplace/detail" }, optional = { "sidebar/panel", "ChildOf" } })
end

local function me(world)
    return world:query({
        with = { "zz/player" },
        optional = {
            "sidebar/marketplace",
            "sidebar/marketplace/state",
            "sidebar/open",
            "core/http",
            "core/net/sync",
            "sidebar/marketplace/page",
            "sidebar/marketplace/record",
        },
    })[1]
end

local function texts_under(world, id, list)
    list = list or {}
    local node = world:query({ iter_many = { id }, optional = { "Text", "Children" } })[1]
    if node == nil then return list end
    if node:has("Text") then list[#list + 1] = node:get("Text") end
    for _, child in ipairs(node:get("Children") or {}) do
        texts_under(world, child, list)
    end
    return list
end

-- The rows under a panel in index order, each { id, kind, text, open }.
local function rows_in(world, panel)
    local out = {}
    if panel == nil then return out end
    for _, r in ipairs(world:query({ iter_many = world:descendants(panel:id()), with = { "sidebar/marketplace/row" }, optional = { "sidebar/button/open" } })) do
        local data = r:get("sidebar/marketplace/row")
        out[#out + 1] = { id = r:id(), index = data.index, kind = data.kind, text = table.concat(texts_under(world, r:id()), "|"),
            open = r:has("sidebar/button/open") }
    end
    table.sort(out, function(a, b) return a.index < b.index end)
    return out
end

local function rows(world) return rows_in(world, views(world)[1]) end

-- The list's rows after the search field, as kind:text.
local function shown(world)
    local out = {}
    for _, r in ipairs(rows(world)) do
        if r.kind ~= "search" then out[#out + 1] = r.kind .. ":" .. r.text end
    end
    return table.concat(out, " / ")
end

local function field(world)
    for _, r in ipairs(rows(world)) do
        if r.kind == "search" then return r end
    end
end

-- The mod's panel, as its rows' text.
local function detail_text(world)
    local out = {}
    for _, r in ipairs(rows_in(world, details(world)[1])) do out[#out + 1] = r.kind .. ":" .. r.text end
    return table.concat(out, " / ")
end

local function mod_rows(world)
    local out = {}
    for _, r in ipairs(rows(world)) do
        if r.kind == "mod" then out[#out + 1] = r end
    end
    return out
end

local function open_rows(world)
    local n = 0
    for _, r in ipairs(mod_rows(world)) do
        if r.open then n = n + 1 end
    end
    return n
end

local function asked(url)
    local n = 0
    for _, a in ipairs(ASKED) do
        if a.url == url then n = n + 1 end
    end
    return n
end

local function asked_since(from)
    local out = {}
    for i = from + 1, #ASKED do out[#out + 1] = ASKED[i].url end
    return out
end

local function role_of(world, text)
    for _, t in ipairs(world:query({ with = { "Text" }, optional = { "ui/style" } })) do
        if t:get("Text") == text then return (t:get("ui/style") or {}).text end
    end
end

local function holds_key(value, depth)
    if type(value) ~= "table" or depth > 8 then return false end
    for k, v in pairs(value) do
        local name = tostring(k):lower()
        if name == "key" or name:find("api_?key") or name:find("_key$") or name:find("token", 1, true)
            or name:find("authorization", 1, true)
            or name:find("secret", 1, true) or name:find("supabase", 1, true) or holds_key(v, depth + 1) then
            return true
        end
    end
    return false
end

local PAGE0 = BASE .. "/mods?offset=0&limit=3"
local ODD_PAGE = BASE .. "/mods?q=" .. ODD_ENCODED .. "&offset=0&limit=3"
local NET_PAGE = BASE .. "/mods?q=net%20code&offset=0&limit=3"
local DOOR_A = BASE .. "/mod?repo=zz%2Fdoors&module_root=modules%2Fa%2Fdoor&slug=door"
local DOOR_B = BASE .. "/mod?repo=zz%2Fdoors&module_root=modules%2Fb%2Fdoor&slug=door"
local ODD_RECORD = BASE .. "/mod?repo=zz%2Fodd&module_root=modules%2Fodd%20one&slug=odd"
local THREE = "mod:alpha|About alpha / mod:door|modules/a/door|About door / mod:door|modules/b/door|About door"

-- The case each phase waits to prove: a phase that never comes fails that case.
local AWAITS = {
    arrived = "B1", button = "B1", icon = "M1", opening = "M1", door_b = "M7a", door_a = "M7a",
    closed_a = "M4", typing = "M2", odd = "M2", odd_again = "M2", net = "M5", failing = "M5",
    back_to_odd = "M2", odd_shown = "M2", odd_record = "D1", reloading = "M6", reloaded = "M6",
    escaped_detail = "D1", escaped_panel = "D1", reopened = "U1", removed = "U1",
}

local phase, clock = "arrived", 0
local mark = {}

app:add_systems(Update, { World, Commands }, function(world, commands)
    clock = clock + (world:delta_time() or 0)
    local function step(next_phase) phase, clock = next_phase, 0 end

    if phase == "arrived" and clock > 0.3 then
        commands:entity(player):insert({ ["core/net/owner"] = own_net })
        step("button")

    elseif phase == "button" and #buttons(world) > 0 and buttons(world)[1]:has("Node") and clock > 0.3 then
        local b = buttons(world)[1]
        local bar = world:query({ with = { "sidebar/bar" } })[1]
        local data = b:get("sidebar/button")
        T("B1_one_marketplace_button_in_the_bar_at_order_4", #buttons(world) == 1 and b:get("ChildOf") == bar:id()
            and data.title == "Marketplace" and data.order == 4 and data.icon == "icons/marketplace.png")
        T("M1_closed_it_asks_nothing", #ASKED == 0, tostring(#ASKED))
        commands:entity(player):insert({ ["sidebar/open"] = {} })
        step("icon")

    elseif phase == "icon" and clock > 0.3 then
        click(commands, buttons(world)[1]:id())
        step("opening")

    elseif phase == "opening" and #mod_rows(world) == 3 and clock > 0.5 then
        T("M1_opening_asks_page_0_once", #ASKED == 1 and asked(PAGE0) == 1, table.concat(asked_since(0), " "))
        T("M1_the_panel_is_titled", views(world)[1]:get("sidebar/panel").title == "Marketplace")
        T("M1_row_1_is_the_search_field_on_all_mods", rows(world)[1].kind == "search"
            and rows(world)[1].text == "Search: all mods", rows(world)[1].text)
        T("M1_the_page_shows_with_no_load_more_row", shown(world) == THREE, shown(world))
        T("M7a_two_rows_with_one_name_both_show_each_with_its_folder",
            mod_rows(world)[2].text == "door|modules/a/door|About door" and mod_rows(world)[3].text == "door|modules/b/door|About door"
            and mod_rows(world)[1].text == "alpha|About alpha", shown(world))
        mark.asked = #ASKED
        click(commands, mod_rows(world)[3].id)
        step("door_b")

    elseif phase == "door_b" and detail_text(world):find("MANIFEST", 1, true) and clock > 0.3 then
        local d = details(world)[1]
        T("M7a_the_second_door_opens_its_own_record", asked(DOOR_B) == 1 and asked(DOOR_A) == 0
            and detail_text(world):find("MANIFEST of modules/b/door", 1, true) ~= nil, detail_text(world))
        T("D1_a_mod_opens_in_its_own_panel_beside_the_list", #details(world) == 1
            and d:get("ChildOf") == world:query({ with = { "sidebar/container" } })[1]:id()
            and d:get("sidebar/panel").title == "door" and d:get("sidebar/panel").width == 360
            and detail_text(world) == "note:door|zz/doors modules/b/door|zz|MANIFEST of modules/b/door"
            and shown(world) == THREE, detail_text(world))
        local b = buttons(world)[1]:get("sidebar/button/open")
        local r = mod_rows(world)[3]
        local opened = r.open and world:get_entity(r.id):get("sidebar/button/open")
        T("D1_its_row_carries_sidebar_button_open_newer_than_the_list", r.open and open_rows(world) == 1
            and opened.order > b.order, shown(world))
        mark.detail = d:id()
        click(commands, mod_rows(world)[2].id)
        step("door_a")

    elseif phase == "door_a" and detail_text(world):find("modules/a/door", 1, true) and clock > 0.3 then
        T("M7a_the_first_door_opens_its_own_record", asked(DOOR_A) == 1
            and detail_text(world):find("MANIFEST of modules/a/door", 1, true) ~= nil, detail_text(world))
        T("D1_one_at_a_time_another_row_replaces_it", #details(world) == 1 and details(world)[1]:id() ~= mark.detail
            and mod_rows(world)[2].open and open_rows(world) == 1, shown(world))
        mark.asked = #ASKED
        click(commands, mod_rows(world)[2].id)
        step("closed_a")

    elseif phase == "closed_a" and #details(world) == 0 and clock > 0.5 then
        T("M4_the_open_row_clicked_again_closes_the_mod_s_panel", open_rows(world) == 0
            and me(world):get("sidebar/marketplace/state").detail == nil, shown(world))
        T("M4_keeping_the_list_and_asking_nothing", shown(world) == THREE and #ASKED == mark.asked,
            table.concat(asked_since(mark.asked), " "))
        click(commands, field(world).id)
        step("typing")

    elseif phase == "typing" and me(world):get("sidebar/marketplace/state").typing and clock > 0.3 then
        T("M2_a_click_opens_the_search_field", field(world).text == "Search: _", field(world).text)
        type_text(ODD_KEYS)
        type_key(nil, "Enter")
        step("odd")

    elseif phase == "odd" and #mod_rows(world) == 1 and clock > 0.5 then
        local state = me(world):get("sidebar/marketplace/state")
        T("M2_a_search_asks_q_from_offset_0_once", asked(ODD_PAGE) == 1 and #ASKED == mark.asked + 1,
            table.concat(asked_since(mark.asked), " "))
        T("M2_and_shows_its_page", shown(world) == "mod:odd|About odd" and state.search == ODD
            and not state.typing and field(world).text == "Search: " .. ODD, field(world).text .. " / " .. shown(world))
        mark.asked = #ASKED
        click(commands, field(world).id)
        type_key(nil, "Enter")
        step("odd_again")

    elseif phase == "odd_again" and clock > 0.8 then
        T("M2_enter_on_the_same_text_asks_nothing", #ASKED == mark.asked and shown(world) == "mod:odd|About odd"
            and not me(world):get("sidebar/marketplace/state").typing, table.concat(asked_since(mark.asked), " "))
        click(commands, field(world).id)
        step("net")

    elseif phase == "net" and me(world):get("sidebar/marketplace/state").typing and clock > 0.3 then
        -- 9 characters, "é" taken whole by one Backspace
        for _ = 1, #ODD_KEYS do type_key(nil, "Backspace") end
        type_text({ "n", "e", "t", " ", "c", "o", "d", "e" })
        type_key(nil, "Enter")
        step("failing")

    elseif phase == "failing" and shown(world):find("unavailable", 1, true) and clock > 0.3 then
        local text = "The marketplace is unavailable; try again later."
        T("M5_an_error_shows_its_text", shown(world) == "note:" .. text and role_of(world, text) == "text_bad"
            and asked(NET_PAGE) == 1, shown(world))
        click(commands, field(world).id)
        step("back_to_odd")

    elseif phase == "back_to_odd" and me(world):get("sidebar/marketplace/state").typing and clock > 0.3 then
        for _ = 1, 8 do type_key(nil, "Backspace") end
        type_text(ODD_KEYS)
        type_key(nil, "Enter")
        step("odd_shown")

    elseif phase == "odd_shown" and #mod_rows(world) == 1 and clock > 0.5 then
        click(commands, mod_rows(world)[1].id)
        step("odd_record")

    elseif phase == "odd_record" and detail_text(world):find("MANIFEST", 1, true) and clock > 0.5 then
        mark.asked = #ASKED
        mark.button = buttons(world)[1]:id()
        mark.view = views(world)[1]:id()
        mark.detail = details(world)[1]:id()
        mark.reloads = reloads
        mark.shown = shown(world)
        mark.detail_text = detail_text(world)
        original = read_file_bytes(MOD_FILE)
        write_file_bytes(MOD_FILE, original .. "\n-- zz 1\n")
        step("reloading")

    elseif phase == "reloading" and reloads > mark.reloads then
        step("reloaded")

    elseif phase == "reloaded" and clock > 2 then
        local b = buttons(world)[1]
        local state = me(world):get("sidebar/marketplace/state")
        T("M6_a_reload_keeps_the_panel_open_in_a_new_view", #buttons(world) == 1 and b:id() ~= mark.button
            and b:has("sidebar/button/open") and #views(world) == 1 and views(world)[1]:id() ~= mark.view)
        T("M6_on_the_same_search_and_mod", state.open and state.search == ODD and state.detail ~= nil
            and state.detail.module_root == "modules/odd one" and shown(world) == mark.shown
            and #details(world) == 1 and details(world)[1]:id() ~= mark.detail and detail_text(world) == mark.detail_text
            and open_rows(world) == 1, shown(world) .. " // " .. detail_text(world))
        T("M6_asking_nothing_twice", #ASKED == mark.asked, table.concat(asked_since(mark.asked), " "))
        local known = {
            [PAGE0] = true, [ODD_PAGE] = true, [NET_PAGE] = true, [DOOR_A] = true, [DOOR_B] = true, [ODD_RECORD] = true,
        }
        local strays = {}
        for _, a in ipairs(ASKED) do
            if not known[a.url] then strays[#strays + 1] = a.url end
        end
        T("M7_every_address_is_one_built_from_typed_values_percent_encoded", #strays == 0 and asked(ODD_RECORD) == 1,
            table.concat(strays, " "))
        local headed = {}
        for _, a in ipairs(ASKED) do
            if a.method ~= "GET" or (a.headers ~= nil and next(a.headers) ~= nil) or a.url:lower():find("key=", 1, true) then
                headed[#headed + 1] = a.url
            end
        end
        T("M8_every_ask_is_a_plain_get_with_no_key", #headed == 0, table.concat(headed, " "))
        local p = me(world)
        local holders = {}
        for _, name in ipairs({ "sidebar/marketplace", "sidebar/marketplace/state", "core/http" }) do
            if holds_key(p:get(name), 0) then holders[#holders + 1] = name end
        end
        for _, v in ipairs(views(world)) do
            if holds_key(v:get("sidebar/marketplace/view"), 0) then holders[#holders + 1] = "sidebar/marketplace/view" end
        end
        T("M8_no_component_holds_a_key", #holders == 0, table.concat(holders, " "))
        local source = read_file_bytes(MOD_FILE)
        T("M8_nothing_is_synced", p:get("core/net/sync") == false and not source:find("core/net/sync", 1, true)
            and not pcall(function() assert(read_file_bytes("assets/modules/sidebar/marketplace/server/init.lua")) end))
        mark.asked = #ASKED
        escape()
        step("escaped_detail")

    elseif phase == "escaped_detail" and clock > 0.8 then
        T("D1_escape_closes_the_mod_s_panel_first", #details(world) == 0 and open_rows(world) == 0
            and me(world):get("sidebar/marketplace/state").detail == nil and #views(world) == 1
            and buttons(world)[1]:has("sidebar/button/open") and me(world):has("sidebar/open")
            and shown(world) == "mod:odd|About odd" and #ASKED == mark.asked, shown(world))
        escape()
        step("escaped_panel")

    elseif phase == "escaped_panel" and clock > 0.8 then
        T("D1_then_the_list", #views(world) == 0 and not buttons(world)[1]:has("sidebar/button/open")
            and me(world):has("sidebar/open") and not me(world):get("sidebar/marketplace/state").open)
        click(commands, buttons(world)[1]:id())
        step("reopened")

    elseif phase == "reopened" and #mod_rows(world) == 3 and clock > 0.5 then
        commands:entity(player):remove("sidebar/marketplace")
        step("removed")

    elseif phase == "removed" and clock > 1 then
        local p = me(world)
        local http = p:has("core/http") and p:get("core/http") or {}
        T("U1_taken_off_its_asks_and_answers_go", http["sidebar/marketplace/page"] == nil
            and http["sidebar/marketplace/record"] == nil
            and not p:has("sidebar/marketplace/page") and not p:has("sidebar/marketplace/record") and not p:has("core/http"))
        T("U1_and_its_button_and_panels", #buttons(world) == 0 and #views(world) == 0 and #details(world) == 0
            and #world:query({ with = { "sidebar/marketplace/row" } }) == 0)
        phase = "done"
        finish()
    end

    if phase ~= "done" and clock > 10 then
        T((AWAITS[phase] or "Z") .. "_stuck_in_" .. phase, false, "stuck in phase '" .. phase .. "': " .. shown(world)
            .. " // " .. detail_text(world) .. " asked " .. table.concat(asked_since(0), " "))
        phase = "done"
        finish()
    end
end):in_set("zz/marketplace/suite")
