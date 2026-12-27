# Review a character with matched orthographic and perspective renders

Use after every major modeling stage and again on the imported delivery. Gather the approved references, previous checkpoint, subject collection, fixed framing, pose, material settings and current defect list. Record any camera or design change before comparing versions.

## Capture five views in Blender

Use a disposable background scene with only the intended subject and lights visible. Prepare a readable preview environment. Set a neutral frame. The function assumes Blender Z up, a subject facing negative Y and a square frame. Supply the world-space center and framing span in scene units. Include a margin for hair, fingers, feet and projecting accessories. Keep both values fixed between revisions. Adapt the directions once if the source faces elsewhere.

```python
from pathlib import Path
from mathutils import Vector
import bpy

def review_views(directory, center, span, pixels=768):
    if not bpy.app.background:
        raise RuntimeError("Use a disposable background process")
    if span <= 0 or pixels < 64:
        raise ValueError("Invalid framing or size")
    folder = Path(directory).resolve()
    folder.mkdir(parents=True, exist_ok=False)
    scene = bpy.context.scene
    r = scene.render
    r.resolution_x = r.resolution_y = pixels
    r.resolution_percentage = 100
    r.pixel_aspect_x = r.pixel_aspect_y = 1
    r.use_border = r.use_sequencer = r.use_compositing = False
    r.image_settings.file_format = "PNG"
    r.use_file_extension = True
    if any(m.camera for m in scene.timeline_markers):
        raise ValueError("Remove camera bindings in the review copy")
    data = bpy.data.cameras.new("Review")
    cam = bpy.data.objects.new("Review", data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    data.ortho_scale = span
    data.lens, data.sensor_width = 55, 36
    data.clip_start, data.clip_end = span/1000, span*10
    views = {"front": (0,-1,0), "side": (1,0,0), "back": (0,1,0),
             "perspective": (0,-1,0.12), "three_quarter": (1,-1,0.12)}
    for name, direction in views.items():
        ortho = name in ("front", "side", "back")
        data.type = "ORTHO" if ortho else "PERSP"
        dist = span * (2 if ortho else data.lens/data.sensor_width)
        offset = Vector(direction).normalized() * dist
        cam.location = Vector(center) + offset
        cam.rotation_euler = (-offset).to_track_quat("-Z","Y").to_euler()
        path = folder / (name + ".png")
        r.filepath = str(path)
        if "FINISHED" not in bpy.ops.render.render(write_still=True):
            raise RuntimeError(name)
    return check_views(folder)

def check_views(folder):
    files = []
    for name in ("front", "side", "back", "perspective", "three_quarter"):
        path = Path(folder) / (name + ".png")
        with path.open("rb") as stream:
            if stream.read(8) != bytes.fromhex("89504e470d0a1a0a"):
                raise ValueError(f"Invalid PNG header: {path}")
        files.append(str(path))
    return files
```

For example, `review_views("review/body-v003", (0,0,0.9), 2.2)` suits a roughly 1.8-unit upright subject centered over the origin. Change the inputs for the actual bounds. The function changes render settings and creates a camera in memory. Exit without saving that scene. The new folder requirement protects earlier captures. A partial set needs a fresh output directory.

## Read the images

Open every image. Verify actual subject, projection, orientation, framing and exposure. The file check detects missing outputs and invalid headers only. Reject blank, clipped, repeated or wrong-pose renders. Workbench helps assess volume. Use final materials and runtime lighting for shading decisions.

| Stage | Look for | Correct and capture again |
|---|---|---|
| Body and hands | Ground plane, shoulder slope, proportions, fingertip separation, silhouette at game size | Resolve landmark and volume errors before fine detail. |
| Head | Eye line, skull depth, cheek planes, lip contact, blink and side gaze | Check close-ups and topology under motion. |
| Hair and garments | Back silhouette, visible roots, tips, hood clearance, deep folds and clipping | Change volumes or weights according to the failing pose. |
| Delivery | Color, material boundaries, UV seams, joints, culling and motion | Compare source, fresh import and game under comparable lighting. |

## Gate the next stage

Record the checkpoint ID, view and pose, reference, defect, severity, correction, before and after images and remaining exceptions. Save a new scene version after inspection. Preserve approved work. Request approval at agreed milestones. If the same defect persists through repeated revisions, compare a different construction method using identical framing before continuing.

Return to `agent-docs/workflows/characters/create-humanoid.md` for the next stage.
