-- The sidebar: an icon bar at the left edge, one icon per `sidebar/button`, and the panels the
-- buttons open beside it. Escape opens it; while it is open, Escape closes the newest open
-- panel, or the sidebar when none is open. A panel mod spawns its own button into the bar
-- when a bar appears; the sidebar makes it an icon, and the panel mod opens its panel while
-- the button carries `sidebar/button/open`, which a click on the icon toggles. Everything
-- in the container goes with it, so a new bar gets new buttons. Only the local player's
-- sidebar is drawn.
--
-- sidebar = {}
--
-- sidebar/open = {}: present while the sidebar is open.
--
-- sidebar/button = {
--     icon = <image path>,
--     title = <text>,
--     order = <position in the bar>,
-- }
--
-- sidebar/button/open = {
--     order = <one above the open entities' highest when it opened; Escape closes the highest>,
-- }: on a button while its panel is open, or on any other entity a panel mod opens beside it
-- (a sub-panel's row): Escape and closing the sidebar take it off wherever it is.
--
-- sidebar/container = {}
--
-- sidebar/bar = {}

local On = require("bevy::ecs::prelude::On")
local Pointer = require("bevy::picking::prelude::Pointer")
local Click = require("bevy::picking::prelude::Click")
local AssetServer = require("bevy::asset::AssetServer")

app:add_systems(First, {
    Query[{
        ["or"] = {
            added = { "sidebar", "core/net/owner", "input" },
            changed = { "core/net/owner" },
        },
        with = { "sidebar", "core/net/owner", "input" },
    }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(players, own, commands)
    local arrived = {}
    for _, e in ipairs(players:iter()) do
        if own:contains(e:get("core/net/owner")) then arrived[#arrived + 1] = e end
    end
    for _, e in ipairs(arrived) do
        commands:entity(e:id()):patch({
            ["input/game"] = { sidebar = { toggle = { key = "Escape" } } },
            ["input/ui"] = { sidebar = { toggle = { key = "Escape" } } },
        })
    end
end):in_set("sidebar/setup")

-- One container for every local player with `input`: built when one is here and there is none, and
-- despawned when `sidebar` goes and none is left. A player leaving for another world loses its
-- owner, not `sidebar`, so it finds the same sidebar when it comes back. Each edge has this system
-- look again at who is here now. Two can hold the
-- sidebar at once (a predicted crossing's stand-in, then the real player), and their edges come
-- in either order. A UI root of its own: a UI node under the player would not be laid out. Shown if
-- the sidebar is open already (a reload: `sidebar/open` gets no new edge). The bar gets its parent
-- in the flush that spawns it, so it is never laid out as a UI root.
app:add_systems(First, {
    Query[{
        ["or"] = {
            added = { "sidebar", "core/net/owner", "input" },
            changed = { "core/net/owner" },
        },
    }],
    Query[{ removed = { "sidebar" } }],
    Query[{ with = { "sidebar", "core/net/owner", "input" }, optional = { "sidebar/open" } }],
    Query[{ with = { "sidebar/container" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(touched, dropped, players, containers, own, commands)
    if touched:is_empty() and dropped:is_empty() then return end
    local first
    for _, p in ipairs(players:iter()) do
        if first == nil and own:contains(p:get("core/net/owner")) then first = p end
    end
    if first == nil and not dropped:is_empty() then
        for _, c in ipairs(containers:iter()) do
            commands:entity(c:id()):despawn()
        end
    elseif first ~= nil and containers:is_empty() then
        local container = commands:spawn({
            ["sidebar/container"] = {},
            Node = {
                position_type = "Absolute",
                left = { Px = 0 },
                top = { Px = 0 },
                bottom = { Px = 0 },
                flex_direction = "Row",
                align_items = "Stretch",
                display = first:has("sidebar/open") and "Flex" or "None",
            },
            GlobalZIndex = { value = 100 },
        })
        container:add_child(commands:spawn({
            ["sidebar/bar"] = {},
            Node = {
                width = { Px = 48 },
                height = { Percent = 100 },
                flex_direction = "Column",
                align_items = "Center",
                row_gap = { Px = 4 },
                padding = { left = { Px = 4 }, right = { Px = 4 }, top = { Px = 4 }, bottom = { Px = 4 } },
            },
            ["ui/style"] = { background = "icon_bar_bg" },
        }):id())
    end
end):in_set("sidebar/build")

-- The player left this world, or is another connection's now: its sidebar closes. The edge also
-- comes for a player that despawned, which `try_remove` leaves alone.
app:add_systems(First, {
    Query[{
        ["or"] = { removed = { "core/net/owner" }, changed = { "core/net/owner" } },
        with = { "sidebar/open" },
        optional = { "core/net/owner" },
    }],
    Query[{ with = { "sidebar/open" }, optional = { "core/net/owner" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(away, opened, own, commands)
    for _, e in ipairs(away:iter()) do
        local live = opened:get(e:id())
        local owner = live and live:get("core/net/owner")
        if not (owner ~= nil and own:contains(owner)) then
            commands:entity(e:id()):try_remove("sidebar/open")
        end
    end
end):in_set("sidebar/away")

-- `sidebar` removed: its bindings go. The edge also comes for a player that despawned: only
-- bindings still there are taken off.
app:add_systems(First, {
    Query[{
        removed = { "sidebar" },
        optional = { "input" },
    }],
    Query[{ with = { Mut["input/game"] } }],
    Query[{ with = { Mut["input/ui"] } }],
}, function(removed, game_bindings, ui_bindings)
    for _, e in ipairs(removed:iter()) do
        -- If `input` went too, its bindings go with it, and a patch landing after that would bring them back.
        if e:has("input") then
            for _, b in ipairs(game_bindings:iter_many_mut({ e:id() })) do
                b:patch({ ["input/game"] = { sidebar = null } })
            end
            for _, b in ipairs(ui_bindings:iter_many_mut({ e:id() })) do
                b:patch({ ["input/ui"] = { sidebar = null } })
            end
        end
    end
end):in_set("sidebar/removed")

-- Escape in game input opens the sidebar. Escape in UI input closes the newest open entity (a
-- button's panel, or a sub-panel a panel mod opened with `sidebar/button/open`),
-- or the sidebar when none is open.
app:add_systems(Update, {
    Query[{
        added = { "input/game/sidebar/toggle" },
        with = { "sidebar", "core/net/owner" },
    }],
    Query[{
        added = { "input/ui/sidebar/toggle" },
        with = { "sidebar", "core/net/owner" },
    }],
    Query[{ with = { "sidebar/button/open" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(opening, closing, open_buttons, own, commands)
    for _, e in ipairs(opening:iter()) do
        if own:contains(e:get("core/net/owner")) then
            commands:entity(e:id()):insert({ ["sidebar/open"] = {} })
        end
    end
    for _, e in ipairs(closing:iter()) do
        if not own:contains(e:get("core/net/owner")) then goto next_closing end
        do
        local newest, newest_order
        for _, b in ipairs(open_buttons:iter()) do
            local opened = b:get("sidebar/button/open")
            if newest == nil or opened.order > newest_order then
                newest, newest_order = b, opened.order
            end
        end
        if newest ~= nil then
            commands:entity(newest:id()):remove("sidebar/button/open")
        else
            commands:entity(e:id()):remove("sidebar/open")
        end
        end
        ::next_closing::
    end
end):in_set("sidebar/toggle")

-- Opening shows the sidebar and gives the player the cursor and UI input.
app:add_systems(Update, {
    Query[{
        added = { "sidebar/open" },
        with = { "sidebar", "input" },
    }],
    Query[{ with = { "sidebar/container", Mut["Node"] } }],
    Commands,
}, function(opened, containers, commands)
    for _, e in ipairs(opened:iter()) do
        for _, c in ipairs(containers:iter_mut()) do
            c:patch({ Node = { display = "Flex" } })
        end
        commands:entity(e:id()):patch({ ["input/mode"] = { mode = "input/ui", show_cursor = true } })
    end
end):in_set("sidebar/show"):after("sidebar/toggle")

-- Closing hides it, closes every panel, and gives game input back. The edge also comes for a
-- player that despawned: only one still here gets game input back.
app:add_systems(Update, {
    Query[{
        removed = { "sidebar/open" },
        with = { "sidebar" },
    }],
    Query[{ with = { "sidebar/container", Mut["Node"] } }],
    -- Game input comes back only to `input` that is still there: a patch would bring it back whole.
    Query[{ with = { "sidebar", "input" } }],
    Query[{ with = { "sidebar/button/open" } }],
    Commands,
}, function(closed, containers, players, open_buttons, commands)
    for _, e in ipairs(closed:iter()) do
        for _, c in ipairs(containers:iter_mut()) do
            c:patch({ Node = { display = "None" } })
        end
        for _, p in ipairs(players:iter_many({ e:id() })) do
            commands:entity(p:id()):patch({ ["input/mode"] = { mode = "input/game", show_cursor = false } })
        end
        for _, b in ipairs(open_buttons:iter()) do
            commands:entity(b:id()):remove("sidebar/button/open")
        end
    end
end):in_set("sidebar/hide"):after("sidebar/toggle")

-- A new button becomes an icon.
app:add_systems(Update, {
    Query[{ added = { "sidebar/button" } }],
    Res[AssetServer],
    Commands,
}, function(buttons, asset_server, commands)
    for _, b in ipairs(buttons:iter()) do
        local button = b:get("sidebar/button")
        local icon = commands:entity(b:id())
        icon:patch({
            Button = {},
            Node = {
                width = { Px = 36 },
                height = { Px = 36 },
                justify_content = "Center",
                align_items = "Center",
            },
            BorderRadius = {
                top_left = { Px = 6 }, top_right = { Px = 6 },
                bottom_left = { Px = 6 }, bottom_right = { Px = 6 },
            },
            ["ui/style"] = { background = "icon_bg", hover = "icon_hover" },
        })
        -- A click opens the button's panel, or closes it.
        icon:observe(On[Pointer[Click]], {
            Query[{ with = { "sidebar/button/open" } }],
            Commands,
        }, function(event, open, commands)
            if open:contains(event.entity) then
                commands:entity(event.entity):remove("sidebar/button/open")
            else
                local order = 0
                for _, o in ipairs(open:iter()) do
                    local opened = o:get("sidebar/button/open")
                    order = math.max(order, opened.order)
                end
                commands:entity(event.entity):insert({ ["sidebar/button/open"] = { order = order + 1 } })
            end
        end)
        -- A VM with no image loader (a headless one) refuses the load, and the icon shows the letter.
        local loaded, image = false, nil
        if button.icon ~= nil then
            loaded, image = pcall(function() return asset_server:load(button.icon) end)
        end
        if loaded then
            icon:add_child(commands:spawn({
                ImageNode = { image = image },
                Node = { width = { Px = 28 }, height = { Px = 28 } },
            }):id())
        else
            icon:add_child(commands:spawn({
                Text = { text = string.sub(button.title or "?", 1, 1) },
                TextFont = { font_size = 18 },
                ["ui/style"] = { text = "text_dim" },
            }):id())
        end
    end
end):in_set("sidebar/icons")

-- The bar keeps its icons in `order`.
app:add_systems(Update, {
    Query[{ added = { "sidebar/button" } }],
    Query[{ with = { "sidebar/bar" } }],
    Query[{ with = { "sidebar/button" } }],
    Commands,
}, function(new_buttons, bars, buttons, commands)
    for _, _ in ipairs(new_buttons:iter()) do
        for _, bar in ipairs(bars:iter()) do
            local icons = buttons:iter_many(buttons:iter_descendants(bar:id()))
            table.sort(icons, function(a, b)
                local first, second = a:get("sidebar/button"), b:get("sidebar/button")
                return first.order < second.order
            end)
            local row = commands:entity(bar:id())
            for i, b in ipairs(icons) do
                row:insert_child(i - 1, b:id())
            end
        end
        break
    end
end):in_set("sidebar/order")

-- An icon shows whether its panel is open.
app:add_systems(Update, {
    Query[{
        added = { "sidebar/button/open" },
        with = { "Node" },
    }],
    Commands,
}, function(opened, commands)
    for _, b in ipairs(opened:iter()) do
        commands:entity(b:id()):patch({ ["ui/style"] = { background = "icon_active", hover = "icon_active_hover" } })
    end
end):in_set("sidebar/icon_open")

-- The edge also comes for a button that despawned: only one still here is restyled.
app:add_systems(Update, {
    Query[{
        removed = { "sidebar/button/open" },
        with = { "Node" },
    }],
    Query[{ with = { "sidebar/button", "Node", Mut["ui/style"] } }],
}, function(closed, icons)
    local ids = {}
    for _, b in ipairs(closed:iter()) do
        ids[#ids + 1] = b:id()
    end
    for _, b in ipairs(icons:iter_many_mut(ids)) do
        b:patch({ ["ui/style"] = { background = "icon_bg", hover = "icon_hover" } })
    end
end):in_set("sidebar/icon_closed"):after("sidebar/toggle"):after("sidebar/hide")
