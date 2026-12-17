-- A limp body: a ragdoll of jointed physics bodies the bones follow, on each client that asks for
-- it. The request and the work are the client's (`client/init.lua`); the tuning's defaults are here.
--
-- avatar/ragdoll/tune = {
--     group = <the collision group the ragdoll's bodies are members of, kept for them: the body's own
--         colliders leave it out of their filters while it is limp>,
--     radius = { Hips, Spine, Head, Hand, UpperArm, LowerArm, UpperLeg, LowerLeg } = <each
--         capsule's radius, in metres; `Spine` is the torso's, from the spine's head to the neck's;
--         `Hand` the ball's over a hand whose fingers the rig did not find>,
--     density = <kilograms per cubic metre of every capsule>,
--     damping = { linear, angular } = <how fast the bodies lose speed and spin>,
--     limits = {
--         Spine, Head, UpperArm, UpperLeg = { x, y, z } = <radians each way a ball joint turns from
--             where it went limp, about the body's right, up and forward, each `{ min, max }`>,
--         LowerArm, LowerLeg = { min, max } = <radians an elbow or knee folds, 0 straight>,
--     },
-- }

return {
    defaults = {
        ["avatar/ragdoll/tune"] = {
            group = "GROUP_32",
            radius = {
                Hips = 0.11,
                Spine = 0.11,
                Head = 0.1,
                Hand = 0.05,
                UpperArm = 0.045,
                LowerArm = 0.04,
                UpperLeg = 0.065,
                LowerLeg = 0.05,
            },
            density = 1000,
            damping = { linear = 0.5, angular = 4 },
            limits = {
                Spine = { x = { -1.3, 1.3 }, y = { -0.9, 0.9 }, z = { -0.9, 0.9 } },
                Head = { x = { -1.3, 1.3 }, y = { -1.4, 1.4 }, z = { -1.1, 1.1 } },
                UpperArm = { x = { -1.8, 1.8 }, y = { -1, 1 }, z = { -1.8, 1.8 } },
                UpperLeg = { x = { -1.6, 1.6 }, y = { -0.4, 0.4 }, z = { -0.7, 0.7 } },
                LowerArm = { 0, 2.5 },
                LowerLeg = { 0, 2.4 },
            },
        },
    },
}
