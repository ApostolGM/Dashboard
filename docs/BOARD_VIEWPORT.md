# Board viewport architecture

## Coordinate systems

The board has one persistent **world coordinate system**. Node positions (`BoardNode.x` and `BoardNode.y`) are always world coordinates. No file format, sync payload, group relationship, or edge endpoint stores screen coordinates.

The viewport uses a single `BoardCamera`:

- `center` is the world point displayed at the center of the viewport.
- `scale` is the number of screen pixels per world unit.
- `viewportSize` is the actual size of the board viewport, not the full application window.

The only allowed conversions are:

`screen = viewportCenter + (world - camera.center) * camera.scale`

`world = camera.center + (screen - viewportCenter) / camera.scale`

## Rendering

- `BoardScreen` owns the camera and top-level board interactions.
- `BoardCamera` owns pan, zoom, fit-to-content, and coordinate conversion.
- `GridPainter`, `EdgesPainter`, visible node placement, drag/drop hit testing, and `MiniMap` all use the same camera.
- The board is laid out in a viewport-sized stack. Nodes outside the visible world rectangle plus a small margin are not built.
- There is no finite 20,000-unit scene, dynamic origin, canvas chunking, or scene rebase.

## Interaction rules

- Dragging a node changes its world position by screen delta divided by camera scale.
- Panning an empty area changes the camera center by the inverse screen delta.
- Zooming is anchored to the pointer/focal point: the world coordinate under that point stays fixed during zoom.
- The minimap uses the same world bounds and camera-visible rectangle. Clicking or dragging it changes the camera center without changing the zoom level.
- Resizing the viewport changes the viewport dimensions, not node coordinates.

## Invariants for future changes

1. Never add screen offsets to `BoardNode.x/y`.
2. Never create a second camera transform for the grid, edges, nodes, or minimap.
3. Do not introduce a finite canvas origin or shift persisted node coordinates to keep them inside a render box.
4. Any pointer position used for hit testing must first be converted from global to viewport-local, then through `BoardCamera.screenToWorld`.
5. Any screen-space drag delta that moves a node must be divided by `BoardCamera.scale`.
6. Camera math changes require updating `test/features/board/board_camera_test.dart`.

## Data and synchronization

This viewport rewrite intentionally does not change `BoardState` persistence, JSON model fields, edge IDs, group IDs, LWW merge behavior, tombstones, backup files, or LAN sync protocol. Board nodes and edges remain in world coordinates, so existing saved boards do not need coordinate migration.
