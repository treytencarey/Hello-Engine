-- --host (windowed: where the list ends is its layout, and layout needs a window)
-- The marketplace list asking its next page as it scrolls near its end. The suite stands in for the
-- Hello Site as `test_marketplace.lua` does: each `core/http` entry is marked sent between core/http's
-- clear and its send, recorded, and answered the next frame by its address. The wheel turns as
-- Bevy's picking triggers it, a Pointer<Scroll> on the list's scroll area.
--
-- M3  a page taller than the panel asks nothing more until the list is scrolled near its end; then
--     the next page is asked once and added; the last page (no more to come) asks nothing further
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local json = require("modules/core/dkjson.lua")
local bevy = require("bevy::prelude")
local Pointer = require("bevy::picking::prelude::Pointer")
local Click = require("bevy::picking::prelude::Click")
local Scroll = require("bevy::picking::prelude::Scroll")
local HttpResponse = require("hello::networking::HttpResponse")

local MessageWriter = bevy.MessageWriter

local suite = helpers.create_suite("MarketplaceScrollSuite")
local T = suite.assert_test

local BASE = "http://zz.invalid/api/marketplace"
local SIZE = 30

local camera, player, own_net

app:add_systems(Startup, { Commands }, function(commands)
    own_net = commands:spawn({
        ["core/world/net"] = { mode = "client" },
        ["core/net"] = { mode = "client", name = "zzmarketscroll" },
        ["core/net/sync"] = false,
    }):id()
    commands:spawn({ ["ui/theme/dark"] = {} })
    camera = commands:spawn({ Camera2d = {}, Camera = { order = 0 } }):id()
    player = commands:spawn({
        ["zz/player"] = {},
        input = {},
        ["input/mode"] = { mode = "input/game" },
        sidebar = {},
        ["sidebar/marketplace"] = { url = BASE, page_size = SIZE },
        ["core/net/sync"] = false,
    }):id()
end)

-- The player becomes this client's once the net has declared ownership: an owner edge that comes
-- before the pair is declared finds no `core/net/owns` to join, and is spent.
local given = false
app:add_systems(Update, { Query[{ with = { "LuaRelationship" } }], Commands }, function(declared, commands)
    if given then return end
    for _, d in ipairs(declared:iter()) do
        if d:get("LuaRelationship").source == "core/net/owner" then given = true end
    end
    if not given then return end
    commands:entity(player):insert({ ["core/net/owner"] = own_net })
end)

-- THE SITE: two full pages, then four mods and no more.
local function page(offset, count, more)
    local mods = {}
    for i = 1, count do
        local n = offset + i
        mods[#mods + 1] = { repo = "zz/m" .. n, module_root = "modules/m" .. n, slug = "m" .. n, summary = "About m" .. n,
            keywords = {}, sides = { "client" } }
    end
    return { mods = mods, has_more = more }
end

local function page_url(offset) return BASE .. "/mods?offset=" .. offset .. "&limit=" .. SIZE end
local P0, P1, P2, P3 = page_url(0), page_url(SIZE), page_url(2 * SIZE), page_url(3 * SIZE)
local PAGES = { [P0] = page(0, SIZE, true), [P1] = page(SIZE, SIZE, true), [P2] = page(2 * SIZE, 4, false) }

local ASKED = {}
local pending = {}

