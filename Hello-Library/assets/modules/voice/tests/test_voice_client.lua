-- --host --headless
-- `voice` on a client, headless, over the library's real `voip` and first-person camera: how loud
-- each other player is in each ear (`voip/volume["voice"]`), and what reaches the speaker. The suite
-- stands in for the server: each player's synced `voip/participant` and place, and their channels.
--
-- The listener stands at 0, looking along -Z, so +X is to the right.
--
--   E1 ahead: full at 2 m, a quarter half way between `near` and `far` (11.5 m), silent at 20 m
--   E2 the side: to the right quieter in the left ear, to the left in the right; the same further off;
--      behind and above, none
--   E3 the listener turns a quarter left: who was to the right is behind, who was ahead is to the right
--   E4 what plays: a voice to the right reaches the speaker louder in the right ear, by as much
--   E5 both on one channel, 100 m off to one side: full in both ears; on different channels: silent;
--      a second writer puts the listener on the other's channel too: full; neither on any: silent
--   E6 nobody moving: nothing written; a newcomer never without an entry; none on the listener
--   E7 another mod's entry: kept
--   E8 the client half reloaded (edited, then put back): the same volumes
--   E9 the listener has no camera: no side
--   E10 `voice` gone: its entries go, the other mod's stays

require("modules/core/init.lua")
require("modules/core/mod_registry/init.lua")
local bevy = require("bevy::prelude")
local Time = require("bevy::time::Time")
local Speakers = require("hello::audio::Speakers")
local OpusEncoders = require("hello::audio::OpusEncoders")
local helpers = require("modules/core/test_helpers.lua")
local Net = require("modules/core/net/shared/net.lua")

local suite = helpers.create_suite("VoiceClientSuite")
local T = suite.assert_test

-- The loudest sample in each ear of the last stereo block `voip` packed for the speaker.
local played = { blocks = 0 }
local real_pack = string.pack
string.pack = function(format, ...)
    if select("#", ...) == 1920 then
        local samples, left, right = { ... }, 0, 0
        for i = 1, 1920, 2 do
            left, right = math.max(left, math.abs(samples[i])), math.max(right, math.abs(samples[i + 1]))
        end
        played = { blocks = played.blocks + 1, left = left, right = right }
    end
    return real_pack(format, ...)
end

