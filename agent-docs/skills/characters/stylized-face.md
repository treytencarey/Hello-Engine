# Stylized and anime faces, eyelids, expression shapes and visemes

Use for a speaking humanoid head or a face that needs tracking. Obtain neutral front, profile and three-quarter views, gaze range and intended expression set. Decide what the character looks like at rest and what changes with emotion. Keep a neutral editable head before creating variations.

## Shape the likeness and loop flow

- Match cranial depth, jaw angle, brow shelf, cheeks, nose projection, muzzle and ear attachment at the same camera settings. A front view can hide a flat profile. Compare the silhouette from below and above.
- Build continuous orbital loops with a clear lid edge and enough supporting surface to close. Connect the inner corner to the nose bridge and distribute cheek density toward the mouth. Place mouth loops around the lip opening, extending into a mouth bag. Check the corners with smile and jaw open. Move poles off folds.
- For wide graphic eyes, test shallower curved sclera and iris surfaces against spherical eyes. Seat the lids on the chosen curvature. Inspect side gaze for floating irises and lid clipping. Preserve enough corneal clearance for highlights. Verify surface orientation and backface culling in the game.
- Let eye bones aim, and let lids follow the eye surface through intermediate shapes. Give jaw rotation one owner. When a jaw bone opens the mouth, sculpt only the residual lip and cheek movement in the shape. Check teeth and tongue against jaw motion.

## Validate real facial motion

Freeze topology before sculpting relative keys. Specify left and right from the character's perspective. Define the required channel list for the actual input source. Keep a table mapping source channel, destination bone or shape, neutral, range and combinations. A tracker preset and a viseme inventory can overlap. Avoid double-driving a mouth opening.

This function checks required moving channels on one Blender mesh against their relative keys in local coordinates. Skip intentionally neutral channels such as silence. Supply a tolerance in that mesh's local units. It reads the source keys without editing values.

```python
def shape_report(obj, required, tolerance=1e-6):
    keys = obj.data.shape_keys
    names = list(required)
    if not names or tolerance < 0:
        raise ValueError("Specify moving keys and nonnegative tolerance")
    if keys and not keys.use_relative:
        raise ValueError("Expected relative shape keys")
    report = {}
    for name in names:
        key = keys.key_blocks.get(name) if keys else None
        if key is None:
            report[name] = {"status": "missing"}
            continue
        base = key.relative_key
        distances = [(a.co-b.co).length
                     for a,b in zip(key.data, base.data, strict=True)]
        moved = sum(d > tolerance for d in distances)
        report[name] = dict(status="moving" if moved else "empty",
                            vertices=moved, peak=max(distances, default=0))
    return report
```

For example, call `shape_report(head, ["blink_L", "blink_R", "smile"])` using the project's names. Fail on missing or empty requested motion. A single stray vertex can pass the displacement test. Inspect affected regions and check for masking, muted keys and driver overrides.

## Expression acceptance

Review neutral, halfway and full shape values for each side. Check blink plus up/down gaze, squint plus smile, jaw plus rounded vowels, closed lips for P/B/M and lip-to-teeth contact for F/V. Inspect both corners in profile. Correct gaps and unintended jaw translation before adding combined correctives. A Blender driver requires a baked channel or confirmed runtime implementation. Repeat the checks after export using `agent-docs/skills/characters/hello-glb.md`.

See [Blender shape keys](https://docs.blender.org/manual/en/5.2/animation/shape_keys/index.html) and the [VRM expression vocabulary](https://github.com/vrm-c/vrm-specification/blob/master/specification/VRMC_vrm-1.0/expressions.md) for optional mapping terminology.