app:add_systems(Last, { World }, function(world)
    for _, e in ipairs(world:query({ with = { "core/http" }, optional = { "core/http/sent" } })) do
        local sent = e:get("core/http/sent") or {}
        local marks = {}
        for name, req in pairs(e:get("core/http") or {}) do
            if sent[name] == nil then
                marks[name] = true
                ASKED[#ASKED + 1] = req.url
                local body = PAGES[req.url]
                pending[#pending + 1] = { entity = e:id(), answer = name, status = body and 200 or 404,
                    body = json.encode(body or { error = "zz unknown" }) }
            end
        end
        if next(marks) then e:patch({ ["core/http/sent"] = marks }) end
    end
end):in_set("zz/marketplace_scroll/site"):after("core/http/clear"):before("core/http/send")

app:add_systems(First, { MessageWriter[HttpResponse] }, function(responses)
    for _, r in ipairs(pending) do
        responses:write({ entity = r.entity, answer = r.answer, status = r.status, body = r.body, error = "" })
    end
    pending = {}
end):in_set("zz/marketplace_scroll/answer")

local function asked(url)
    local n = 0
    for _, a in ipairs(ASKED) do
        if a == url then n = n + 1 end
    end
    return n
end

local function click(commands, entity)
    commands:trigger(Pointer[Click], {
        entity = entity,
        pointer_location = { target = { None = { width = 0, height = 0 } } },
        event = { button = "Primary", hit = { camera = camera } },
    })
end

-- Wheel steps down the list (a negative `y` scrolls toward the end).
local function wheel(commands, entity, y)
    commands:trigger(Pointer[Scroll], {
        entity = entity,
        pointer_location = { target = { None = { width = 0, height = 0 } } },
        event = { unit = "Line", y = y, hit = { camera = camera } },
    })
end

local function button(world)
    return world:query({ with = { "sidebar/marketplace/button" }, optional = { "Node" } })[1]
end

local function view(world)
    return world:query({ with = { "sidebar/marketplace/view" } })[1]
end

local function mods(world)
    local v = view(world)
    return v and #v:get("sidebar/marketplace/view").mods or 0
end

-- The list's scroll area, with its layout.
local function area(world)
    local v = view(world)
    if v == nil then return nil end
    return world:query({ iter_many = world:descendants(v:id()), with = { "sidebar/panel/scroll" }, optional = { "ComputedNode" } })[1]
end

local function room(world)
    local a = area(world)
    local node = a and a:get("ComputedNode")
    if node == nil then return "none" end
    return string.format("content %.0f size %.0f offset %.0f", node.content_size.y, node.size.y,
        a:get("sidebar/panel/scroll").offset)
end

local AWAITS = { button = "M3", icon = "M3", first = "M3", second = "M3", third = "M3", last = "M3" }

local phase, clock = "button", 0
local mark = {}

app:add_systems(Update, { World, Commands }, function(world, commands)
    clock = clock + (world:delta_time() or 0)
    local function step(next_phase) phase, clock = next_phase, 0 end

    if phase == "button" and button(world) ~= nil and button(world):has("Node") and clock > 0.5 then
        commands:entity(player):insert({ ["sidebar/open"] = {} })
        step("icon")

    elseif phase == "icon" and clock > 0.3 then
        click(commands, button(world):id())
        step("first")

    -- the first page laid out, taller than the panel, left at the top for a while
    elseif phase == "first" and mods(world) == SIZE and clock > 1.5 then
        local a = area(world)
        local node = a and a:get("ComputedNode")
        T("M3_a_page_taller_than_the_panel_asks_nothing_more_at_the_top", node ~= nil
            and node.content_size.y > node.size.y + 200 and asked(P0) == 1 and asked(P1) == 0 and #ASKED == 1,
            room(world) .. " asked " .. table.concat(ASKED, " "))
        wheel(commands, a:id(), -1000)
        step("second")

    elseif phase == "second" and mods(world) == 2 * SIZE and clock > 1.5 then
        T("M3_scrolled_near_its_end_the_next_page_is_asked_once_and_added", asked(P1) == 1 and asked(P2) == 0
            and #ASKED == 2 and view(world):get("sidebar/marketplace/view").mods[SIZE + 1].slug == "m" .. (SIZE + 1),
            room(world) .. " asked " .. table.concat(ASKED, " "))
        wheel(commands, area(world):id(), -1000)
        step("third")

    elseif phase == "third" and mods(world) == 2 * SIZE + 4 and clock > 1.5 then
        T("M3_and_again_for_the_page_after", asked(P2) == 1 and #ASKED == 3, table.concat(ASKED, " "))
        mark.asked = #ASKED
        wheel(commands, area(world):id(), -1000)
        step("last")

    elseif phase == "last" and clock > 1.5 then
        T("M3_the_last_page_asks_nothing_further", #ASKED == mark.asked and asked(P3) == 0
            and asked(P0) == 1 and asked(P1) == 1 and asked(P2) == 1, room(world) .. " asked " .. table.concat(ASKED, " "))
        phase = "done"
        suite.finish("MARKETPLACE_SCROLL")
    end

    if phase ~= "done" and clock > 10 then
        T((AWAITS[phase] or "Z") .. "_stuck_in_" .. phase, false, "stuck in phase '" .. phase .. "' with " .. mods(world)
            .. " mods, " .. room(world) .. ", asked " .. table.concat(ASKED, " "))
        phase = "done"
        suite.finish("MARKETPLACE_SCROLL")
    end
end):in_set("zz/marketplace_scroll/suite")