local function base64(bytes)
    local digits = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    local out = {}
    for i = 1, #bytes, 3 do
        local a, b, c = bytes:byte(i, i + 2)
        local v = (a << 16) | ((b or 0) << 8) | (c or 0)
        for k, shift in ipairs({ 18, 12, 6, 0 }) do
            local there = k < 3 or (k == 3 and b ~= nil) or (k == 4 and c ~= nil)
            local at = ((v >> shift) & 63) + 1
            out[#out + 1] = there and digits:sub(at, at) or "="
        end
    end
    return table.concat(out)
end

local net, carrier, tone

app:add_systems(Startup, { World, ResMut[OpusEncoders], ResMut[Speakers], Commands }, function(world, encoders, speakers, commands)
    commands:insert_resource("core/hot_reload/settings", { poll_interval = 0, debounce = 0 })
    Net.declare_ownership(world, commands)
    net = commands:spawn({
        ["core/world/net"] = { mode = "client" }, ["core/net"] = { mode = "client", name = "zzears" }, ["core/net/sync"] = false,
    }):id()
    carrier = commands:spawn({ voip = {}, voice = {}, ["core/net/sync"] = false }):id()
    -- On a device that does not exist, so nothing is heard and no output device is needed.
    speakers:open("voip/speaker", { device = "zz no device by this name", rate = 48000, channels = 2 })
    encoders:open("zz/voice", 48000, "Mono", "Voip")
    local wave = {}
    for i = 0, 959 do wave[i + 1] = math.floor(12000 * math.sin(i * 2 * math.pi * 400 / 48000)) end
    local pcm = real_pack("<" .. string.rep("i2", 960), table.unpack(wave))
    local encoder = encoders:get_mut("zz/voice")
    encoder:encode(pcm, 4000)
    tone = base64(encoder:encode(pcm, 4000))
    encoders:remove("zz/voice")
end)

-- A frame arriving, as core writes it, each frame while `talking` names who speaks.
local talking = nil
app:add_systems(First, { bevy.MessageWriter["core/net/received"] }, function(received)
    if talking then
        received:write({ msg_type = "voip/frame", channel = "voip/frame", net = "zzears", codec = 2, data = tone, from = talking })
    end
end):in_set("zz/voice_arrivals")

-- The suite as the device: it empties the speaker's queue, so the mixer keeps writing. And it
-- counts the volumes written, and the frames on which a participant's volume had no entry yet.
local writes, bare = 0, 0
app:add_systems(Last, {
    ResMut[Speakers],
    Query[{ changed = { "voip/volume" } }],
    Query[{ with = { "voip/volume", "voip/participant" } }],
}, function(speakers, changed, others)
    local speaker = speakers:get_mut("voip/speaker")
    if speaker then speaker:clear() end
    writes = writes + #changed:iter()
    for _, p in ipairs(others:iter()) do
        if p:get("voip/volume").voice == nil then bare = bare + 1 end
    end
end):in_set("zz/voice_probe")

local reload = { file = "assets/modules/voice/client/init.lua", key = "voice/client/init.lua", seen = 0 }
app:add_systems(Update, { bevy.MessageReader["core/hot_reload/file_changed"] }, function(changed)
    for _, event in ipairs(changed:read()) do
        if tostring(event.path):gsub("\\", "/"):find(reload.key, 1, true) then reload.seen = reload.seen + 1 end
    end
end)

local phase, clock = "spawn", 0
local me
local other, seen = {}, {}

app:add_systems(Update, { World, Commands, Res[Time] }, function(world, commands, time)
    if phase == "done" then return end
    clock = clock + time:delta_secs()
    local function step(next_phase) phase, clock = next_phase, 0 end
    local function get(id, name) local e = world:get_entity(id) return e and e:has(name) and e:get(name) or nil end
    local function participant(id) return { client_id = id, login = "u" .. id, speaking = false, silenced = false } end
    local function arrive(id, x, y, z)
        other[id] = commands:spawn({
            ["voip/participant"] = participant(id),
            ["core/net/owner"] = commands:spawn({ ["zz/connection"] = {}, ["core/net/sync"] = false }):id(),
            ["core/net/sync"] = false, Transform = { translation = { x = x, y = y, z = z } },
        }):id()
    end
    local function stand(id, x, y, z) commands:entity(other[id]):insert({ Transform = { translation = { x = x, y = y, z = z } } }) end
    --- The volume of `id` as "<left>/<right>".
    local function ears(id)
        local v = (get(other[id], "voip/volume") or {}).voice
        return v and string.format("%g/%g", v.left, v.right) or "none"
    end
    local function turn(yaw) commands:entity(me):entry("camera"):and_modify(function(cam) cam.yaw, cam.pitch = yaw, 0 end) end
    local function tune(id, writer, channel)
        commands:entity(id):entry("voice/channels"):or_default():and_modify(function(ch) ch[writer] = channel end)
    end

    if phase == "spawn" then
        if clock < 0.2 then return end
        me = commands:spawn({
            ["voip/participant"] = participant(1), ["core/net/owner"] = net, ["core/net/sync"] = false,
            Transform = { translation = { x = 0, y = 0, z = 0 } },
            input = {}, ["input/mode"] = { mode = "input/game" }, ["camera/first_person"] = {},
        }):id()
        arrive(7, 0, 0, -2)
        arrive(8, 0, 0, -11.5)
        arrive(9, 0, 0, -20)
        step("ready")

    elseif phase == "ready" then
        local eyes = get(me, "camera/lenses") or {}
        if (#eyes == 0 or ears(7) == "none" or (get(me, "camera") or {}).yaw == nil) and clock < 10 then return end
        if not seen.eye then
            seen.eye = #eyes
            turn(0)
            step("ready")
            return
        end
        if clock < 0.3 then return end
        T("E1 ahead: full at 2 m, a quarter at 11.5 m, silent at 20 m",
            seen.eye == 1 and ears(7) == "1/1" and ears(8) == "0.25/0.25" and ears(9) == "0/0",
            "eyes=" .. seen.eye .. " " .. ears(7) .. " " .. ears(8) .. " " .. ears(9))
        T("E6 none on the listener's own player", get(me, "voip/volume") == nil, "")
        stand(7, 2, 0, 0)
        stand(8, -2, 0, 0)
        stand(9, 11.5, 0, 0)
        step("sides")

    elseif phase == "sides" then
        if clock < 0.2 then return end
        seen.sides = ears(7) .. " " .. ears(8) .. " " .. ears(9)
        stand(8, 0, 0, 2)
        stand(9, 0, 2, 0)
        step("behind")

    elseif phase == "behind" then
        if clock < 0.2 then return end
        T("E2 right, left, and right further off", seen.sides == "0.4/1 1/0.4 0.1/0.25", seen.sides)
        T("E2 behind and above: no side", ears(8) == "1/1" and ears(9) == "1/1", ears(8) .. " " .. ears(9))
        stand(8, 0, 0, -2)
        turn(math.pi / 2)
        step("turned")

    elseif phase == "turned" then
        if clock < 0.3 then return end
        T("E3 a quarter turn left: the one on the right is behind, the one ahead on the right",
            ears(7) == "1/1" and ears(8) == "0.4/1", ears(7) .. " " .. ears(8))
        turn(0)
        stand(8, 0, 0, -2)
        step("still")

    elseif phase == "still" then
        if clock < 0.3 then return end
        if seen.writes == nil then seen.writes = writes end
        if clock < 1 then return end
        T("E6 nobody moving: nothing written", writes == seen.writes, tostring(writes - seen.writes))
        talking = 7
        step("plays")

    elseif phase == "plays" then
        if played.blocks < 10 and clock < 5 then return end
        talking = nil
        local ratio = played.right and played.right > 0 and played.left / played.right or -1
        T("E4 what plays is louder in the right ear, by as much", played.blocks >= 10 and played.right > 1000 and math.abs(ratio - 0.4) < 0.01,
            string.format("blocks=%d left=%s right=%s", played.blocks, tostring(played.left), tostring(played.right)))
        stand(9, 100, 0, 0)
        tune(me, "zz/radio", "radio")
        tune(other[9], "zz/radio", "radio")
        step("radio")

    elseif phase == "radio" then
        if clock < 0.2 then return end
        seen.both = ears(9)
        tune(other[9], "zz/radio", "party")
        step("theirs_off")

    elseif phase == "theirs_off" then
        if clock < 0.2 then return end
        seen.off = ears(9)
        tune(me, "zz/party", "party")
        step("two_writers")

    elseif phase == "two_writers" then
        if clock < 0.2 then return end
        seen.two = ears(9)
        commands:entity(me):remove("voice/channels")
        commands:entity(other[9]):remove("voice/channels")
        step("mine_off")

    elseif phase == "mine_off" then
        if clock < 0.2 then return end
        T("E5 one channel shared: full in both ears; different channels: silent; a second writer's shared: full; none: silent",
            seen.both == "1/1" and seen.off == "0/0" and seen.two == "1/1" and ears(9) == "0/0",
            seen.both .. " " .. seen.off .. " " .. seen.two .. " " .. ears(9))
        commands:entity(other[7]):entry("voip/volume"):and_modify(function(v) v["zz/slider"] = 0.5 end)
        stand(7, -2, 0, 0)
        arrive(10, 0, 0, -30)
        step("slider")

    elseif phase == "slider" then
        if clock < 0.3 then return end
        local v = get(other[7], "voip/volume") or {}
        T("E7 another mod's entry kept", v["zz/slider"] == 0.5 and ears(7) == "1/0.4", tostring(v["zz/slider"]) .. " " .. ears(7))
        T("E6 a newcomer far off is silent, and no participant was ever without an entry", ears(10) == "0/0" and bare == 0, ears(10) .. " bare=" .. bare)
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
        if clock < 0.3 then return end
        if not seen.moved then
            seen.moved = true
            seen.same = ears(7) .. " " .. ears(8)
            stand(8, 2, 0, 0)
            step("reloaded")
            return
        end
        T("E8 reloaded: the same volumes, and it follows on", reload.seen >= seen.reloads + 2 and seen.same == "1/0.4 1/1" and ears(8) == "0.4/1",
            "reloads=" .. (reload.seen - seen.reloads) .. " " .. seen.same .. " then " .. ears(8))
        commands:entity(me):remove("camera/first_person")
        commands:entity(me):remove("camera/3d")
        step("no_eye")

    elseif phase == "no_eye" then
        if clock < 0.5 then return end
        T("E9 no camera: no side", #(get(me, "camera/lenses") or {}) == 0 and ears(7) == "1/1" and ears(8) == "1/1", ears(7) .. " " .. ears(8))
        commands:entity(carrier):remove("voice")
        step("off")

    elseif phase == "off" then
        if clock < 0.4 then return end
        local v = get(other[7], "voip/volume") or {}
        T("E10 voice gone: its entries go, the other mod's stays", ears(7) == "none" and ears(10) == "none" and v["zz/slider"] == 0.5,
            ears(7) .. " " .. ears(10) .. " " .. tostring(v["zz/slider"]))
        phase = "done"
        suite.finish("VoiceClientSuite")
    end
end)
