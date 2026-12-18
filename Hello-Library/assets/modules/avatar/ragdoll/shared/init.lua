-- A limp body: a ragdoll of jointed physics bodies the bones follow, on each client that asks for
-- it. The request and the work are the client's (`client/init.lua`), the choice and shape of the
-- bodies `plan.lua`'s; the tuning's defaults are here.
--
-- avatar/ragdoll/tune = {
--     group = <the collision group the ragdoll's bodies are members of, kept for them: the body's own
--         colliders leave it out of their filters while it is limp>,
--     share = <the least part of the model's vertices a bone carries to have a body of its own>,
--     min_length = <the least length a bone has to have a body of its own, a part of the model's
--         longest extent>,
--     turn = <radians a bone turns from the one above past which half `min_length` will do>,
--     max_bodies = <the most bodies; past it, the body carrying fewest vertices joins the one above>,
--     percentile = <how much of a body's vertices its capsule takes in, 0.9 nine in ten>,
--     density = <kilograms per cubic metre of every capsule>,
--     damping = { linear, angular } = <how fast the bodies lose speed and spin>,
--     cone = <radians each way a joint with nothing else to go by turns, about each axis, from where
--         it went limp>,
--     fade = <seconds the bones take back to the clip on a body with no `avatar` (which has its
--         own `fade.out_time`)>,
--     limits = { <a rig role, its side left off: Spine, Head, UpperArm, ...> = { x, y, z } = <radians
--         each way a ball joint turns from where it went limp, about the body's right, up and forward,
--         each `{ min, max }`>; LowerArm, LowerLeg = { min, max } = <radians an elbow or knee folds,
--         0 straight> }: on a body whose rig is ready; `Chest` and `UpperChest` take `Spine`'s,
--         `Neck` takes `Head`'s,
--     joints = { [<bone name>] = { x, y, z } (a ball's limits, from where it went limp) |
--         { axis, limits } (a hinge about `axis`, in the bone's own space, `limits` = { min, max }
--         from the bone's rest, as Blender's are; from where it went limp on a plan with no mesh) }:
--         a game's own, over the model's own (`avatar/ragdoll/joint` on a bone) and everything above,
-- }

return {
    defaults = {
        ["avatar/ragdoll/tune"] = {
            group = "GROUP_32",
            share = 0.01,
            min_length = 0.08,
            turn = 0.8,
            max_bodies = 24,
            percentile = 0.9,
            density = 1000,
            damping = { linear = 0.5, angular = 4 },
            cone = 0.9,
            fade = 0.4,
            limits = {
                Spine = { x = { -1.3, 1.3 }, y = { -0.9, 0.9 }, z = { -0.9, 0.9 } },
                Head = { x = { -1.3, 1.3 }, y = { -1.4, 1.4 }, z = { -1.1, 1.1 } },
                Shoulder = { x = { -0.4, 0.4 }, y = { -0.4, 0.4 }, z = { -0.5, 0.5 } },
                UpperArm = { x = { -1.8, 1.8 }, y = { -1, 1 }, z = { -1.8, 1.8 } },
                Hand = { x = { -1.2, 1.2 }, y = { -0.6, 0.6 }, z = { -1, 1 } },
                UpperLeg = { x = { -1.6, 1.6 }, y = { -0.4, 0.4 }, z = { -0.7, 0.7 } },
                Foot = { x = { -0.8, 0.8 }, y = { -0.3, 0.3 }, z = { -0.4, 0.4 } },
                LowerArm = { 0, 2.5 },
                LowerLeg = { 0, 2.4 },
            },
            joints = {},
        },
    },
}
