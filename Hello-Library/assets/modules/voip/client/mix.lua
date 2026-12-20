-- voip's arithmetic: how loud a participant plays in each ear, and one 20 ms block of the mix.
-- Stateless.

local M = {}

-- `value` held between 0 and 1, or nil when it is not a finite number.
local function level(value)
    if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then return nil end
    return math.max(0, math.min(1, value))
end

--- The volume in each ear from `voip/volume`'s entries, each a number or `{ left, right }`,
--- multiplied; 1 with none. An entry of another shape counts as 1, and its name is in `bad`.
--- @return number left, number right, table bad
function M.volume(entries)
    local left, right, bad = 1, 1, {}
    for writer, entry in pairs(entries) do
        local l, r
        if type(entry) == "table" then
            l, r = level(entry.left), level(entry.right)
        else
            l = level(entry)
            r = l
        end
        if l == nil or r == nil then
            bad[#bad + 1] = tostring(writer)
        else
            left, right = left * l, right * r
        end
    end
    table.sort(bad)
    return left, right, bad
end

-- `n` samples of 16-bit PCM, as a `string.pack` format.
local function format(n)
    return "<" .. string.rep("i2", n)
end

--- One 20 ms block of the mix, as 16-bit PCM at `rate`: interleaved left and right when `takes` is
--- 2, else the average of the two ears. Each source's volume goes from `from` to `to` in a straight
--- line that ends on its last sample. The sum is clamped to 16 bits, and resampled, linearly, when
--- `rate` is not 48 kHz.
--- @param parts table  one for each source: { pcm = <960 mono samples at 48 kHz, as a byte string>,
---     from = { <left>, <right> }, to = { <left>, <right> } }
function M.block(parts, takes, rate)
    local mixed, size = {}, takes == 2 and 1920 or 960
    for n, part in ipairs(parts) do
        local block = { string.unpack(format(960), part.pcm) }
        local l, r, to_l, to_r = part.from[1], part.from[2], part.to[1], part.to[2]
        if takes ~= 2 then
            l, to_l = (l + r) / 2, (to_l + to_r) / 2
        end
        local step_l, step_r = (to_l - l) / 960, (to_r - r) / 960
        if takes == 2 and n == 1 then
            for i = 1, 960 do
                local v = block[i]
                mixed[2 * i - 1] = v * (l + step_l * i)
                mixed[2 * i] = v * (r + step_r * i)
            end
        elseif takes == 2 then
            for i = 1, 960 do
                local v, at = block[i], 2 * i
                mixed[at - 1] = mixed[at - 1] + v * (l + step_l * i)
                mixed[at] = mixed[at] + v * (r + step_r * i)
            end
        elseif n == 1 then
            for i = 1, 960 do mixed[i] = block[i] * (l + step_l * i) end
        else
            for i = 1, 960 do mixed[i] = mixed[i] + block[i] * (l + step_l * i) end
        end
    end
    for i = 1, size do
        local v = mixed[i]
        -- `// 1` rounds down, with no call for each sample.
        if v > 32767 then mixed[i] = 32767 elseif v < -32768 then mixed[i] = -32768 else mixed[i] = (v + 0.5) // 1 end
    end
    if rate == 48000 then return string.pack(format(size), table.unpack(mixed, 1, size)) end
    local ears = size // 960
    local count, step, out = math.floor(960 * rate / 48000), 48000 / rate, {}
    for j = 0, count - 1 do
        local x = j * step
        local i = x // 1
        local near, far = i * ears, math.min(i + 1, 959) * ears
        for ear = 1, ears do
            local a = mixed[near + ear]
            out[j * ears + ear] = (a + (mixed[far + ear] - a) * (x - i) + 0.5) // 1
        end
    end
    return string.pack(format(count * ears), table.unpack(out, 1, count * ears))
end

return M
