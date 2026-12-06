-- The Avatar panel, in the sidebar of this client's own player in VR (`player/vr` adds it): how the
-- body's tracking stands, the player's height measured into `vr/avatar/calibration`, a "Seated"
-- switch that raises this client's tracking space by `camera/vr/lift`, and switches for
-- `vr/avatar/debug` on this client's own player. It reads only while open.
--
-- vr/avatar/panel = {
--     interval = <seconds between refreshes>,
--     width = <panel pixels>,
-- }
--
-- vr/avatar/panel/state = {
--     open = <whether the panel is open>,
--     skeleton, targets, poles = <which parts of `vr/avatar/debug` are on>,
--     others = <whether `vr/avatar/debug` draws every other body too>,
--     measure_at = <seconds: when the height is measured, after the countdown; false when not>,
--     seated = <whether the "Seated" switch is on; not kept between sessions>,
-- }
--
-- vr/avatar/panel/button = {}
--
-- vr/avatar/panel/view = {
--     next = <seconds: when the next refresh is due>,
-- }
--
-- vr/avatar/panel/status = { line = <1 the rig, 2 its unmapped roles, 3 the tracking, 4 the calibration,
--                                     5 seated or standing> }
-- vr/avatar/panel/toggle = { part = <"skeleton", "targets", "poles" or "others"> }
-- vr/avatar/panel/measure = {}: the "Measure height" button
-- vr/avatar/panel/seat = {}: the "Seated" switch

local Time = require("bevy::time::Time")
local On = require("bevy::ecs::prelude::On")
local Pointer = require("bevy::picking::prelude::Pointer")
local Click = require("bevy::picking::prelude::Click")

local PARTS = { "skeleton", "targets", "poles", "others" }
local LABELS = { skeleton = "Skeleton", targets = "Targets", poles = "Elbow poles", others = "Other players" }
local CONF = { [0] = "lost", [1] = "stale", [2] = "tracked" }
-- Seconds to stand up straight after the click.
local COUNTDOWN = 3
-- Metres between standing and seated eyes: less than MIN_LIFT is standing, more than MAX_LIFT is not
-- a person sitting up.
local MIN_LIFT, MAX_LIFT = 0.1, 1.2

local function write_text(line, text)
    if line:get("Text") ~= text then
        line:patch({ Text = { text = text } })
    end
end

-- What `vr/avatar/debug` should be from the switches: nil while all are off.
local function wanted(state)
    if not (state.skeleton or state.targets or state.poles) then
        return nil
    end
    return { skeleton = state.skeleton == true, targets = state.targets == true, poles = state.poles == true,
        others = state.others == true }
end

local function same(a, b)
    return a.skeleton == b.skeleton and a.targets == b.targets and a.poles == b.poles and a.others == b.others
end

