import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:board_planner/features/board/board_camera.dart';

void main() {
  late BoardCamera camera;

  setUp(() {
    camera = BoardCamera();
    camera.setViewportSize(const Size(1200, 800));
  });

  tearDown(() {
    camera.dispose();
  });

  test('world and screen transforms are inverse at any zoom', () {
    camera.reset(
      center: const Offset(125000, -87000),
      scale: 1.75,
    );
    const world = Offset(-240000, 315000);

    final screen = camera.worldToScreen(world);
    final restored = camera.screenToWorld(screen);

    expect(restored.dx, closeTo(world.dx, 1e-8));
    expect(restored.dy, closeTo(world.dy, 1e-8));
  });

  test('zoom keeps the world point under the cursor fixed', () {
    camera.reset(
      center: const Offset(300, -450),
      scale: 1.0,
    );
    const cursor = Offset(270, 510);
    final anchorWorld = camera.screenToWorld(cursor);

    camera.zoomAt(cursor, 2.25);

    final restored = camera.screenToWorld(cursor);
    expect(restored.dx, closeTo(anchorWorld.dx, 1e-8));
    expect(restored.dy, closeTo(anchorWorld.dy, 1e-8));
    expect(camera.scale, closeTo(2.25, 1e-8));
  });

  test('pan and pinch gesture preserve the captured world anchor', () {
    const startFocal = Offset(300, 240);
    const nextFocal = Offset(390, 310);
    final anchorWorld = camera.screenToWorld(startFocal);

    camera.updateGesture(
      anchorWorld: anchorWorld,
      focalScreenPoint: nextFocal,
      initialScale: 1.0,
      gestureScale: 1.8,
    );

    final restored = camera.screenToWorld(nextFocal);
    expect(restored.dx, closeTo(anchorWorld.dx, 1e-8));
    expect(restored.dy, closeTo(anchorWorld.dy, 1e-8));
    expect(camera.scale, closeTo(1.8, 1e-8));
  });

  test('fit bounds centers content and respects configured scale limits', () {
    const bounds = Rect.fromLTRB(-90000, -70000, 120000, 80000);

    camera.fitBounds(bounds);

    final screenCenter = camera.worldToScreen(bounds.center);
    expect(screenCenter.dx, closeTo(camera.viewportCenter.dx, 1e-8));
    expect(screenCenter.dy, closeTo(camera.viewportCenter.dy, 1e-8));
    expect(camera.scale, greaterThanOrEqualTo(0.1));
    expect(camera.scale, lessThanOrEqualTo(1.5));
  });

  test('viewport resize preserves the world point at the camera center', () {
    const center = Offset(400000, -500000);
    camera.reset(center: center, scale: 0.75);

    expect(camera.setViewportSize(const Size(1600, 900)), isTrue);
    expect(camera.worldToScreen(center), const Offset(800, 450));
    expect(camera.setViewportSize(const Size(1600, 900)), isFalse);
  });
}
