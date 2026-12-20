-- test_voip_relay.lua: the server half of voip relays voice frames on the world net's `voip/frame`
-- channel. This VM is the server: a real world net, and one real client in an isolated VM that
-- declares the channel on its side, as the client half does, and sends frames through core. The
-- suite stands in for the other clients: their `core/net/connection` under the world net, their
-- players owned by them, and the `core/net/received` core writes for each message they send. What
-- the relay forwards is read from the `core/net/send_to_client` it writes.
--
-- R0  the channel is declared on the world net's Unreliable lane, beside core's own
-- R1  a real client's frame arrives through core and goes to every other participant who is not an
--     observer, with `from` the sender's client id as core stamped it, not the one it wrote
-- R2  a frame from a connection with no participant here goes nowhere
-- R3  an observer's frame goes nowhere
-- R4  a silenced participant's frame goes nowhere
-- R5  a malformed frame goes nowhere: no data, data not text, data not base64, no codec, another
--     message type
-- R6  2,048 bytes go, 2,049 do not
-- R7  a sender's 6 frames in one run: 4 go
-- R8  a frame on another net's name or another channel goes nowhere
-- R9  an observer is sent nothing, whoever speaks
--
-- `voip/listeners`, on the speaker's player:
-- R10 one of three listed: only that one is sent the voice
-- R11 two writers' lists add up, and a player on both is sent each frame once
-- R12 an empty list: nobody is sent it, and the speaker is still shown speaking
-- R13 no entries, then no component: everyone
-- R14 an entry that is no list of players (true, client ids, a map) adds nobody and is named in the
--     log; another writer's list still counts
-- R15 an observer on a list is sent nothing
-- R16 a silenced speaker with a list: nobody
-- R17 a listed player who is no participant any more is skipped, and their own `voip/listeners` goes
-- R18 a hot reload of the server half keeps the lists
require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local bevy = require("bevy::prelude")
local helpers = require("modules/core/test_helpers.lua")

local suite = helpers.create_suite("VoipRelaySuite")
local T = suite.assert_test

local PORT = 15863
local FORGED = 777777
local REAL = "UjFyZWFsZnJhbWU="

local SERVER_HALF = "assets/modules/voip/server/init.lua"

local DEFAULTS = { go = false, stop = false, sent = 0 }
local ts = helpers.shared_state("VoipRelayState", DEFAULTS)

