Implements hello-plans:detail-defaults

## Why

The engine core will keep every `VisibilityRange`'s render slot fresh in every VM. That makes `lod/auto`'s own fix for the stale-slot fault unneeded, and covers `lod/range` too. Every windowed client world will also get `texture/mipmaps` and `lod/auto` by default, so their manifests must say so.

## What Changes

- Once the engine has its module: `lod/auto/fresh_slots` is removed, and `lod/auto`'s and `lod/range`'s manifests say the engine keeps slots fresh.
- W7 stays, proving the engine's fix through `lod/auto`.
- The manifests of `texture/mipmaps` and `lod/auto` say they come with every windowed client world, and how a world opts out at boot.

## Impact

Hello-Library `lod/auto` (code, manifest, suite comment), `lod/range` and `texture/mipmaps` (manifests). The mods' behaviour is unchanged.
