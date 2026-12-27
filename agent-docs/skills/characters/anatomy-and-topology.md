# Humanoid anatomy, hands and deformation topology in Blender

Use for a new body, a proportional variant, a sculpt or a retopology pass. Start with approved views, physical height, rest pose, camera use and a rights-cleared base or clean modeling surface. Preserve a copy before changing vertex order.

## Fit the body to landmarks

1. Align a common floor, centerline, crown and eye line across the views. Record normalized heights for chin, clavicles, rib cage, pelvis, wrists, knees and ankles. Measure width in front and depth in profile. Use the approved style's ratios. A fixed heads-per-body rule can erase the intended stylization.
2. Fit pelvis, rib cage, shoulder girdle and limbs before details. Check joint centers inside the volume from two axes. Establish slight elbow and knee bends for the intended IK plane. Inspect armpit space in A-pose, relaxed arms and overhead reach.
3. Use a clean quad base and editable subdivision for a known form. For a new sculpt, retain the high source and project manually placed loops onto it. Use separate projection regions around lips, inner thighs and fingers so a vertex cannot land on the opposite surface.
4. Place support loops through folds and across the stretching side. Keep poles away from high-curvature creases. Recheck silhouettes at the delivered resolution. Automatic remeshing can help explore volume. It cannot place expression or joint loops reliably.

## Hands and feet

Set the palm wedge, thumb base, knuckle arc, finger lengths and web depth before nails. Keep finger roots separate with room for a fist. Align the thumb for opposition. Inspect a relaxed hand, spread, pinch, grip and wrist twist. Check heel contact, forefoot bend and toe clearance in a step. Where a grip collapses, check pivot position and webbing before increasing density.

## Measure evaluated bounds and edge defects

Pass explicit visible mesh names at the intended frame. This reads evaluated geometry in world axes. For body proportions exclude hair, clothing, soles and props as appropriate. Dimensions below use the scene unit scale expressed as meters per Blender unit. Verify that assumption against a known dimension in the project.

```python
import bpy
import bmesh

def inspect_body(names):
    graph = bpy.context.evaluated_depsgraph_get()
    scale = bpy.context.scene.unit_settings.scale_length
    report = {}
    for name in names:
        obj = bpy.context.view_layer.objects[name].evaluated_get(graph)
        if obj.type != "MESH" or not obj.data.vertices:
            raise ValueError(f"Expected nonempty mesh: {name}")
        bm = bmesh.new()
        try:
            bm.from_mesh(obj.data)
            bm.transform(obj.matrix_world)
            coords = [v.co.copy() for v in bm.verts]
            lo = [min(p[i] for p in coords) for i in range(3)]
            hi = [max(p[i] for p in coords) for i in range(3)]
            report[name] = dict(
                size_m=[(b-a)*scale for a,b in zip(lo,hi)],
                floor_m=lo[2]*scale,
                boundary=sum(e.is_boundary for e in bm.edges),
                loose=sum(e.is_wire for e in bm.edges),
                overfull=sum(len(e.link_faces)>2 for e in bm.edges),
                zero_area=sum(f.calc_area()==0 for f in bm.faces))
        finally:
            bm.free()
    if not report:
        raise ValueError("Supply body mesh names")
    return report
```

Call `print(inspect_body(["Body"]))` with the actual object name. Investigate loose edges, overfull edges and collapsed faces. Explain intended open boundaries, including a neck socket or garment hem. This check cannot judge flow, hidden intersections or joint quality.

## Review and repair

Compare silhouettes and wireframes with `agent-docs/skills/characters/visual-review.md`. A pinched elbow can come from a misplaced pivot, a sharp weight gradient or missing loops. Change one cause at a time and compare the same pose. If an edit changes topology, invalidate dependent UV, skin and shape checks.

References include [Blender remeshing](https://docs.blender.org/manual/en/5.2/modeling/meshes/retopology.html) and [Blender Studio modeling guidance](https://studio.blender.org/tools/artist-guide/asset-creation/modeling).
