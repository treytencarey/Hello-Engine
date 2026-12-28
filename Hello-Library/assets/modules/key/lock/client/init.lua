-- The client half of `key/lock`: a map's lock shows here what the server decided about it.
--
-- A map's node is each side's own copy, so the server keeps one record per named map lock
-- (`key/lock/node = { name, open, given, words }`, see the server half). Its arriving or changing,
-- or the lock's node arriving after it, puts it on this side's copy of the node of that name:
-- `key/lock/open` while open, `key/lock/given`, and the words in `interact/target.locked["key/lock"]`
-- that `interact` shows in place of the prompt (and that stop it asking). A replicated lock syncs
-- these itself and has no record.
app:add_systems(First, {
    Query[{
        ["or"] = { added = { "key/lock/node" }, changed = { "key/lock/node" } },
    }],
    Query[{ added = { "key/lock" }, with = { "Name" } }],
    Query[{ with = { "key/lock/node" } }],
    Query[{ with = { "key/lock", "Name" }, optional = { "key/lock/open", "interact/target" } }],
    Commands,
}, function(changed, arrived, records, locks, commands)
    local moved = {}
    for _, r in ipairs(changed:iter()) do moved[r:get("key/lock/node").name] = true end
    local fresh = {}
    for _, e in ipairs(arrived:iter()) do fresh[e:id()] = true end
    if next(moved) == nil and next(fresh) == nil then return end
    local by_name = {}
    for _, r in ipairs(records:iter()) do
        local record = r:get("key/lock/node")
        by_name[record.name] = record
    end
    for _, lock in ipairs(locks:iter()) do
        local name = lock:get("Name").name
        local record = by_name[name]
        if record and (moved[name] or fresh[lock:id()]) then
            local e = commands:entity(lock:id())
            if record.open and not lock:has("key/lock/open") then
                e:insert({ ["key/lock/open"] = {} })
            elseif not record.open and lock:has("key/lock/open") then
                e:remove("key/lock/open")
            end
            local given = {}
            for _, g in ipairs(record.given or {}) do given[#given + 1] = g end
            e:insert({ ["key/lock/given"] = given })
            if lock:has("interact/target") and (lock:get("interact/target").locked or {})["key/lock"] ~= record.words then
                local words = record.words
                e:entry("interact/target"):and_modify(function(t)
                    t.locked = t.locked or {}
                    t.locked["key/lock"] = words
                end)
            end
        end
    end
end):in_set("key/lock/node")
