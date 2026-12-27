# Stylized hair locks, garments, accessories and pose collisions

Use for a character with a fitted body, approved silhouettes and intended motion range. Keep a construction version and a separate delivery mesh. Review both at gameplay distance and in close-up.

## Build a readable hair silhouette

1. Mark the hairline, part, crown, sideburns and ear clearance. Block the overall mass with a continuous fitted cap or connected surface. Inspect the rear and the gap between nape and collar.
2. Draw a small number of primary curves from root to tip. Shape their cross sections with an editable bevel profile, vary radius and tilt, and split secondary locks where they change the silhouette. Make each tip taper over several segments. Fix twists by inspecting profile orientation along the curve.
3. Convert a copy. Inspect tip triangles, seams, split normals, UV direction and penetration at the scalp. Reduce longitudinal samples on straight sections before sacrificing silhouette. Check material backfaces from below.
4. Bind rigid regions to the head. For long sections, test weighted deformation and collar contact. Use secondary chains only when the chosen runtime can drive them or the motion is baked. Verify the rest pose when simulation is absent.

## Build clothing around motion

Use fitted panels with deliberate ease. Establish seams and volume before thickness, then place tension folds across anchors and compression folds on bent joints. For a hoodie, check the hood opening and lining separately, the shoulder seam through reach, the elbow at full bend and the cuff at wrist rotation. Preserve the garment's volume during weight transfer. Mask the opposite sleeve and nearby torso to prevent weight leaks.

Attach rigid buttons and buckles to appropriate local motion. Check drawstrings and hair against the jaw and chest. Remove concealed skin only on an export copy after confirming that animation and outfit changes cannot reveal a hole.

## Screen for intersecting surfaces

Pass two mesh objects at the current frame. For a useful test, use the same evaluated pose for both. The result counts overlapping polygon pairs and returns a sample of evaluated polygon indices. These may differ from source indices after modifiers.

```python
import bpy
from mathutils.bvhtree import BVHTree

def contact_pairs(first, second):
    graph = bpy.context.evaluated_depsgraph_get()
    def tree(src):
        obj = src.evaluated_get(graph)
        if obj.type != "MESH" or not obj.data.polygons:
            raise ValueError(f"Expected mesh faces: {src.name}")
        verts = [obj.matrix_world @ v.co for v in obj.data.vertices]
        faces = [tuple(p.vertices) for p in obj.data.polygons]
        return BVHTree.FromPolygons(verts, faces)
    if first == second:
        raise ValueError("Choose distinct surfaces")
    hits = tree(first).overlap(tree(second))
    return {"count": len(hits), "sample": hits[:12]}
```

Call `contact_pairs(sleeve, body)` at rest and at selected action frames. Compare corresponding images. Designed attachment points can register. A fully enclosed part can evade the test. The count does not measure clearance or penetration depth. Inspect the interior, seams and silhouette and record accepted exceptions.

## Fix the cause

If the rest pose clips, adjust pattern or clearance. If only motion clips, inspect weights, joint pivots and corrective shapes. Check motion between poses. For visual review follow `agent-docs/skills/characters/visual-review.md`. See [curve geometry](https://docs.blender.org/manual/en/5.2/modeling/curves/properties/geometry.html) and [data transfer](https://docs.blender.org/manual/en/5.2/modeling/modifiers/modify/data_transfer.html).
