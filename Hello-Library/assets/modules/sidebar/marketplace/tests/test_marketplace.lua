-- The marketplace panel on a local player, driven headless with real clicks. The suite stands in for
-- the Hello Site: each `core/http` entry is marked sent before core/http sends it (Last, between its
-- clear and its send), recorded, and answered with an HttpResponse the next frame, by its address.
-- An address the Site does not know is answered 404 and fails M7.
--
-- B1  the local player's panel has one "Marketplace" button in the bar, at order 4
-- M1  opening asks /keywords and page 0 once, and shows the pills and the page
-- M3  "Load more" asks the next page and appends it
-- M7a two rows with one name in two module folders both show, each with its folder, and each
--     opens its own record
-- M2  a pill asks its keyword from offset 0
-- M4  a row opens the record, and Back returns to the same page and keyword, asking nothing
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
local HttpResponse = require("hello::networking::HttpResponse")

local MessageReader, MessageWriter = bevy.MessageReader, bevy.MessageWriter

local suite = helpers.create_suite("MarketplaceSuite")
local T = suite.assert_test

local MOD_FILE = "assets/modules/sidebar/marketplace/init.lua"
local BASE = "http://zz.invalid/api/marketplace"
local ODD = "a&b=c/d é"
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
        mod_row("zz/beta", "modules/beta", "beta"),
        mod_row("zz/re po", "modules/gamma", "gamma"),
    }, has_more = true },
    [BASE .. "/mods?offset=3&limit=3"] = { mods = {
        mod_row("zz/doors", "modules/a/door", "door"),
        mod_row("zz/doors", "modules/b/door", "door"),
    }, has_more = false },
    [BASE .. "/mods?keyword=" .. ODD_ENCODED .. "&offset=0&limit=3"] = { mods = {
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

local failing = false
local function site(url)
    if url == BASE .. "/keywords" then
        return 200, { keywords = { { keyword = "net code", count = 3 }, { keyword = ODD, count = 1 } } }
    elseif failing and url:find("keyword=net%20code", 1, true) then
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

local function me(world)
    return world:query({
        with = { "zz/player" },
        optional = {
            "sidebar/marketplace",
            "sidebar/marketplace/state",
            "core/http",
            "core/net/sync",
            "sidebar/marketplace/keywords",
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

-- The rows in index order, each { id, kind, text, roles }.
local function rows(world)
    local out = {}
    for _, r in ipairs(world:query({ with = { "sidebar/marketplace/row" } })) do
        local data = r:get("sidebar/marketplace/row")
        out[#out + 1] = { id = r:id(), index = data.index, kind = data.kind, text = table.concat(texts_under(world, r:id()), "|") }
    end
    table.sort(out, function(a, b) return a.index < b.index end)
    return out
end

local function shown(world)
    local out = {}
    for _, r in ipairs(rows(world)) do
        if r.kind ~= "note" or r.index > 1 then out[#out + 1] = r.kind .. ":" .. r.text end
    end
    return table.concat(out, " / ")
end

local function mod_rows(world)
    local out = {}
    for _, r in ipairs(rows(world)) do
        if r.kind == "mod" then out[#out + 1] = r end
    end
    return out
end

local function row_of(world, kind, text)
    for _, r in ipairs(rows(world)) do
        if r.kind == kind and r.text == text then return r.id end
    end
end

local function pills(world)
    local out = {}
    for _, p in ipairs(world:query({ with = { "sidebar/marketplace/pill" }, optional = { "ui/style" } })) do
        out[#out + 1] = { id = p:id(), keyword = p:get("sidebar/marketplace/pill").keyword,
            text = texts_under(world, p:id())[1], chosen = (p:get("ui/style") or {}).background == "icon_active" }
    end
    return out
end

local function pill(world, text)
    for _, p in ipairs(pills(world)) do
        if p.text == text then return p end
    end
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
local PAGE1 = BASE .. "/mods?offset=3&limit=3"
local ODD_PAGE = BASE .. "/mods?keyword=" .. ODD_ENCODED .. "&offset=0&limit=3"
local NET_PAGE = BASE .. "/mods?keyword=net%20code&offset=0&limit=3"
local DOOR_A = BASE .. "/mod?repo=zz%2Fdoors&module_root=modules%2Fa%2Fdoor&slug=door"
local DOOR_B = BASE .. "/mod?repo=zz%2Fdoors&module_root=modules%2Fb%2Fdoor&slug=door"
local ODD_RECORD = BASE .. "/mod?repo=zz%2Fodd&module_root=modules%2Fodd%20one&slug=odd"
local FIVE = "mod:alpha|About alpha / mod:beta|About beta / mod:gamma|About gamma"
    .. " / mod:door|modules/a/door|About door / mod:door|modules/b/door|About door"

-- The case each phase waits to prove: a phase that never comes fails that case.
local AWAITS = {
    arrived = "B1", button = "B1", icon = "M1", opening = "M1", more = "M3", door_b = "M7a", back_b = "M4",
    door_a = "M7a", back_a = "M4", odd = "M2", odd_record = "M4", odd_back = "M4", failing = "M5",
    odd_again = "M2", before_reload = "M4", reloading = "M6", reloaded = "M6", reloaded_back = "M6", removed = "U1",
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

    elseif phase == "opening" and #mod_rows(world) == 3 and #pills(world) == 3 and clock > 0.5 then
        T("M1_opening_asks_keywords_and_page_0_once", #ASKED == 2 and asked(BASE .. "/keywords") == 1 and asked(PAGE0) == 1,
            table.concat(asked_since(0), " "))
        T("M1_the_panel_is_titled", views(world)[1]:get("sidebar/panel").title == "Marketplace")
        local all = pill(world, "all")
        T("M1_pills_are_all_and_the_site_s_keywords", all ~= nil and all.keyword == nil and all.chosen
            and pill(world, "net code") ~= nil and pill(world, ODD) ~= nil and pill(world, ODD).keyword == ODD)
        T("M1_the_page_shows_with_load_more", shown(world) == "mod:alpha|About alpha / mod:beta|About beta"
            .. " / mod:gamma|About gamma / more:Load more...", shown(world))
        mark.asked = #ASKED
        click(commands, row_of(world, "more", "Load more..."))
        step("more")

    elseif phase == "more" and #mod_rows(world) == 5 and clock > 0.5 then
        T("M3_load_more_asks_the_next_page_once", #ASKED == mark.asked + 1 and asked(PAGE1) == 1,
            table.concat(asked_since(mark.asked), " "))
        T("M3_and_appends_it", shown(world) == FIVE, shown(world))
        mark.asked = #ASKED
        local doors = mod_rows(world)
        T("M7a_two_rows_with_one_name_both_show_each_with_its_folder",
            doors[4].text == "door|modules/a/door|About door" and doors[5].text == "door|modules/b/door|About door"
            and doors[1].text == "alpha|About alpha", shown(world))
        click(commands, doors[5].id)
        step("door_b")

    elseif phase == "door_b" and row_of(world, "back", "Back") ~= nil and shown(world):find("MANIFEST", 1, true) and clock > 0.3 then
        T("M7a_the_second_door_opens_its_own_record", asked(DOOR_B) == 1 and asked(DOOR_A) == 0
            and shown(world):find("MANIFEST of modules/b/door", 1, true) ~= nil, shown(world))
        T("M4_a_row_opens_the_record_inside_the_panel", shown(world)
            == "back:Back / note:door|zz/doors modules/b/door|zz|MANIFEST of modules/b/door", shown(world))
        click(commands, row_of(world, "back", "Back"))
        step("back_b")

    elseif phase == "back_b" and #mod_rows(world) == 5 and clock > 0.3 then
        click(commands, mod_rows(world)[4].id)
        step("door_a")

    elseif phase == "door_a" and shown(world):find("MANIFEST", 1, true) and clock > 0.3 then
        T("M7a_the_first_door_opens_its_own_record", asked(DOOR_A) == 1
            and shown(world):find("MANIFEST of modules/a/door", 1, true) ~= nil, shown(world))
        click(commands, row_of(world, "back", "Back"))
        step("back_a")

    elseif phase == "back_a" and #mod_rows(world) == 5 and clock > 0.5 then
        T("M4_back_returns_to_the_same_page", shown(world) == FIVE, shown(world))
        T("M4_asking_no_page_again", asked(PAGE0) == 1 and asked(PAGE1) == 1, table.concat(asked_since(mark.asked), " "))
        mark.asked = #ASKED
        click(commands, pill(world, ODD).id)
        step("odd")

    elseif phase == "odd" and #mod_rows(world) == 1 and clock > 0.5 then
        T("M2_a_pill_asks_its_keyword_from_offset_0", asked(ODD_PAGE) == 1 and #ASKED == mark.asked + 1,
            table.concat(asked_since(mark.asked), " "))
        T("M2_and_shows_its_page_chosen", shown(world) == "mod:odd|About odd" and pill(world, ODD).chosen
            and not pill(world, "all").chosen and me(world):get("sidebar/marketplace/state").keyword == ODD, shown(world))
        click(commands, mod_rows(world)[1].id)
        step("odd_record")

    elseif phase == "odd_record" and shown(world):find("MANIFEST", 1, true) and clock > 0.3 then
        mark.asked = #ASKED
        click(commands, row_of(world, "back", "Back"))
        step("odd_back")

    elseif phase == "odd_back" and #mod_rows(world) == 1 and clock > 0.5 then
        T("M4_back_returns_to_the_same_keyword", shown(world) == "mod:odd|About odd" and pill(world, ODD).chosen
            and #ASKED == mark.asked, table.concat(asked_since(mark.asked), " "))
        failing = true
        click(commands, pill(world, "net code").id)
        step("failing")

    elseif phase == "failing" and shown(world):find("unavailable", 1, true) and clock > 0.3 then
        local text = "The marketplace is unavailable; try again later."
        T("M5_an_error_shows_its_text", shown(world) == "note:" .. text and role_of(world, text) == "text_bad"
            and asked(NET_PAGE) == 1, shown(world))
        failing = false
        click(commands, pill(world, ODD).id)
        step("odd_again")

    elseif phase == "odd_again" and #mod_rows(world) == 1 and clock > 0.5 then
        click(commands, mod_rows(world)[1].id)
        step("before_reload")

    elseif phase == "before_reload" and shown(world):find("MANIFEST", 1, true) and clock > 0.5 then
        mark.asked = #ASKED
        mark.button = buttons(world)[1]:id()
        mark.view = views(world)[1]:id()
        mark.reloads = reloads
        mark.shown = shown(world)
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
        T("M6_on_the_same_keyword_and_record", state.open and state.keyword == ODD and state.detail ~= nil
            and state.detail.module_root == "modules/odd one" and shown(world) == mark.shown, shown(world))
        T("M6_asking_nothing_twice", #ASKED == mark.asked, table.concat(asked_since(mark.asked), " "))
        click(commands, row_of(world, "back", "Back"))
        step("reloaded_back")

    elseif phase == "reloaded_back" and #mod_rows(world) == 1 and clock > 0.5 then
        T("M6_and_its_list_is_there_unasked", shown(world) == "mod:odd|About odd" and #ASKED == mark.asked,
            table.concat(asked_since(mark.asked), " "))
        local known = {
            [BASE .. "/keywords"] = true, [PAGE0] = true, [PAGE1] = true, [ODD_PAGE] = true, [NET_PAGE] = true,
            [DOOR_A] = true, [DOOR_B] = true, [ODD_RECORD] = true,
        }
        local strays = {}
        for _, a in ipairs(ASKED) do
            if not known[a.url] then strays[#strays + 1] = a.url end
        end
        T("M7_every_address_is_one_built_from_typed_values_percent_encoded", #strays == 0 and asked(ODD_RECORD) == 2,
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
        commands:entity(player):remove("sidebar/marketplace")
        step("removed")

    elseif phase == "removed" and clock > 1 then
        local p = me(world)
        local http = p:has("core/http") and p:get("core/http") or {}
        T("U1_taken_off_its_asks_and_answers_go", http["sidebar/marketplace/page"] == nil
            and http["sidebar/marketplace/keywords"] == nil and http["sidebar/marketplace/record"] == nil
            and not p:has("sidebar/marketplace/page") and not p:has("sidebar/marketplace/keywords")
            and not p:has("sidebar/marketplace/record") and not p:has("core/http"))
        T("U1_and_its_button_and_panel", #buttons(world) == 0 and #views(world) == 0
            and #world:query({ with = { "sidebar/marketplace/row" } }) == 0)
        phase = "done"
        finish()
    end

    if phase ~= "done" and clock > 10 then
        T((AWAITS[phase] or "Z") .. "_stuck_in_" .. phase, false, "stuck in phase '" .. phase .. "': " .. shown(world)
            .. " asked " .. table.concat(asked_since(0), " "))
        phase = "done"
        finish()
    end
end):in_set("zz/marketplace/suite")
