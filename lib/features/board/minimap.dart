import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/board_state.dart';
import '../../core/models.dart';
import 'board_camera.dart';

class MiniMap extends StatelessWidget {
  const MiniMap({
    super.key,
    required this.state,
    required this.camera,
  });

  final BoardState state;
  final BoardCamera camera;

  static const double mapWidth = 168;
  static const double mapHeight = 116;

  Rect _contentBounds(List<BoardNode> nodes) {
    var left = double.infinity;
    var top = double.infinity;
    var right = double.negativeInfinity;
    var bottom = double.negativeInfinity;

    for (final node in nodes) {
      final nodeSize = state.nodeSizes[node.id] ?? const Size(180, 64);
      left = math.min(left, node.x);
      top = math.min(top, node.y);
      right = math.max(right, node.x + nodeSize.width);
      bottom = math.max(bottom, node.y + nodeSize.height);
    }

    if (!left.isFinite) return Rect.zero;
    if (right - left < 1) right = left + 1;
    if (bottom - top < 1) bottom = top + 1;
    return Rect.fromLTRB(left, top, right, bottom);
  }

  Offset _mapToWorld(
    Offset local,
    Rect bounds,
    double scale,
    double offsetX,
    double offsetY,
  ) {
    return Offset(
      bounds.left + (local.dx - offsetX) / scale,
      bounds.top + (local.dy - offsetY) / scale,
    );
  }

  @override
  Widget build(BuildContext context) {
    final nodes = state.visibleNodes;
    if (nodes.isEmpty) return const SizedBox.shrink();

    final bounds = _contentBounds(nodes);
    const padding = 10.0;
    final mapScale = math.min(
      (mapWidth - padding * 2) / bounds.width,
      (mapHeight - padding * 2) / bounds.height,
    ).toDouble();
    final drawnWidth = bounds.width * mapScale;
    final drawnHeight = bounds.height * mapScale;
    final offsetX = (mapWidth - drawnWidth) / 2;
    final offsetY = (mapHeight - drawnHeight) / 2;

    void jump(Offset localPosition) {
      camera.centerOn(
        _mapToWorld(
          localPosition,
          bounds,
          mapScale,
          offsetX,
          offsetY,
        ),
      );
    }

    return Tooltip(
      message: 'Мини-карта — перетащи или нажми для перехода',
      waitDuration: const Duration(milliseconds: 500),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (details) => jump(details.localPosition),
        onPanDown: (details) => jump(details.localPosition),
        onPanUpdate: (details) => jump(details.localPosition),
        child: Container(
          width: mapWidth,
          height: mapHeight,
          decoration: BoxDecoration(
            color: const Color(0xF2141519),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF2D3139)),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: CustomPaint(
              size: const Size(mapWidth, mapHeight),
              painter: _MiniMapPainter(
                state: state,
                camera: camera,
                nodes: nodes,
                bounds: bounds,
                mapScale: mapScale,
                offsetX: offsetX,
                offsetY: offsetY,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniMapPainter extends CustomPainter {
  _MiniMapPainter({
    required this.state,
    required this.camera,
    required this.nodes,
    required this.bounds,
    required this.mapScale,
    required this.offsetX,
    required this.offsetY,
  }) : super(repaint: Listenable.merge([state, camera]));

  final BoardState state;
  final BoardCamera camera;
  final List<BoardNode> nodes;
  final Rect bounds;
  final double mapScale;
  final double offsetX;
  final double offsetY;

  Offset _worldToMap(Offset world) {
    return Offset(
      offsetX + (world.dx - bounds.left) * mapScale,
      offsetY + (world.dy - bounds.top) * mapScale,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    for (final node in nodes) {
      final nodeSize = state.nodeSizes[node.id] ?? const Size(180, 64);
      final topLeft = _worldToMap(Offset(node.x, node.y));
      final width =
          (nodeSize.width * mapScale).clamp(3.0, size.width).toDouble();
      final height =
          (nodeSize.height * mapScale).clamp(2.0, size.height).toDouble();
      final definition =
          state.theme.getType(node.type) ?? state.theme.fallbackType;
      final color =
          node.color != null ? Color(node.color!) : definition.color;

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(topLeft.dx, topLeft.dy, width, height),
          const Radius.circular(2.5),
        ),
        Paint()..color = color.withValues(alpha: 0.82),
      );
    }

    final viewport = camera.visibleWorldRect;
    final topLeft = _worldToMap(viewport.topLeft);
    final bottomRight = _worldToMap(viewport.bottomRight);
    final viewportRect = Rect.fromPoints(topLeft, bottomRight);

    canvas.drawRect(
      viewportRect,
      Paint()..color = Colors.white.withValues(alpha: 0.05),
    );
    canvas.drawRect(
      viewportRect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniMapPainter oldDelegate) => true;
}
