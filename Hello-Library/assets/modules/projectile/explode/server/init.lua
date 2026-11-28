-- The server half: the end. A ball whose copy here hit something (`projectile/explode/hit`,
-- from the shared half) is already hidden and reacts no more; the server despawns it `LINGER`
-- seconds later, a `cooldown` timer, `projectile/explode/ending`, and the despawn reaches
-- every client. A client's copy flies a little behind this one, launched a frame or two after
-- it arrives and stepped by its own physics clock, while the despawn crosses as fast as the
-- spawn did: ended at once, the copy is gone before it reaches what the server's hit, and that
-- client shows no explosion.

local LINGER = 0.2

app:add_systems(Update, {
    Query[{
        added = { "projectile/explode/hit" },
        with = { "projectile/explode" },
    }],
    Commands,
}, function(hit, commands)
    for _, e in ipairs(hit:iter()) do
        commands:entity(e:id()):entry("cooldown"):or_default():and_modify(function(timers)
            timers["projectile/explode/ending"] = { remaining = LINGER }
        end)
    end
end):in_set("projectile/explode/end"):after("projectile/explode")

-- Its timer ended. A ball whose `projectile/explode` was taken off meanwhile shows again and
-- stays; one its lifetime ended first is despawned already, which `try_despawn` passes by. In
-- `Update`, as the end was before the timer: the `First` writes on the ball (`cooldown`'s) have
-- landed by then.
app:add_systems(Update, {
    Query[{
        removed = { "projectile/explode/ending" },
        with = { "projectile/explode", "projectile/explode/hit" },
    }],
    Commands,
}, function(ended, commands)
    for _, e in ipairs(ended:iter()) do
        commands:entity(e:id()):try_despawn()
    end
end):in_set("projectile/explode/ended")
