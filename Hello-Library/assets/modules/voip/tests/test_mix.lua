-- test_mix.lua: voip's arithmetic (`client/mix.lua`): the volume in each ear from a participant's
-- entries, and the samples of one 20 ms block of the mix. A speaker says how many samples were
-- written, never what they are, so half volume and full, left and right, are told apart here.
--
-- M1  no entries are 1 in both ears; two multiply; a number multiplies both ears of a pair
-- M2  an entry past 0 or 1 is held there
-- M3  a string, NaN, infinity, a pair with an ear missing and a boolean count as 1, and are named
-- M4  a block at volume 1 comes out unchanged, in both ears
-- M5  at 1 on the left and 0 on the right, the right is silent
-- M6  from 0.8 to 0.7 the volume goes in a straight line and ends on 0.7; to 0, it ends on 0
-- M7  two sources on opposite sides stay on their sides, and add up where they share one
-- M8  a sum past 16 bits is clamped, at both ends
-- M9  for a speaker of one channel, the average of the two ears, 960 samples
-- M10 at 44,100 Hz, 882 samples an ear, in step with the block, each ear its own
require("modules/core/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Mix = require("modules/voip/client/mix.lua")

local suite = helpers.create_suite("VoipMixSuite")
local T = suite.assert_test

local function near(a, b) return type(a) == "number" and math.abs(a - b) < 1e-9 end

-- A block of 960 samples, each `sample(i)`.
local function block(sample)
    local out = {}
    for i = 1, 960 do out[i] = sample(i) end
    return string.pack("<" .. string.rep("i2", 960), table.unpack(out))
end

local function steady(pcm, left, right)
    return { pcm = pcm, from = { left, right }, to = { left, right } }
end

-- The samples of a mix, split by ear: left, right, and how many there are of each.
local function ears(pcm)
    local n = #pcm // 4
    local all = { string.unpack("<" .. string.rep("i2", 2 * n), pcm) }
    local left, right = {}, {}
    for i = 1, n do left[i], right[i] = all[2 * i - 1], all[2 * i] end
    return left, right, n
end

-- The first sample more than `by` away from `wanted(i)`, said; nil when there is none.
local function off(samples, n, wanted, by)
    for i = 1, n do
        if math.abs(samples[i] - wanted(i)) > by then
            return string.format("sample %d is %s, not %s", i, tostring(samples[i]), tostring(wanted(i)))
        end
    end
    return nil
end

app:add_systems(Startup, {}, function()
    local l0, r0, bad0 = Mix.volume({})
    local l2, r2 = Mix.volume({ a = 0.5, b = 0.4 })
    local lp, rp, badp = Mix.volume({ fade = 0.5, side = { left = 0.4, right = 1 } })
    T("M1_no_entries_are_1_and_entries_multiply_in_each_ear",
        l0 == 1 and r0 == 1 and #bad0 == 0 and near(l2, 0.2) and near(r2, 0.2) and near(lp, 0.2) and near(rp, 0.5)
            and #badp == 0,
        string.format("none=%s/%s two=%s/%s with a pair=%s/%s", l0, r0, l2, r2, lp, rp))

    local lo, ro, bado = Mix.volume({ a = 3, b = { left = -2, right = 0.5 } })
    local ln, rn = Mix.volume({ a = -1 })
    T("M2_an_entry_past_0_or_1_is_held_there",
        lo == 0 and near(ro, 0.5) and ln == 0 and rn == 0 and #bado == 0,
        string.format("3 with {-2, 0.5}=%s/%s, -1=%s/%s", lo, ro, ln, rn))

    local ls, rs, bads = Mix.volume({
        good = 0.5,
        text = "0.1",
        nan = 0 / 0,
        infinite = math.huge,
        half = { left = 0.1 },
        nan_ear = { left = 0.1, right = 0 / 0 },
        flag = false,
    })
    T("M3_an_entry_that_is_no_volume_counts_as_1_and_is_named",
        near(ls, 0.5) and near(rs, 0.5) and table.concat(bads, ",") == "flag,half,infinite,nan,nan_ear,text",
        string.format("volume=%s/%s bad=[%s]", tostring(ls), tostring(rs), table.concat(bads, ",")))

    local function wave(i) return (i * 7919) % 65536 - 32768 end
    local left, right, n = ears(Mix.block({ steady(block(wave), 1, 1) }, 2, 48000))
    local wrong = off(left, n, wave, 0) or off(right, n, wave, 0)
    T("M4_at_volume_1_a_block_is_unchanged_in_both_ears", n == 960 and wrong == nil,
        n .. " pairs; " .. tostring(wrong))

    left, right, n = ears(Mix.block({ steady(block(wave), 1, 0) }, 2, 48000))
    wrong = off(left, n, wave, 0) or off(right, n, function() return 0 end, 0)
    T("M5_left_only_leaves_the_right_silent", n == 960 and wrong == nil, n .. " pairs; " .. tostring(wrong))

    local flat = block(function() return 10000 end)
    left, right, n = ears(Mix.block({ { pcm = flat, from = { 0.8, 0.5 }, to = { 0.7, 0 } } }, 2, 48000))
    wrong = off(left, n, function(i) return 8000 - 1000 * i / 960 end, 1)
        or off(right, n, function(i) return 5000 - 5000 * i / 960 end, 1)
    T("M6_a_change_is_a_straight_line_that_ends_on_the_new_volume",
        wrong == nil and left[960] == 7000 and right[960] == 0,
        string.format("%s; first %d/%d last %d/%d", tostring(wrong), left[1], right[1], left[960], right[960]))

    local low = block(function() return 1000 end)
    left, right, n = ears(Mix.block({ steady(flat, 1, 0), steady(low, 0, 1) }, 2, 48000))
    local apart = off(left, n, function() return 10000 end, 0) or off(right, n, function() return 1000 end, 0)
    left, right, n = ears(Mix.block({ steady(flat, 1, 0.5), steady(low, 0.5, 1) }, 2, 48000))
    local shared = off(left, n, function() return 10500 end, 0) or off(right, n, function() return 6000 end, 0)
    T("M7_two_sources_keep_their_sides_and_add_up", apart == nil and shared == nil,
        string.format("apart: %s; shared: %s", tostring(apart), tostring(shared)))

    local loud = block(function(i) return i <= 480 and 30000 or -30000 end)
    left, right, n = ears(Mix.block({ steady(loud, 1, 1), steady(loud, 1, 0) }, 2, 48000))
    wrong = off(left, n, function(i) return i <= 480 and 32767 or -32768 end, 0)
        or off(right, n, function(i) return i <= 480 and 30000 or -30000 end, 0)
    T("M8_a_sum_past_16_bits_is_clamped", wrong == nil, tostring(wrong))

    local mono = Mix.block({ { pcm = flat, from = { 0.5, 1 }, to = { 0.5, 1 } } }, 1, 48000)
    local samples = { string.unpack("<" .. string.rep("i2", #mono // 2), mono) }
    wrong = off(samples, #mono // 2, function() return 7500 end, 0)
    local plain = Mix.block({ steady(block(wave), 1, 1) }, 1, 48000)
    T("M9_one_channel_gets_the_average_of_the_ears", #mono == 1920 and wrong == nil and plain == block(wave),
        string.format("%d samples; %s; unchanged at 1=%s", #mono // 2, tostring(wrong), tostring(plain == block(wave))))

    local function rise(i) return 10 * i end
    left, right, n = ears(Mix.block({ steady(block(rise), 1, 0.5) }, 2, 44100))
    local function at(i) return 10 * ((i - 1) * 48000 / 44100 + 1) end
    wrong = off(left, n, at, 1) or off(right, n, function(i) return at(i) / 2 end, 1)
    local slow = Mix.block({ steady(block(rise), 1, 1) }, 1, 44100)
    local resampled = { string.unpack("<" .. string.rep("i2", #slow // 2), slow) }
    T("M10_at_44100_hz_each_ear_is_resampled", n == 882 and wrong == nil and #slow == 882 * 2
            and off(resampled, 882, at, 1) == nil,
        string.format("%d pairs, %d samples for one channel; %s; %s", n, #slow // 2, tostring(wrong),
            tostring(off(resampled, math.min(882, #slow // 2), at, 1))))

    suite.finish("VOIP_MIX")
end)
