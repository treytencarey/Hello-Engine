-- Whether two players' `voice/channels` (each `{ [<writer>] = "<channel>" }`, or nil) share any
-- channel. Plain: both halves of `voice` use it.
return function(a, b)
    for _, mine in pairs(a or {}) do
        for _, theirs in pairs(b or {}) do
            if mine == theirs then return true end
        end
    end
    return false
end
