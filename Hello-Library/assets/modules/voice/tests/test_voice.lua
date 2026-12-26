-- --host --headless
-- `voice` on a server, headless, over the library's real `voip`: each case sends a frame as a client
-- does and reads who the relay passed it on to. The suite stands in for the clients: their
-- connections, their players owned by them, and the `core/net/received` core writes for each frame.
-- Channels are written into `voice/channels` as their writers (a radio, a party) would, each under
-- its own key.
--
-- Players 2, 3 and 4 stand at 0, 5 and 100 m; 5 comes later.
--
--   L1 near: sent to the one within reach, not the one far off, both ways; the far one to nobody
--   L2 22.5 m, past `far` but within the margin: sent; 23.5 m: not
--   L3 walks into reach, and out again: sent, then not, within a look; standing still, nothing written
--   L4 one on a channel: no further than before; both on "radio", 100 m apart: sent at once, both
--      ways, and to one nearby with none too, the channels synced from the server; on different
--      channels ("radio" and "party"): not; a second writer puts the far one on "radio" too: sent;
--      that writer's entry taken out, the first writer's kept: not; the channels taken off, their sync
--      entry goes
--   L5 a player arrives far off, and speaks as soon as they are a participant: sent to nobody
--   L6 another mod's list: kept, and adds to this one's
--   L7 a player gone: off every list
--   L8 the server half reloaded (edited, then put back): the same lists
--   L9 `voice` gone: its entries go, the other mod's stays, and everyone is sent it

require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local bevy = require("bevy::prelude")
local Time = require("bevy::time::Time")
local helpers = require("modules/core/test_helpers.lua")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("VoiceSuite")
local T = suite.assert_test

local net, carrier
local c, player = {}, {}

local function arrive(commands, id, x)
    c[id] = commands:spawn({ ["core/net/connection"] = { client_id = id, observer = false }, ["core/net/sync"] = false, ChildOf = net }):id()
    player[id] = commands:spawn({
        player = { client_id = id }, ["core/net/owner"] = c[id], ["core/net/sync"] = {},
        Transform = { translation = { x = x, y = 1, z = 0 } },
    }):id()
end

app:add_systems(Startup, { World, Commands }, function(world, commands)
    Net.declare_ownership(world, commands)
    commands:insert_resource("core/hot_reload/settings", { poll_interval = 0, debounce = 0 })
    -- The players are the library's, with a body: something to stand on.
    commands:spawn({
        RigidBody3d = "Fixed", Collider3d = { cuboid = { hx = 500, hy = 0.5, hz = 50 } },
        Transform = { translation = { x = 0, y = -0.5, z = 0 } }, ["core/net/sync"] = false,
    })
    net = commands:spawn({ ["core/world/net"] = { mode = "server", name = "zzvoice", port = 15871 }, ["core/net/sync"] = false }):id()
    arrive(commands, 2, 0)
    arrive(commands, 3, 5)
    arrive(commands, 4, 100)
    carrier = commands:spawn({ voip = {}, voice = {}, ["core/net/sync"] = false }):id()
end)

