-- --host
-- `texture/mipmaps`'s filter on images built here, headless: plain functions, no engine calls.
--
--   F1 a level count and byte length for every level: 64 by 64 is 7 levels, 1024 by 1024 is 11
--   F2 a black and white checkerboard of 8 pixel squares averages, from the level where a pixel
--      covers four squares, to sRGB 188 in colour (half the light) and to 128 as data
--   F3 an image of one pixel is its only level, unchanged
--   F4 an image that is not square: 64 by 16 halves to 32 by 8 and on to 1 by 1, each side never
--      under one pixel; a tall one, 2 by 8, averages each pixel of its one pixel wide levels with
--      itself across
--   F5 an odd size: 5 by 3 halves to 2 by 1, the last column and row left out of the average
--   F6 alpha is averaged as stored in a colour texture
-- Prints output pixels a millisecond, on a 1024 by 1024 image, in calls of 64 rows.
require("modules/core/init.lua")
local helpers = require("modules/core/test_helpers.lua")
local Filter = require("modules/texture/mipmaps/client/filter.lua")

local suite = helpers.create_suite("TextureFilterSuite")
local T = suite.assert_test

local function image(w, h, px)
    local rows = {}
    for y = 0, h - 1 do
        local row = {}
        for x = 0, w - 1 do
            local p = px(x, y)
            row[#row + 1] = string.char(p[1], p[2], p[3], p[4])
        end
        rows[#rows + 1] = table.concat(row)
    end
    return table.concat(rows)
end

local function run(data, w, h, srgb)
    local s = Filter.new(data, w, h, srgb)
    repeat until Filter.step(s, 1000)
    return s
end

-- The sizes of each level, and where each starts in the data (1-based).
local function layout(w, h)
    local out, at = {}, 1
    while true do
        out[#out + 1] = { w = w, h = h, at = at }
        at = at + w * h * 4
        if w == 1 and h == 1 then break end
        w, h = math.max(1, w // 2), math.max(1, h // 2)
    end
    return out, at - 1
end

local function checker(size)
    return function(x, y)
        local white = ((x // size) + (y // size)) % 2 == 1
        return white and { 255, 255, 255, 255 } or { 0, 0, 0, 255 }
    end
end

-- F1
do
    local s = run(image(64, 64, checker(8)), 64, 64, true)
    local _, bytes = layout(64, 64)
    T("F1_64_by_64_has_7_levels_and_their_bytes", s.levels == 7 and #s.data == bytes and Filter.count(64, 64) == 7,
        string.format("%d levels, %d bytes (want 7, %d)", s.levels, #s.data, bytes))
    T("F1_1024_by_1024_has_11_levels", Filter.count(1024, 1024) == 11, tostring(Filter.count(1024, 1024)))
end

-- F2: level 4 of 64 is 4 by 4, each pixel covering 16 by 16, four squares.
do
    local function greys(srgb, want)
        local s = run(image(64, 64, checker(8)), 64, 64, srgb)
        local levels = layout(64, 64)
        local wrong, seen = 0, {}
        for k = 5, #levels do
            local l = levels[k]
            for i = 0, l.w * l.h - 1 do
                local r, g, b, a = string.byte(s.data, l.at + 4 * i, l.at + 4 * i + 3)
                if r ~= want or g ~= want or b ~= want or a ~= 255 then
                    wrong = wrong + 1
                    seen[#seen + 1] = r .. "," .. g .. "," .. b .. "," .. a
                end
            end
        end
        -- Level 3 still holds whole squares: black and white.
        local l3 = levels[4]
        local first = string.byte(s.data, l3.at)
        return wrong, table.concat(seen, " ", 1, math.min(#seen, 4)), first
    end
    local wrong, seen, first = greys(true, 188)
    T("F2_a_checkerboard_averages_to_half_the_light_in_colour", wrong == 0 and (first == 0 or first == 255),
        string.format("%d pixels off 188 (%s); level 3 starts at %d", wrong, seen, first))
    wrong, seen = greys(false, 128)
    T("F2_a_checkerboard_averages_to_128_as_data", wrong == 0, string.format("%d pixels off 128 (%s)", wrong, seen))
end

-- F3
do
    local data = string.char(200, 100, 50, 255)
    local s = Filter.new(data, 1, 1, true)
    local done = Filter.step(s, 10)
    T("F3_one_pixel_is_its_only_level", done and s.levels == 1 and s.data == data, string.format("%d levels", s.levels))
end

-- F4
do
    local s = run(image(64, 16, checker(4)), 64, 16, true)
    local levels, bytes = layout(64, 16)
    local sizes = {}
    for _, l in ipairs(levels) do sizes[#sizes + 1] = l.w .. "x" .. l.h end
    T("F4_a_texture_not_square_halves_to_one_by_one", s.levels == 7 and #s.data == bytes
        and table.concat(sizes, " ") == "64x16 32x8 16x4 8x2 4x1 2x1 1x1",
        string.format("%d levels, %d bytes; %s", s.levels, #s.data, table.concat(sizes, " ")))
end

-- F4: 2 by 8, row y of value 30 y: 1 by 4 of 15, 75, 135 and 195, then one pixel wide, each pixel
-- averaged with itself across, 1 by 2 of 45 and 165, then 105.
do
    local s = run(image(2, 8, function(_, y) local v = 30 * y return { v, v, v, 255 } end), 2, 8, false)
    local levels = layout(2, 8)
    local got = {}
    for i = 2, 4 do
        local l = levels[i]
        for p = 0, l.h - 1 do got[#got + 1] = string.byte(s.data, l.at + 4 * p) end
    end
    T("F4_a_tall_texture_averages_one_pixel_wide_levels", s.levels == 4 and table.concat(got, " ") == "15 75 135 195 45 165 105",
        string.format("%d levels: %s", s.levels, table.concat(got, " ")))
end

-- F5: columns 0 and 1 are 0, 2 and 3 are 100, column 4 is 250; rows alike, so the 2 by 1 level is
-- 0 and 100 and the 1 by 1 level 50, with column 4 and row 2 left out.
do
    local values = { [0] = 0, 0, 100, 100, 250 }
    local s = run(image(5, 3, function(x) local v = values[x] return { v, v, v, v } end), 5, 3, false)
    local levels = layout(5, 3)
    local l1, l2 = levels[2], levels[3]
    local a, b = string.byte(s.data, l1.at), string.byte(s.data, l1.at + 4)
    local c = string.byte(s.data, l2.at)
    T("F5_an_odd_size_leaves_out_the_last_column_and_row", s.levels == 3 and a == 0 and b == 100 and c == 50,
        string.format("%d levels, level 1: %d %d, level 2: %d", s.levels, a, b, c))
end

-- F6: alpha 0 and 255 in a colour texture average to 128, not to light.
do
    local s = run(image(2, 2, function(x) return { 255, 255, 255, x == 0 and 0 or 255 } end), 2, 2, true)
    local r, _, _, a = string.byte(s.data, 17, 20)
    T("F6_alpha_is_averaged_as_stored_in_colour", s.levels == 2 and r == 255 and a == 128, string.format("rgb %d, alpha %d", r, a))
end

-- Speed, on a 1024 by 1024 image of noise, in calls of 64 rows.
do
    local seed = 1
    local function rnd() seed = (seed * 1103515245 + 12345) % 2147483648 return seed % 256 end
    local data = image(1024, 1024, function() return { rnd(), rnd(), rnd(), 255 } end)
    collectgarbage()
    local t0 = os.clock()
    local s = Filter.new(data, 1024, 1024, true)
    local longest, calls = 0, 0
    repeat
        local c0 = os.clock()
        local done = Filter.step(s, 64)
        longest = math.max(longest, os.clock() - c0)
        calls = calls + 1
    until done
    local ms = (os.clock() - t0) * 1000
    local pixels = 0
    for k, l in ipairs(layout(1024, 1024)) do if k > 1 then pixels = pixels + l.w * l.h end end
    print(string.format("[texture/mipmaps] 1024x1024: %.0f ms, %.0f output pixels a millisecond, %d calls of 64 rows, longest %.1f ms",
        ms, pixels / ms, calls, longest * 1000))
    T("F7_a_1024_texture_reaches_every_level", s.levels == 11, tostring(s.levels))
end

local finished = false
app:add_systems(Update, {}, function()
    if finished then return end
    finished = true
    suite.finish("TextureFilterSuite")
end)
