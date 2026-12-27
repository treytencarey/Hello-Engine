# Rig, skin and animate a humanoid for Hello

Use on approved topology. Record the skeleton, rest pose, bind transforms, bone mapping, locomotion convention and intended clip names. If replacing a skin, preserve the model's existing animation target paths and verify old clips before renaming anything.

## Controls and deformation

Fit hips, spine, neck, skull, clavicles, limbs and digits to joint centers. Establish bend direction in profile. Verify bone roll with test rotations. For Rigify keep the fitted metarig and generated controls in the editable file. Drive a clean deformation hierarchy on a separate delivery copy. Bake its evaluated motion before removing constraints. Export animated joints and necessary parents, with no control widgets.

Hello's `avatar/rig` uses anchors such as hips, neck, head, hands and feet plus hierarchy. Read the current manifest with `get_mod`. Check both sides, intermediary bones, finger roots, twist links and the model floor. Check the rest hand against `avatar/fingers` because curls start from its resting rotations. Compare actual discovered roles in the game.

## Validate bone weights

Use heat weights or masked nearest-surface transfer as a starting point. Normalize deform groups after adjusting shoulder, hip and webbing gradients. Preserve unrelated masks. Choose an influence budget after checking the target. Four is a conservative trial value.

```python
def weight_issues(obj, rig, limit=4, tolerance=1e-4):
    if obj.type != "MESH" or rig.type != "ARMATURE":
        raise ValueError("Expected a mesh and an armature")
    if not any(m.type == "ARMATURE" and m.object == rig and
               m.use_vertex_groups for m in obj.modifiers):
        raise ValueError("Expected vertex-group binding to this rig")
    bones = {b.name for b in rig.data.bones if b.use_deform}
    groups = {g.index for g in obj.vertex_groups if g.name in bones}
    bad = {"unweighted": [], "over_limit": [], "non_unit": []}
    if not obj.data.vertices or not groups:
        raise ValueError("Missing vertices or matching deform groups")
    for v in obj.data.vertices:
        w = [g.weight for g in v.groups if g.group in groups and g.weight > 0]
        if not w:
            bad["unweighted"].append(v.index)
        elif abs(sum(w)-1) > tolerance:
            bad["non_unit"].append(v.index)
        if len(w) > limit:
            bad["over_limit"].append(v.index)
    return bad
```

Call `weight_issues(body, rig)` on each intended skinned mesh. Check every returned vertex index. This examines source groups. Test deformation separately, including transformed parents, modifier masks and evaluated geometry. Compare with linear skinning when a Blender preview uses Preserve Volume.

## Stress and bake

1. Test arms overhead and forward, forearm twist, wrist bend, fist and pinch. Test neck turns, deep crouch, knee lift, ankles and toes. Inspect hair, jaw, gaze and clothing. Diagnose pivots, then weights, then correctives.
2. For retargeting, map source and destination roles, align rest orientations and units, calculate motion relative to rest, apply proportion corrections to translation and inspect contacts. Record the rights to imported motion.
3. Author the required clips. For a typical player consider Idle, Walk, Run, Jump, Fall and Crouch. Establish whether the mover or the clip supplies travel. Check pelvis height and avoid double movement. Compare heel and toe positions in world space through stance, accounting for mover travel for in-place clips.
4. In Blender 5.2 inspect each action's intended slot, owner, frame rate and range. Bake constrained transforms and driven shape values on a copy. Compare evaluated endpoints and neighboring frame velocities for loops. Avoid a repeated hold at the seam. Check jump takeoff, airborne transition and landing separately.
5. In Hello, verify state changes with `animation` and playback through `animation/clip`. Check the actual caller for crouch. For VR verify calibration, hand reach, finger curl, planted feet, elbows and knees with real tracked inputs. Document any untested trackers.

See [Rigify](https://docs.blender.org/manual/en/5.2/addons/rigify/basics.html) and `agent-docs/skills/characters/hello-glb.md` for delivery checks.
