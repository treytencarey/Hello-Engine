-- One stat, `dt` seconds after its entry was written, under its rates: its max moves by the sum
-- of its max rates and stays between `min` and `initial_max`; its value moves by the sum of its
-- value rates and stays between `min` and that max. Pure: both halves of `stats` use it, the
-- server for the authority and the owner's client for its prediction. A stat sub-mod may require
-- it too, as a parent's plain functions.
--
-- entry = { value, min, max, initial_max }
-- rates = { value = { [<source>] = <per second> }, max = { [<source>] = <per second> } }

return function(entry, rates, dt)
    local value_rate, max_rate = 0, 0
    for _, r in pairs(rates and rates.value or {}) do value_rate = value_rate + r end
    for _, r in pairs(rates and rates.max or {}) do max_rate = max_rate + r end
    local max = math.min(math.max(entry.max + max_rate * dt, entry.min), entry.initial_max)
    local value = math.min(math.max(entry.value + value_rate * dt, entry.min), max)
    return value, max
end