-- A frame of `id`'s, as core writes it on arrival.
local outbox = {}
app:add_systems(First, { bevy.MessageWriter["core/net/received"] }, function(received)
    for _, m in ipairs(outbox) do received:write(m) end
    outbox = {}
end):in_set("zz/voice_senders")
local function speak(id, data)
    outbox[#outbox + 1] = { msg_type = "voip/frame", channel = "voip/frame", net = "zzvoice", client_id = id, codec = 2, data = data }
end

local sent = {}
app:add_systems(Last, { bevy.MessageReader["core/net/send_to_client"] }, function(sends)
    for _, s in ipairs(sends:read()) do
        if (s.msg or {}).msg_type == "voip/frame" then
            sent[s.msg.data] = sent[s.msg.data] or {}
            table.insert(sent[s.msg.data], tostring(s.client_id))
        end
    end
end):in_set("zz/voice_forwards")

-- How often any list was written.
local writes = 0
app:add_systems(Last, { Query[{ changed = { "voip/listeners" } }] }, function(changed)
    writes = writes + #changed:iter()
end):in_set("zz/voice_writes")

local reload = { file = "assets/modules/voice/server/init.lua", key = "voice/server/init.lua", seen = 0 }
app:add_systems(Update, { bevy.MessageReader["core/hot_reload/file_changed"] }, function(changed)
    for _, event in ipairs(changed:read()) do
        if tostring(event.path):gsub("\\", "/"):find(reload.key, 1, true) then reload.seen = reload.seen + 1 end
    end
end)

local phase, clock = "start", 0
local seen, tick = {}, 0

app:add_systems(Update, { World, Commands, Res[Time] }, function(world, commands, time)
    if phase == "done" then return end
    clock = clock + time:delta_secs()
    local function step(next_phase) phase, clock = next_phase, 0 end
    local function get(id, name) local e = world:get_entity(id) return e and e:has(name) and e:get(name) or nil end
    --- Who a frame named `data` went to, as "3,4"; "" for nobody.
    local function to(data)
        local out = sent[data] or {}
        table.sort(out)
        return table.concat(out, ",")
    end
    local function walk(id, x) commands:entity(player[id]):insert({ Transform = { translation = { x = x, y = 1, z = 0 } } }) end
    local function tune(id, writer, channel)
        commands:entity(player[id]):entry("voice/channels"):or_default():and_modify(function(ch) ch[writer] = channel end)
    end
    local function list(id, writer) return (get(player[id], "voip/listeners") or {})[writer or "voice"] end
    local function all_speak(tag) for id = 2, 4 do speak(id, tag .. id) end end
    local function said(tag) return string.format("2>[%s] 3>[%s] 4>[%s]", to(tag .. 2), to(tag .. 3), to(tag .. 4)) end

    if phase == "start" then
        if not (list(2) and list(3) and list(4)) and clock < 10 then return end
        if clock < 0.5 then return end
        all_speak("L1aa")
        step("near")

    elseif phase == "near" then
        if clock < 0.2 then return end
        T("L1 near sent, far not, both ways", said("L1aa") == "2>[3] 3>[2] 4>[]", said("L1aa"))
        walk(3, 22.5)
        step("edge")

    elseif phase == "edge" then
        if clock < 0.5 then return end
        if not seen.edge then
            seen.edge = true
            speak(2, "L2aa")
            clock = 0.3
            return
        end
        if to("L2aa") == "" and clock < 1 then return end
        if not seen.past then
            seen.past = true
            seen.inside = to("L2aa")
            walk(3, 23.5)
            step("past")
        end

    elseif phase == "past" then
        if clock < 0.5 then return end
        if not seen.past_sent then seen.past_sent = true speak(2, "L2bb") clock = 0.3 return end
        if seen.past_waited == nil then seen.past_waited = clock clock = 0.3 return end
        T("L2 within the margin sent, past it not", seen.inside == "3" and to("L2bb") == "", "22.5=[" .. seen.inside .. "] 23.5=[" .. to("L2bb") .. "]")
        walk(3, 10)
        step("in")

    elseif phase == "in" then
        if clock < 0.35 then return end
        if not seen.in_sent then seen.in_sent = true speak(2, "L3aa") return end
        if clock < 0.6 then return end
        walk(3, 40)
        step("out")

    elseif phase == "out" then
        if clock < 0.35 then return end
        if not seen.out_sent then seen.out_sent = true speak(2, "L3bb") return end
        if clock < 0.6 then return end
        T("L3 walked in: sent; out: not", to("L3aa") == "3" and to("L3bb") == "", "in=[" .. to("L3aa") .. "] out=[" .. to("L3bb") .. "]")
        walk(3, 5)
        step("settle")

    elseif phase == "settle" then
        if clock < 0.6 then return end
        if seen.writes == nil then seen.writes = writes end
        if clock < 1.8 then return end
        T("L3 standing still: nothing written, over four looks", writes == seen.writes, tostring(writes - seen.writes))
        tune(2, "zz/radio", "radio")
        step("one_radio")

    elseif phase == "one_radio" then
        if clock < 0.4 then return end
        if not seen.one then seen.one = true all_speak("L4aa") return end
        if clock < 0.6 then return end
        T("L4 one on a channel: no further", (get(player[2], "voice/channels") or {})["zz/radio"] == "radio"
            and said("L4aa") == "2>[3] 3>[2] 4>[]", said("L4aa"))
        -- Just after a look, so only the edge can have it there a tenth of a second later.
        seen.look = get(carrier, "voice/looked").at
        step("align")

    elseif phase == "align" then
        if get(carrier, "voice/looked").at == seen.look then return end
        seen.look = get(carrier, "voice/looked").at
        tune(4, "zz/radio", "radio")
        tick = 0
        step("both_radios")

    elseif phase == "both_radios" then
        tick = tick + 1
        if tick == 3 then
            seen.quick = list(2) and #list(2) or -1
            seen.after = get(carrier, "voice/looked").at - seen.look
            all_speak("L4bb")
        end
        if tick < 3 or clock < 0.2 then return end
        local sync = (get(player[4], "core/net/sync") or {})["voice/channels"] or {}
        T("L4 both on one channel, 100 m apart: sent, and to one nearby with none, synced from the server",
            said("L4bb") == "2>[3,4] 3>[2] 4>[2]" and sync.authority == "server", said("L4bb") .. " sync " .. tostring(sync.authority))
        T("L4 at once, before the next look", seen.quick == 2 and seen.after < 0.2, "listed=" .. seen.quick .. " after=" .. seen.after)
        tune(4, "zz/radio", "party")
        step("radio_off")

    elseif phase == "radio_off" then
        if clock < 0.1 then return end
        if not seen.off then seen.off = true all_speak("L4cc") return end
        if clock < 0.3 then return end
        T("L4 on different channels: not", said("L4cc") == "2>[3] 3>[2] 4>[]", said("L4cc"))
        tune(4, "zz/team", "radio")
        step("two_writers")

    elseif phase == "two_writers" then
        if clock < 0.1 then return end
        if not seen.two then seen.two = true all_speak("L4dd") return end
        if clock < 0.3 then return end
        seen.two_said = said("L4dd")
        tune(4, "zz/team", nil)
        step("one_writer")

    elseif phase == "one_writer" then
        if clock < 0.1 then return end
        if not seen.one_left then seen.one_left = true all_speak("L4ee") return end
        if clock < 0.3 then return end
        local ch = get(player[4], "voice/channels") or {}
        T("L4 a second writer's channel shared: sent; taken out, the first writer's kept: not",
            seen.two_said == "2>[3,4] 3>[2] 4>[2]" and said("L4ee") == "2>[3] 3>[2] 4>[]" and ch["zz/radio"] == "party"
                and ch["zz/team"] == nil, seen.two_said .. " then " .. said("L4ee"))
        tune(2, "zz/radio", nil)
        commands:entity(player[4]):remove("voice/channels")
        arrive(commands, 5, 300)
        step("arrives")

    elseif phase == "arrives" then
        -- A frame every tick from before they are a participant on.
        tick = tick + 1
        speak(5, "L5aa")
        if get(player[5], "voip/participant") ~= nil and seen.tick5 == nil then seen.tick5 = tick end
        if seen.tick5 == nil and clock < 3 then return end
        if clock < 0.5 then return end
        local p = get(player[5], "voip/participant") or {}
        if seen.unsynced == nil then
            seen.unsynced = get(player[4], "voice/channels") == nil and (get(player[4], "core/net/sync") or {})["voice/channels"] == nil
            T("L4 channels taken off: their sync entry goes", seen.unsynced, "")
        end
        T("L5 arrives far off and speaks at once: heard by nobody, shown speaking", to("L5aa") == "" and p.speaking == true, "to=[" .. to("L5aa"):sub(1, 40) .. "] speaking=" .. tostring(p.speaking))
        commands:entity(player[2]):entry("voip/listeners"):or_default():and_modify(function(l) l["zz/friends"] = { player[5] } end)
        walk(3, 40)
        step("other_mod")

    elseif phase == "other_mod" then
        if clock < 0.4 then return end
        if not seen.alone then seen.alone = true speak(2, "L6aa") return end
        if clock < 0.6 then return end
        if not seen.back then seen.back = true walk(3, 5) end
        if clock < 1 then return end
        if not seen.both then seen.both = true speak(2, "L6bb") return end
        if clock < 1.2 then return end
        T("L6 another mod's list is kept and adds to this one's", to("L6aa") == "5" and to("L6bb") == "3,5", "[" .. to("L6aa") .. "] [" .. to("L6bb") .. "]")
        seen.before_gone = #(list(2) or {})
        commands:entity(player[3]):despawn()
        step("gone")

    elseif phase == "gone" then
        if clock < 0.5 then return end
        T("L7 a player gone is off the list", seen.before_gone == 1 and #(list(2) or { 1 }) == 0, "before=" .. seen.before_gone .. " after=" .. #(list(2) or { 1 }))
        walk(4, 6)
        seen.reloads = reload.seen
        reload.original = read_file_bytes(reload.file)
        write_file_bytes(reload.file, reload.original .. "\n-- zz reload\n")
        step("reloading")

    elseif phase == "reloading" then
        if reload.seen == seen.reloads and clock < 5 then return end
        write_file_bytes(reload.file, reload.original)
        step("putting_back")

    elseif phase == "putting_back" then
        if reload.seen < seen.reloads + 2 and clock < 5 then return end
        step("reloaded")

    elseif phase == "reloaded" then
        if clock < 0.5 then return end
        if not seen.reload_sent then seen.reload_sent = true speak(2, "L8aa") speak(5, "L8bb") return end
        if clock < 0.7 then return end
        T("L8 reloaded: the same lists", reload.seen >= seen.reloads + 2 and to("L8aa") == "4,5" and to("L8bb") == "",
            "reloads=" .. (reload.seen - seen.reloads) .. " [" .. to("L8aa") .. "] [" .. to("L8bb") .. "]")
        commands:entity(carrier):remove("voice")
        step("off")

    elseif phase == "off" then
        if clock < 0.4 then return end
        if not seen.off_sent then seen.off_sent = true speak(2, "L9aa") speak(5, "L9bb") return end
        if clock < 0.6 then return end
        T("L9 voice gone: its entries go, the other mod's stays", list(2) == nil and list(5) == nil and #(list(2, "zz/friends") or {}) == 1
            and get(carrier, "voice/looked") == nil, "2=" .. tostring(list(2)) .. " 5=" .. tostring(list(5)))
        T("L9 and everyone is sent a voice with no list", to("L9aa") == "5" and to("L9bb") == "2,4", "[" .. to("L9aa") .. "] [" .. to("L9bb") .. "]")
        phase = "done"
        suite.finish("VoiceSuite")
    end
end)