-- What the mod logs, which the suite reads: the mod runs in this VM.
local logged = {}
local real_print = print
print = function(...)
    logged[#logged + 1] = tostring((...))
    real_print(...)
end

local reloads = 0
app:add_systems(Update, { bevy.MessageReader["core/hot_reload/file_changed"] }, function(changed)
    for _, event in ipairs(changed:read()) do
        if tostring(event.path):find("voip/server/init.lua", 1, true) then reloads = reloads + 1 end
    end
end):in_set("zz/voip_relay_reloads")

-- The real client: an isolated VM joining this VM's world net.
helpers.make_fixture("modules/test_fixtures/gen_voip_relay_client.lua", [=[
require("modules/core/net/client/init.lua")
local bevy = require("bevy::prelude")
local Time = require("bevy::time::Time")
local boot = require("modules/core/instances.lua").boot_data()
local ts = require("modules/core/test_helpers.lua").shared_state("VoipRelayState", boot.DEFAULTS)

app:add_systems(Startup, { Commands }, function(commands)
    commands:spawn({
        ["core/world/net"] = { mode = "client", name = "zzvr_c", ip = "127.0.0.1", port = boot.PORT },
        ["core/net"] = { mode = "client", name = "zzvr_c", ip = "127.0.0.1", port = boot.PORT },
        ["core/net/channels"] = { Unreliable = { ["voip/frame"] = {} } },
        ["core/net/sync"] = false,
    })
end)

local since = 0
app:add_systems(Update, {
    Res[Time],
    Query[{ with = { "core/net/connected" } }],
    bevy.MessageWriter["core/net/send"],
}, function(time, connected, send)
    since = since + time:delta_secs()
    if ts.go and not ts.stop and not connected:is_empty() and since > 0.25 then
        since = 0
        send:write({ msg_type = "voip/frame", channel = "voip/frame", codec = 2, data = boot.REAL, from = boot.FORGED })
        ts.sent = ts.sent + 1
    end
end)
]=])
helpers.spawn_vm("modules/test_fixtures/gen_voip_relay_client.lua",
    { DEFAULTS = DEFAULTS, PORT = PORT, REAL = REAL, FORGED = FORGED }, { headless = true })

local net
local c, player = {}, {}

app:add_systems(Startup, { Commands }, function(commands)
    net = commands:spawn({
        ["core/world/net"] = { mode = "server", name = "zzvr", port = PORT },
        ["core/net/sync"] = false,
    }):id()
    -- 2 and 6 listen; 3 only watches; 4 is silenced; 5 has no player here.
    for id = 2, 6 do
        c[id] = commands:spawn({
            ["core/net/connection"] = { client_id = id, observer = id == 3 },
            ["core/net/sync"] = false,
            ChildOf = net,
        }):id()
        if id ~= 5 then
            player[id] = commands:spawn({
                player = { client_id = id }, ["core/net/owner"] = c[id], ["core/net/sync"] = false,
            }):id()
        end
    end
    commands:entity(c[4]):insert({ ["voip/silenced"] = {} })
    commands:spawn({ voip = {}, ["core/net/sync"] = false })
end)

-- What the other clients send, as core writes it on arrival: the message, its channel, the net's
-- name and the sender's client id.
local outbox = {}
app:add_systems(First, { bevy.MessageWriter["core/net/received"] }, function(received)
    for _, m in ipairs(outbox) do
        received:write(m)
    end
    outbox = {}
end):in_set("zz/voip_relay_senders")

local function frame(client_id, data, fields)
    local m = { msg_type = "voip/frame", channel = "voip/frame", net = "zzvr", client_id = client_id, codec = 2, data = data }
    for k, v in pairs(fields or {}) do m[k] = v end
    outbox[#outbox + 1] = m
end

-- data -> the forwards it got: { client_id, from }
local sent = {}
local observer_got = 0
app:add_systems(Last, { bevy.MessageReader["core/net/send_to_client"] }, function(sends)
    for _, s in ipairs(sends:read()) do
        local msg = s.msg or {}
        if msg.msg_type == "voip/frame" then
            local key = tostring(msg.data)
            sent[key] = sent[key] or {}
            sent[key][#sent[key] + 1] = { client_id = s.client_id, from = msg.from, net = s.net, channel = msg.channel }
            if s.client_id == 3 then observer_got = observer_got + 1 end
        end
    end
end):in_set("zz/voip_relay_forwards")

local function to(data)
    local out = {}
    for _, f in ipairs(sent[data] or {}) do out[#out + 1] = tostring(f.client_id) end
    table.sort(out)
    return table.concat(out, ",")
end

local function real_connection(world)
    for _, e in ipairs(world:query({ with = { "core/net/connection", "ChildOf" } })) do
        local id = e:get("core/net/connection").client_id
        if e:get("ChildOf") == net and (id < 2 or id > 6) then return e end
    end
    return nil
end

local phase, clock = "start", 0
local seen = {}

app:add_systems(Update, { World, Commands }, function(world, commands)
    if phase == "done" then return end
    clock = clock + (world:delta_time() or 0)
    local function step(next_phase) phase, clock = next_phase, 0 end
    local function finish()
        ts.stop = true
        phase = "done"
        suite.finish("VOIP_RELAY")
    end

    local function listen(id, lists)
        commands:entity(player[id]):insert({ ["voip/listeners"] = lists })
    end
    -- A frame of `id`'s, and one of 6's in the same run of the relay: 6 has no list, so its frame
    -- forwarded says this one was handled, whoever it went to.
    local function send(id, data)
        frame(id, data)
        frame(6, data .. "after")
    end
    local function handled(data) return to(data .. "after") ~= "" end
    local function everyone()
        local ids = { tostring(seen.real), "4", "6" }
        table.sort(ids)
        return table.concat(ids, ",")
    end

    if phase == "start" then
        local conn = real_connection(world)
        if conn == nil and clock < 15 then return end
        local channels = (world:get_entity(net):get("core/net/channels") or {}).Unreliable or {}
        T("R0_the_channel_is_declared_on_the_world_nets_unreliable_lane",
            channels["voip/frame"] ~= nil and channels.sync_unreliable ~= nil,
            string.format("voip/frame=%s sync_unreliable=%s", tostring(channels["voip/frame"] ~= nil),
                tostring(channels.sync_unreliable ~= nil)))
        if conn == nil then
            T("R1_a_real_clients_frame_is_forwarded_with_core_stamped_from", false, "the client never connected")
            finish()
            return
        end
        seen.real = conn:get("core/net/connection").client_id
        player.real = commands:spawn({
            player = { client_id = seen.real }, ["core/net/owner"] = conn:id(), ["core/net/sync"] = false,
        }):id()
        step("real")

    elseif phase == "real" then
        if clock > 0.5 then ts.go = true end
        if #(sent[REAL] or {}) < 3 and clock < 10 then return end
        ts.stop = true
        local from_ok, net_ok = #(sent[REAL] or {}) > 0, true
        for _, f in ipairs(sent[REAL] or {}) do
            if f.from ~= seen.real then from_ok = false end
            if f.net ~= "zzvr" or f.channel ~= "voip/frame" then net_ok = false end
        end
        local first = {}
        for i = 1, 3 do first[i] = (sent[REAL] or {})[i] end
        local who = {}
        for _, f in ipairs(first) do who[#who + 1] = tostring(f.client_id) end
        table.sort(who)
        T("R1_a_real_clients_frame_is_forwarded_with_core_stamped_from",
            from_ok and net_ok and table.concat(who, ",") == "2,4,6",
            string.format("sent=%d forwards=%d first to=[%s] from=%s real=%s forged=%d net/channel ok=%s",
                ts.sent, #(sent[REAL] or {}), table.concat(who, ","), tostring(((sent[REAL] or {})[1] or {}).from),
                tostring(seen.real), FORGED, tostring(net_ok)))
        frame(5, "UjJub3BhcnQ=")
        frame(3, "UjNvYnNlcnZlcg==")
        frame(4, "UjRzaWxlbmNlZA==")
        frame(2, nil)
        frame(2, 42)
        frame(2, "UjVub3Q$YmFzZTY0")
        frame(2, "UjVub2NvZGVj", { codec = false })
        frame(2, "UjV0eXBl", { msg_type = "zz/other" })
        frame(2, string.rep("A", 2048))
        frame(2, string.rep("B", 2049))
        for i = 1, 6 do frame(6, "UjdjYXA=") end
        frame(2, "UjhuZXQ=", { net = "zzother" })
        frame(2, "UjhjaGFubmVs", { channel = "zz_chat" })
        step("forged")

    elseif phase == "forged" then
        if clock < 0.5 then return end
        T("R2_a_frame_from_no_participant_goes_nowhere", to("UjJub3BhcnQ=") == "", to("UjJub3BhcnQ="))
        T("R3_an_observers_frame_goes_nowhere", to("UjNvYnNlcnZlcg==") == "", to("UjNvYnNlcnZlcg=="))
        T("R4_a_silenced_participants_frame_goes_nowhere", to("UjRzaWxlbmNlZA==") == "", to("UjRzaWxlbmNlZA=="))
        T("R5_a_malformed_frame_goes_nowhere",
            to("nil") == "" and to("42") == "" and to("UjVub3Q$YmFzZTY0") == "" and to("UjVub2NvZGVj") == ""
                and to("UjV0eXBl") == "",
            string.format("no data=[%s] number=[%s] not base64=[%s] no codec=[%s] other type=[%s]", to("nil"), to("42"),
                to("UjVub3Q$YmFzZTY0"), to("UjVub2NvZGVj"), to("UjV0eXBl")))
        local at_limit, over = to(string.rep("A", 2048)), to(string.rep("B", 2049))
        local others = { tostring(seen.real), "4", "6" }
        table.sort(others)
        T("R6_2048_bytes_go_and_2049_do_not", at_limit == table.concat(others, ",") and over == "",
            string.format("2048 to=[%s] 2049 to=[%s]", at_limit, over))
        local capped = sent["UjdjYXA="] or {}
        local per = {}
        for _, f in ipairs(capped) do per[f.client_id] = (per[f.client_id] or 0) + 1 end
        T("R7_six_frames_in_a_run_four_go", per[2] == 4 and per[4] == 4 and per[seen.real] == 4 and per[6] == nil,
            string.format("to 2=%s to 4=%s to real=%s to the sender=%s", tostring(per[2]), tostring(per[4]),
                tostring(per[seen.real]), tostring(per[6])))
        T("R8_another_nets_name_or_another_channel_goes_nowhere", to("UjhuZXQ=") == "" and to("UjhjaGFubmVs") == "",
            string.format("other net=[%s] other channel=[%s]", to("UjhuZXQ="), to("UjhjaGFubmVs")))
        T("R9_an_observer_is_sent_nothing", observer_got == 0, "observer was sent " .. observer_got)
        step("quiet")

    elseif phase == "quiet" then
        -- Nobody is speaking any more, so R12 sees a new stamp.
        if world:get_entity(player[2]):get("voip/participant").speaking and clock < 3 then return end
        listen(2, { a = {} })
        send(2, "R12")
        step("nobody")

    elseif phase == "nobody" then
        if not handled("R12") and clock < 5 then return end
        local speaking = world:get_entity(player[2]):get("voip/participant").speaking
        if not speaking and clock < 2 then return end
        T("R12_an_empty_list_is_nobody_and_the_speaker_is_still_shown", handled("R12") and to("R12") == "" and speaking,
            string.format("to=[%s] speaking=%s", to("R12"), tostring(speaking)))
        listen(2, { a = { player[6] } })
        send(2, "R10")
        step("one")

    elseif phase == "one" then
        if not handled("R10") and clock < 5 then return end
        T("R10_only_the_listed_one_is_sent_it", handled("R10") and to("R10") == "6", to("R10"))
        listen(2, { a = { player[6], player[4] }, b = { player.real, player[6] } })
        send(2, "R11")
        step("two writers")

    elseif phase == "two writers" then
        if not handled("R11") and clock < 5 then return end
        T("R11_two_lists_add_up_once_each", handled("R11") and to("R11") == everyone(), to("R11"))
        listen(2, {})
        send(2, "R13none")
        step("no entries")

    elseif phase == "no entries" then
        if not handled("R13none") and clock < 5 then return end
        commands:entity(player[2]):remove("voip/listeners")
        send(2, "R13gone")
        step("no component")

    elseif phase == "no component" then
        if not handled("R13gone") and clock < 5 then return end
        T("R13_no_entries_or_no_component_is_everyone", to("R13none") == everyone() and to("R13gone") == everyone(),
            string.format("no entries=[%s] no component=[%s]", to("R13none"), to("R13gone")))
        logged = {}
        listen(2, { zz_flag = true, zz_ids = { 6 }, zz_map = { friend = player[6] } })
        send(2, "R14bad")
        step("bad entries")

    elseif phase == "bad entries" then
        if not handled("R14bad") and clock < 5 then return end
        if clock < 0.2 then return end
        local text = table.concat(logged, "\n")
        seen.named = text:find("zz_flag", 1, true) and text:find("zz_ids", 1, true) and text:find("zz_map", 1, true)
        listen(2, { zz_flag = true, good = { player[4] } })
        send(2, "R14good")
        step("bad and good")

    elseif phase == "bad and good" then
        if not handled("R14good") and clock < 5 then return end
        T("R14_an_entry_that_is_no_list_of_players_adds_nobody_and_is_logged",
            handled("R14bad") and to("R14bad") == "" and to("R14good") == "4" and seen.named ~= nil,
            string.format("to=[%s] beside a good list=[%s] all named=%s", to("R14bad"), to("R14good"),
                tostring(seen.named ~= nil)))
        listen(2, { a = { player[3], player[6] } })
        listen(4, { a = { player[6] } })
        send(2, "R15")
        send(4, "R16")
        step("observer and silenced")

    elseif phase == "observer and silenced" then
        if not (handled("R15") and handled("R16")) and clock < 5 then return end
        T("R15_an_observer_on_a_list_is_sent_nothing", handled("R15") and to("R15") == "6", to("R15"))
        T("R16_a_silenced_speaker_with_a_list_is_sent_to_nobody", handled("R16") and to("R16") == "", to("R16"))
        c[7] = commands:spawn({
            ["core/net/connection"] = { client_id = 7, observer = false }, ["core/net/sync"] = false, ChildOf = net,
        }):id()
        player[7] = commands:spawn({
            player = { client_id = 7 }, ["core/net/owner"] = c[7], ["core/net/sync"] = false,
        }):id()
        step("seven comes")

    elseif phase == "seven comes" then
        if not world:get_entity(player[7]):has("voip/participant") and clock < 5 then return end
        if not seen.seven then
            seen.seven = true
            listen(7, { a = { player[2] } })
            listen(2, { a = { player[7], player[6] } })
            send(2, "R17here")
            return
        end
        if not handled("R17here") and clock < 5 then return end
        commands:entity(player[7]):remove("core/net/owner")
        step("seven leaves")

    elseif phase == "seven leaves" then
        local e = world:get_entity(player[7])
        if (e:has("voip/participant") or e:has("voip/listeners")) and clock < 3 then return end
        if not seen.left then
            seen.left = true
            send(2, "R17left")
            return
        end
        if not handled("R17left") and clock < 5 then return end
        T("R17_a_listed_player_who_left_is_skipped_and_their_own_lists_go",
            to("R17here") == "6,7" and to("R17left") == "6" and not e:has("voip/participant")
                and not e:has("voip/listeners"),
            string.format("here=[%s] left=[%s] participant=%s lists=%s", to("R17here"), to("R17left"),
                tostring(e:has("voip/participant")), tostring(e:has("voip/listeners"))))
        seen.reloads = reloads
        write_file_bytes(SERVER_HALF, read_file_bytes(SERVER_HALF))
        step("reloading")

    elseif phase == "reloading" then
        if (reloads == seen.reloads or clock < 1) and clock < 10 then return end
        send(2, "R18")
        step("reloaded")

    elseif phase == "reloaded" then
        if not handled("R18") and clock < 5 then return end
        T("R18_a_hot_reload_keeps_the_lists", reloads > seen.reloads and handled("R18") and to("R18") == "6",
            string.format("reloads=%d to=[%s]", reloads - seen.reloads, to("R18")))
        finish()
    end

    if phase ~= "done" and clock > 20 then
        T("R_reached_" .. phase, false, "stuck in phase '" .. phase .. "' for 20 s")
        finish()
    end
end):in_set("zz/voip_relay_suite")
