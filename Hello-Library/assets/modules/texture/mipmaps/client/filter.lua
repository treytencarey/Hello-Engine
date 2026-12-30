-- The mip levels of an 8-bit RGBA image, made a row at a time: each pixel of a level the average of
-- four of the level above. Plain functions on plain data, no engine calls, so the work can be paced
-- and its state kept anywhere.
--
-- local s = Filter.new(data, width, height, srgb)
-- repeat until Filter.step(s, 64)       -- up to 64 rows of output a call
-- s.data: every level, largest first, as one string; s.levels: how many
--
-- `data` is the image's bytes, four to a pixel, rows from the top. A level is half the size of the
-- one above, rounded down, never under one pixel, down to one by one, as the GPU sizes them; where
-- a size is odd, the last column or row is left out of the average. With `srgb` the colour is
-- averaged in linear light, through two tables, and alpha as stored; without it, all four channels
-- as stored (normal, metallic-roughness and occlusion data).
--
-- Joins are calls of `step` to themselves (`s.joining` says one is next): a finished level's rows
-- into one string, which the next level reads (16 MB for a 4096 texture's first level, about 12
-- ms), and at the end the image and its levels into `s.data`, with one `..`, which sizes the result
-- once and copies each part once (about 15 ms for a 4096 texture, 4 ms for a 2048 one;
-- `table.concat`, growing its buffer as it goes, took 60 to 100 ms for the 4096 one).

local Filter = {}

-- sRGB byte to linear light, and linear light (in 4096 steps) back to the nearest byte.
local TO_LINEAR, TO_SRGB = {}, {}
for i = 0, 255 do
    local c = i / 255
    TO_LINEAR[i] = c <= 0.04045 and c / 12.92 or ((c + 0.055) / 1.055) ^ 2.4
end
for i = 0, 4095 do
    local l = i / 4095
    local c = l <= 0.0031308 and l * 12.92 or 1.055 * l ^ (1 / 2.4) - 0.055
    TO_SRGB[i] = math.floor(c * 255 + 0.5)
end

-- How many levels an image of this size has, itself included.
function Filter.count(width, height)
    local n, size = 1, math.max(width, height)
    while size > 1 do
        size = size // 2
        n = n + 1
    end
    return n
end

-- The state only: `step` does the work. `src` is the level read, `rows` the rows of the level made.
function Filter.new(data, width, height, srgb)
    local one = width == 1 and height == 1
    return {
        src = data, w = width, h = height, srgb = srgb,
        nw = math.max(1, width // 2), nh = math.max(1, height // 2),
        y = 0, rows = {}, out = {},
        parts = { data }, levels = 1, done = one, joining = false,
        data = one and data or nil,
    }
end

-- The image and its levels as one string. One `..` over them all; past 15 levels (an image over
-- 16384 pixels, larger than a GPU takes) `table.concat`.
local function join(p)
    if #p > 15 then return table.concat(p) end
    return p[1] .. (p[2] or "") .. (p[3] or "") .. (p[4] or "") .. (p[5] or "") .. (p[6] or "") .. (p[7] or "")
        .. (p[8] or "") .. (p[9] or "") .. (p[10] or "") .. (p[11] or "") .. (p[12] or "") .. (p[13] or "")
        .. (p[14] or "") .. (p[15] or "")
end

local byte, floor = string.byte, math.floor

-- Up to `rows` rows of output, or a join; true once every level is made and joined, `s.data`
-- holding them all. A row of the next level comes from two rows of the one above, each pair of
-- pixels read into locals, so a row makes no garbage but its own string.
function Filter.step(s, rows)
    if s.joining then
        s.joining = false
        if s.y == s.nh then
            -- A level finished: its rows joined, read by the next.
            local level = table.concat(s.rows)
            s.parts[#s.parts + 1] = level
            s.levels = s.levels + 1
            s.src, s.w, s.h = level, s.nw, s.nh
            s.nw, s.nh = math.max(1, s.w // 2), math.max(1, s.h // 2)
            s.y, s.rows = 0, {}
            s.joining = s.w == 1 and s.h == 1
        else
            s.data, s.parts, s.src, s.rows = join(s.parts), nil, nil, nil
            s.done = true
        end
        return s.done
    end
    while rows > 0 and not s.done do
        local src, w, srgb, nw, out = s.src, s.w, s.srgb, s.nw, s.out
        local top, bottom = 2 * s.y * w * 4, math.min(2 * s.y + 1, s.h - 1) * w * 4
        -- A level one pixel wide averages its one column with itself.
        local step = w > 1 and 4 or 0
        for x = 0, nw - 1 do
            local i = 8 * x
            local r1, g1, b1, a1 = byte(src, top + i + 1, top + i + 4)
            local r2, g2, b2, a2 = byte(src, top + i + step + 1, top + i + step + 4)
            local r3, g3, b3, a3 = byte(src, bottom + i + 1, bottom + i + 4)
            local r4, g4, b4, a4 = byte(src, bottom + i + step + 1, bottom + i + step + 4)
            local o = 4 * x
            if srgb then
                out[o + 1] = TO_SRGB[floor((TO_LINEAR[r1] + TO_LINEAR[r2] + TO_LINEAR[r3] + TO_LINEAR[r4]) * 1023.75 + 0.5)]
                out[o + 2] = TO_SRGB[floor((TO_LINEAR[g1] + TO_LINEAR[g2] + TO_LINEAR[g3] + TO_LINEAR[g4]) * 1023.75 + 0.5)]
                out[o + 3] = TO_SRGB[floor((TO_LINEAR[b1] + TO_LINEAR[b2] + TO_LINEAR[b3] + TO_LINEAR[b4]) * 1023.75 + 0.5)]
            else
                out[o + 1] = (r1 + r2 + r3 + r4 + 2) // 4
                out[o + 2] = (g1 + g2 + g3 + g4 + 2) // 4
                out[o + 3] = (b1 + b2 + b3 + b4 + 2) // 4
            end
            out[o + 4] = (a1 + a2 + a3 + a4 + 2) // 4
        end
        s.y = s.y + 1
        s.rows[s.y] = string.char(table.unpack(out, 1, nw * 4))
        rows = rows - 1
        if s.y == s.nh then
            s.joining = true
            return false
        end
    end
    return s.done
end

return Filter