-- The status lines for this client's own body.
local function status(carrier, now)
    local rig = carrier:get("vr/avatar/rig")
    local rig_line, unmapped_line
    if rig and rig.ready then
        rig_line = string.format("Rig: found, %d bones", #(carrier:get("vr/avatar/rig/bones") or {}))
        unmapped_line = #rig.unmapped > 0 and ("Unmapped: " .. table.concat(rig.unmapped, ", ")) or "Unmapped: none"
    elseif rig and rig.ready == false then
        rig_line, unmapped_line = "Rig: none, " .. tostring(rig.error), ""
    elseif rig then
        rig_line, unmapped_line = "Rig: looking for the skeleton", ""
    elseif carrier:has("vr/avatar") then
        rig_line, unmapped_line = "Rig: waits for tracking", ""
    else
        rig_line, unmapped_line = "No avatar on this player", ""
    end
    local pose = carrier:get("vr/avatar/pose/live") or carrier:get("vr/avatar/pose")
    local conf = pose and pose.conf or {}
    local tracking = string.format("Tracking: head %s, left %s, right %s",
        CONF[conf.h or 0], CONF[conf.l or 0], CONF[conf.r or 0])
    local state = carrier:get("vr/avatar/panel/state")
    local calibration = carrier:get("vr/avatar/calibration")
    local calibrated
    if state.measure_at then
        calibrated = string.format("Stand up straight: measuring in %d s", math.max(0, math.ceil(state.measure_at - now)))
    elseif calibration then
        calibrated = string.format("Height %.2f m, scale %.2f", calibration.height, calibration.scale)
    else
        calibrated = "Uncalibrated: scale 1"
    end
    local lift = carrier:get("camera/vr/lift")
    local seated = lift and string.format("Seated: view raised %.2f m", lift.y) or "Standing"
    return { rig_line, unmapped_line, tracking, calibrated, seated }
end

local function rounded(v)
    return math.floor(v * 1000 + 0.5) / 1000
end

-- The headset's height above the body's floor in world metres, as the tracking floor is the body's,
-- with the rig and the model's placing; nil without a tracked body.
local function head_height(e, models)
    local rig = e:get("vr/avatar/rig")
    local pose = e:get("vr/avatar/pose/live") or e:get("vr/avatar/pose")
    local model = e:has("Children") and models:iter_many(e:get("Children"))[1]
    if rig and rig.ready and pose and pose.h and model then
        local root, placed = e:get("Transform"), model:get("Transform")
        return (pose.h.p.y - placed.translation.y) * root.scale.y, rig, root, placed
    end
end

-- What the panel keeps through a reload lives on the carrier. Taking `vr/avatar` off the player
-- takes this state too, as its name is under that one, and leaves the panel: it starts again.
app:add_systems(First, {
    Query[{
        added = { "vr/avatar/panel" },
        optional = { "vr/avatar/panel/state" },
    }],
    Query[{
        removed = { "vr/avatar/panel/state" },
        with = { "vr/avatar/panel" },
    }],
    Commands,
}, function(carriers, stripped, commands)
    local fresh = { open = false, skeleton = false, targets = false, poles = false, others = false, measure_at = false, seated = false }
    for _, e in ipairs(carriers:iter()) do
        if not e:has("vr/avatar/panel/state") then
            commands:entity(e:id()):insert({ ["vr/avatar/panel/state"] = fresh })
        end
    end
    for _, e in ipairs(stripped:iter()) do
        commands:entity(e:id()):try_insert({ ["vr/avatar/panel/state"] = fresh })
    end
end):in_set("vr/avatar/panel/init")

-- The button goes in the bar for an owned carrier: on a new bar (the sidebar built or reloaded), and
-- on the panel itself (added, given to this client, or this mod reloaded).
app:add_systems(Update, {
    Query[{ with = { "vr/avatar/panel" } }],
    Query[{ with = { "sidebar/bar" } }],
    Query[{ with = { "vr/avatar/panel/button" } }],
    Query[{ with = { "core/net", "core/net/owns" } }],
    Commands,
}, function(carriers, bars, buttons, own, commands)
    local bar = bars:iter()[1]
    if bar == nil or not buttons:is_empty() then return end
    for _, n in ipairs(own:iter()) do
        for _, _ in ipairs(carriers:iter_many(n:get("core/net/owns"))) do
            commands:spawn({
                ["sidebar/button"] = { icon = "icons/vr.png", title = "Avatar", order = 3 },
                ["vr/avatar/panel/button"] = {},
                ChildOf = bar:id(),
            })
            return
        end
    end
end):in_set("vr/avatar/panel/add_button"):run_if({
    Query[{ added = { "sidebar/bar" } }],
    Query[{
        ["or"] = {
            added = { "vr/avatar/panel", "core/net/owner" },
            changed = { "core/net/owner" },
        },
        with = { "vr/avatar/panel", "core/net/owner" },
    }],
}, function(new_bars, new_carriers)
    return not new_bars:is_empty() or not new_carriers:is_empty()
end)

-- A new button that was open before a reload opens again, by the path a click takes, once the
-- sidebar has made it an icon.
app:add_systems(Update, {
    Query[{
        added = { "Node" },
        with = { "vr/avatar/panel/button" },
    }],
    Query[{ with = { "vr/avatar/panel", "vr/avatar/panel/state" } }],
    Query[{ with = { "sidebar/button/open" } }],
    Commands,
}, function(icons, carriers, open_buttons, commands)
    for _, icon in ipairs(icons:iter()) do
        local carrier = carriers:iter()[1]
        local state = carrier and carrier:get("vr/avatar/panel/state")
        if state ~= nil and state.open then
            local order = 0
            for _, o in ipairs(open_buttons:iter()) do
                order = math.max(order, o:get("sidebar/button/open").order)
            end
            commands:entity(icon:id()):insert({ ["sidebar/button/open"] = { order = order + 1 } })
        end
    end
end):in_set("vr/avatar/panel/restore")

app:add_systems(Update, {
    Query[{
        added = { "sidebar/button/open" },
        with = { "vr/avatar/panel/button" },
    }],
    Query[{ with = { "sidebar/container" } }],
    Query[{ with = { "vr/avatar/panel", Mut["vr/avatar/panel/state"] } }],
    Commands,
}, function(opened, containers, carriers, commands)
    for _, _ in ipairs(opened:iter()) do
        local container = containers:iter()[1]
        local carrier = carriers:iter_mut()[1]
        if container ~= nil and carrier ~= nil then
            commands:spawn({
                ["sidebar/panel"] = { width = carrier:get("vr/avatar/panel").width },
                ["vr/avatar/panel/view"] = {},
                ChildOf = container:id(),
            })
            if not carrier:get("vr/avatar/panel/state").open then
                carrier:patch({ ["vr/avatar/panel/state"] = { open = true } })
            end
        end
    end
end):in_set("vr/avatar/panel/open")

-- Only a button still here closing is someone closing the panel: a reload takes the button too, and
-- its edge comes the same.
app:add_systems(Update, {
    Query[{
        removed = { "sidebar/button/open" },
        with = { "vr/avatar/panel/button" },
    }],
    Query[{ with = { "vr/avatar/panel/button" } }],
    Query[{ with = { "vr/avatar/panel/view" } }],
    Query[{ with = { Mut["vr/avatar/panel/state"] } }],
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
            row:patch({ ["vr/avatar/panel/state"] = { open = false } })
        end
    end
end):in_set("vr/avatar/panel/close")

-- Timed, so it polls while open. The content is spawned once (again after a reload took it) and
-- then rewritten in place, writing only what changed; a switch shows on by its color.
app:add_systems(Update, {
    Res[Time],
    Query[{ with = { Mut["vr/avatar/panel/view"], Mut["sidebar/panel"] } }],
    Query[{
        with = { "vr/avatar/panel", "vr/avatar/panel/state" },
        optional = { "vr/avatar", "vr/avatar/rig", "vr/avatar/rig/bones", "vr/avatar/pose", "vr/avatar/pose/live",
            "vr/avatar/calibration", "camera/vr/lift" },
    }],
    Query[{ with = { "sidebar/panel/scroll" } }],
    Query[{ with = { "vr/avatar/panel/status", Mut["Text"] } }],
    Query[{ with = { "vr/avatar/panel/toggle", Mut["ui/style"] } }],
    Query[{ with = { "vr/avatar/panel/seat", Mut["ui/style"] } }],
    Commands,
}, function(time, views, carriers, scrolls, lines, toggles, seats, commands)
    local view = views:iter_mut()[1]
    local carrier = carriers:iter()[1]
    local state = carrier:get("vr/avatar/panel/state")
    local texts = status(carrier, time:elapsed_secs())
    local parts = scrolls:iter_descendants(view:id())
    local found = lines:iter_many_mut(parts)
    if #found == 0 then
        local scroll = scrolls:iter_many(parts)[1]
        local function heading(text)
            commands:spawn({
                Text = { text = text },
                TextFont = { font_size = 13 },
                Node = { margin = { top = { Px = 6 }, bottom = { Px = 2 } } },
                ["ui/style"] = { text = "accent" },
                ChildOf = scroll:id(),
            })
        end
        local function line(i)
            commands:spawn({
                ["vr/avatar/panel/status"] = { line = i },
                Text = { text = texts[i] },
                TextFont = { font_size = 11 },
                ["ui/style"] = { text = "text" },
                ChildOf = scroll:id(),
            })
        end
        local function button(component, label, background)
            local b = commands:spawn({
                [component[1]] = component[2],
                Button = {},
                Node = {
                    padding = { left = { Px = 8 }, right = { Px = 8 }, top = { Px = 4 }, bottom = { Px = 4 } },
                    margin = { bottom = { Px = 3 } },
                },
                ["ui/style"] = { background = background, hover = "row_hover" },
                ChildOf = scroll:id(),
            })
            commands:spawn({
                Text = { text = label },
                TextFont = { font_size = 12 },
                ["ui/style"] = { text = "text" },
                ChildOf = b:id(),
            })
            return b
        end
        heading("Status")
        for i = 1, 3 do
            line(i)
        end
        heading("Calibration")
        line(4)
        button({ "vr/avatar/panel/measure", {} }, "Measure height", "row_bg"):observe(On[Pointer[Click]], {
            Res[Time],
            Query[{ with = { "vr/avatar/panel", Mut["vr/avatar/panel/state"] } }],
            Query[{ with = { Mut["vr/avatar/panel/view"] } }],
        }, function(_, clock, owners, open_views)
            for _, owner in ipairs(owners:iter_mut()) do
                owner:patch({ ["vr/avatar/panel/state"] = { measure_at = clock:elapsed_secs() + COUNTDOWN } })
            end
            for _, open in ipairs(open_views:iter_mut()) do
                open:patch({ ["vr/avatar/panel/view"] = { next = 0 } })
            end
        end)
        line(5)
        button({ "vr/avatar/panel/seat", {} }, "Seated", state.seated and "accent" or "row_bg"):observe(On[Pointer[Click]], {
            Query[{ with = { "vr/avatar/panel", Mut["vr/avatar/panel/state"] } }],
            Query[{ with = { Mut["vr/avatar/panel/view"] } }],
        }, function(_, owners, open_views)
            for _, owner in ipairs(owners:iter_mut()) do
                owner:patch({ ["vr/avatar/panel/state"] = { seated = not owner:get("vr/avatar/panel/state").seated } })
            end
            for _, open in ipairs(open_views:iter_mut()) do
                open:patch({ ["vr/avatar/panel/view"] = { next = 0 } })
            end
        end)
        heading("Debug")
        for _, part in ipairs(PARTS) do
            local toggle = button({ "vr/avatar/panel/toggle", { part = part } }, LABELS[part], state[part] and "accent" or "row_bg")
            toggle:observe(On[Pointer[Click]], {
                Query[{ with = { "vr/avatar/panel/toggle" } }],
                Query[{ with = { "vr/avatar/panel", Mut["vr/avatar/panel/state"] } }],
                Query[{ with = { Mut["vr/avatar/panel/view"] } }],
            }, function(event, clicked, owners, open_views)
                local row = clicked:get(event.entity)
                if row == nil then return end
                local which = row:get("vr/avatar/panel/toggle").part
                for _, owner in ipairs(owners:iter_mut()) do
                    local now = owner:get("vr/avatar/panel/state")
                    owner:patch({ ["vr/avatar/panel/state"] = { [which] = not now[which] } })
                end
                for _, open in ipairs(open_views:iter_mut()) do
                    open:patch({ ["vr/avatar/panel/view"] = { next = 0 } })
                end
            end)
        end
    else
        for _, line in ipairs(found) do
            write_text(line, texts[line:get("vr/avatar/panel/status").line])
        end
        for _, toggle in ipairs(toggles:iter_many_mut(parts)) do
            local role = state[toggle:get("vr/avatar/panel/toggle").part] and "accent" or "row_bg"
            if toggle:get("ui/style").background ~= role then
                toggle:patch({ ["ui/style"] = { background = role } })
            end
        end
        local seat_role = state.seated and "accent" or "row_bg"
        for _, seat in ipairs(seats:iter_many_mut(parts)) do
            if seat:get("ui/style").background ~= seat_role then
                seat:patch({ ["ui/style"] = { background = seat_role } })
            end
        end
    end
    view:patch({ ["vr/avatar/panel/view"] = { next = time:elapsed_secs() + carrier:get("vr/avatar/panel").interval } })
    if view:get("sidebar/panel").title == nil then
        view:patch({ ["sidebar/panel"] = { title = "Avatar" } })
    end
end):in_set("vr/avatar/panel/refresh"):after("vr/avatar/panel/close"):run_if({
    Res[Time],
    Query[{ with = { "vr/avatar/panel/view" } }],
    Query[{ with = { "vr/avatar/panel", "vr/avatar/panel/state" } }],
    Query[{ with = { "sidebar/panel/scroll" } }],
}, function(time, views, carriers, scrolls)
    local view = views:iter()[1]
    if view == nil or carriers:is_empty() then
        return false
    end
    return time:elapsed_secs() >= view:get("vr/avatar/panel/view").next
        and #scrolls:iter_many(scrolls:iter_descendants(view:id())) > 0
end)

-- Timed while a measurement is under way, so it polls then. When the countdown ends, the headset's
-- height above the floor is the player's (the tracking floor is the body's), and the scale grows the
-- avatar's eyes, at the size the world draws it, to that height.
app:add_systems(Update, {
    Res[Time],
    Query[{
        with = { "vr/avatar/panel", Mut["vr/avatar/panel/state"], "Transform" },
        optional = { "vr/avatar/rig", "vr/avatar/pose/live", "vr/avatar/pose", "Children" },
    }],
    Query[{ with = { "animation/model", "Transform" } }],
    Commands,
}, function(time, carriers, models, commands)
    local now = time:elapsed_secs()
    for _, e in ipairs(carriers:iter_mut()) do
        local state = e:get("vr/avatar/panel/state")
        if state.measure_at and now >= state.measure_at then
            e:patch({ ["vr/avatar/panel/state"] = { measure_at = false } })
            local height, rig, root, placed = head_height(e, models)
            if height then
                local scale = height / (rig.measure.eye_height * placed.scale.y * root.scale.y)
                if height >= 0.5 and height <= 2.5 and scale >= 0.5 and scale <= 2 then
                    commands:entity(e:id()):insert({ ["vr/avatar/calibration"] = { height = rounded(height), scale = rounded(scale) } })
                else
                    print(string.format("[vr/avatar/panel] measured %.2f m, scale %.2f: out of range, not kept", height, scale))
                end
            else
                print("[vr/avatar/panel] no tracked body to measure")
            end
        end
    end
end):in_set("vr/avatar/panel/measure"):run_if({
    Query[{ with = { "vr/avatar/panel", "vr/avatar/panel/state" } }],
}, function(carriers)
    for _, e in ipairs(carriers:iter()) do
        if e:get("vr/avatar/panel/state").measure_at then
            return true
        end
    end
    return false
end)

-- "Seated" on: the tracking space rises by the standing eye height less the headset's height now,
-- so the view, the hands and the body every client sees stand. Standing is the calibration's height,
-- or the avatar's eyes at the size the world draws it. A switch with no tracked body, or a head
-- already near that high, goes off again. This mod adds `camera/vr/lift`, so it takes it off: the switch
-- off, or the panel gone from the player.
app:add_systems(First, {
    Query[{
        changed = { "vr/avatar/panel/state" },
        with = { "vr/avatar/panel", "Transform" },
        optional = { "camera/vr", "camera/vr/lift", "vr/avatar/rig", "vr/avatar/pose/live", "vr/avatar/pose",
            "vr/avatar/calibration", "Children" },
    }],
    Query[{ removed = { "vr/avatar/panel" } }],
    Query[{ with = { "animation/model", "Transform" } }],
    Commands,
}, function(switched, left, models, commands)
    for _, e in ipairs(switched:iter()) do
        local seated, lift = e:get("vr/avatar/panel/state").seated, e:get("camera/vr/lift")
        if seated and lift == nil then
            local head, rig, root, placed = head_height(e, models)
            local y
            if head and e:has("camera/vr") then
                local calibration = e:get("vr/avatar/calibration")
                y = (calibration and calibration.height or rig.measure.eye_height * placed.scale.y * root.scale.y) - head
            end
            if y and y >= MIN_LIFT and y <= MAX_LIFT then
                commands:entity(e:id()):insert({ ["camera/vr/lift"] = { y = rounded(y) } })
            else
                print(y and string.format("[vr/avatar/panel] seated: the head is %.2f m from standing, not raised", y)
                    or "[vr/avatar/panel] seated: no tracked body to raise")
                commands:entity(e:id()):patch({ ["vr/avatar/panel/state"] = { seated = false } })
            end
        elseif not seated and lift ~= nil then
            commands:entity(e:id()):remove("camera/vr/lift")
        end
    end
    for _, e in ipairs(left:iter()) do
        local carrier = commands:get_entity(e:id())
        if carrier ~= nil then
            carrier:try_remove("camera/vr/lift")
        end
    end
end):in_set("vr/avatar/panel/seat"):run_if({
    Query[{ changed = { "vr/avatar/panel/state" }, with = { "vr/avatar/panel" } }],
    Query[{ removed = { "vr/avatar/panel" } }],
}, function(switched, left)
    return not switched:is_empty() or not left:is_empty()
end)

-- The switches set `vr/avatar/debug` on the player carrying the panel. This mod adds it, so it
-- takes it off again: all switches off, or the panel gone from the player (out of VR).
app:add_systems(First, {
    Query[{ changed = { "vr/avatar/panel/state" }, with = { "vr/avatar/panel" }, optional = { "vr/avatar/debug" } }],
    Query[{ removed = { "vr/avatar/panel" } }],
    Commands,
}, function(switched, left, commands)
    for _, carrier in ipairs(switched:iter()) do
        local want = wanted(carrier:get("vr/avatar/panel/state"))
        local have = carrier:get("vr/avatar/debug")
        if want == nil then
            if have ~= nil then
                commands:entity(carrier:id()):try_remove("vr/avatar/debug")
            end
        elseif have == nil or not same(have, want) then
            commands:entity(carrier:id()):try_insert({ ["vr/avatar/debug"] = want })
        end
    end
    for _, gone in ipairs(left:iter()) do
        commands:entity(gone:id()):try_remove("vr/avatar/debug")
    end
end):in_set("vr/avatar/panel/apply"):run_if({
    Query[{ changed = { "vr/avatar/panel/state" }, with = { "vr/avatar/panel" } }],
    Query[{ removed = { "vr/avatar/panel" } }],
}, function(switched, left)
    return not switched:is_empty() or not left:is_empty()
end)

return {
    defaults = {
        ["vr/avatar/panel"] = {
            interval = 0.25,
            width = 300,
        },
        ["vr/avatar/panel/view"] = {
            next = 0,
        },
    },
}
