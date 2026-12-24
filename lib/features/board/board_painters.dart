import 'package:flutter/material.dart';

import '../../core/board_state.dart';
import 'board_camera.dart';

class EdgesPainter extends CustomPainter {
  EdgesPainter({
    required this.state,
    required this.camera,
  }) : super(repaint: Listenable.merge([state, camera]));

  final BoardState state;
  final BoardCamera camera;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = camera.scale;
    if (scale <= 0) return;

    final visible = camera.visibleWorldRect.inflate(200 / scale);
    final edges = state.visibleEdges;

    for (final edge in edges) {
      final from = state.getNode(edge.from);
      final to = state.getNode(edge.to);
      if (from == null || to == null || from.id == to.id) continue;

      final fromSize = state.nodeSizes[from.id] ?? const Size(180, 64);
      final toSize = state.nodeSizes[to.id] ?? const Size(180, 64);
      final fromCenter = Offset(
        from.x + fromSize.width / 2,
        from.y + fromSize.height / 2,
      );
      final toCenter = Offset(
        to.x + toSize.width / 2,
        to.y + toSize.height / 2,
      );

      if (!visible.contains(fromCenter) && !visible.contains(toCenter)) {
        final edgeBounds = Rect.fromPoints(fromCenter, toCenter);
        if (!edgeBounds.overlaps(visible)) continue;
      }

      final fromDef = state.theme.getType(from.type) ?? state.theme.fallbackType;
      final toDef = state.theme.getType(to.type) ?? state.theme.fallbackType;
      final fromColor = from.color != null ? Color(from.color!) : fromDef.color;
      final edgeColor = fromColor.withValues(alpha: 0.72);
      final arrowColor = fromColor.withValues(alpha: 0.95);

      final delta = toCenter - fromCenter;
      final distance = delta.distance;
      if (distance < 1) continue;
      final direction = delta / distance;
      final perpendicular = Offset(-direction.dy, direction.dx);

      var start = _boundaryPoint(fromCenter, fromSize, toCenter, fromDef.isCircle);
      var end = _boundaryPoint(toCenter, toSize, fromCenter, toDef.isCircle);

      final hasReverse = edges.any(
        (candidate) =>
            candidate.from == edge.to && candidate.to == edge.from,
      );
      if (hasReverse) {
        final shift = edge.from.compareTo(edge.to) >= 0 ? 7.0 : -7.0;
        start += perpendicular * shift;
        end += perpendicular * shift;
      }
      start += direction * 3;
      end -= direction * 4;

      late final Offset control1;
      late final Offset control2;
      if (delta.dx.abs() >= delta.dy.abs()) {
        final offset = (delta.dx.abs() * 0.5).clamp(30.0, 240.0).toDouble();
        final sign = delta.dx >= 0 ? 1.0 : -1.0;
        control1 = Offset(start.dx + offset * sign, start.dy);
        control2 = Offset(end.dx - offset * sign, end.dy);
      } else {
        final offset = (delta.dy.abs() * 0.5).clamp(30.0, 240.0).toDouble();
        final sign = delta.dy >= 0 ? 1.0 : -1.0;
        control1 = Offset(start.dx, start.dy + offset * sign);
        control2 = Offset(end.dx, end.dy - offset * sign);
      }

      final screenStart = camera.worldToScreen(start);
      final screenEnd = camera.worldToScreen(end);
      final screenControl1 = camera.worldToScreen(control1);
      final screenControl2 = camera.worldToScreen(control2);

      final path = Path()
        ..moveTo(screenStart.dx, screenStart.dy)
        ..cubicTo(
          screenControl1.dx,
          screenControl1.dy,
          screenControl2.dx,
          screenControl2.dy,
          screenEnd.dx,
          screenEnd.dy,
        );

      canvas.drawPath(
        path,
        Paint()
          ..color = edgeColor
          ..strokeWidth = 2.2 * scale
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );

      final tangent = screenEnd - screenControl2;
      final length = tangent.distance;
      final tangentDirection = length < 1e-6 ? direction : tangent / length;
      _drawArrow(canvas, screenEnd, tangentDirection, arrowColor, scale);
    }
  }

  Offset _direction(Offset a, Offset b) {
    final delta = b - a;
    final length = delta.distance;
    return length < 1e-6 ? Offset.zero : delta / length;
  }

  Offset _boundaryPoint(
    Offset center,
    Size size,
    Offset toward,
    bool isCircle,
  ) {
    final direction = _direction(center, toward);
    if (direction == Offset.zero) return center;
    if (isCircle) return center + direction * (size.shortestSide / 2);

    final halfWidth = size.width / 2;
    final halfHeight = size.height / 2;
    final tx = direction.dx.abs() > 1e-6
        ? halfWidth / direction.dx.abs()
        : double.infinity;
    final ty = direction.dy.abs() > 1e-6
        ? halfHeight / direction.dy.abs()
        : double.infinity;
    return center + direction * (tx < ty ? tx : ty);
  }

  void _drawArrow(
    Canvas canvas,
    Offset tip,
    Offset direction,
    Color color,
    double scale,
  ) {
    final perpendicular = Offset(-direction.dy, direction.dx);
    final length = 12.0 * scale;
    final halfWidth = 5.5 * scale;
    final notch = 8.0 * scale;
    final path = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(
        tip.dx - direction.dx * length + perpendicular.dx * halfWidth,
        tip.dy - direction.dy * length + perpendicular.dy * halfWidth,
      )
      ..lineTo(
        tip.dx - direction.dx * notch,
        tip.dy - direction.dy * notch,
      )
      ..lineTo(
        tip.dx - direction.dx * length - perpendicular.dx * halfWidth,
        tip.dy - direction.dy * length - perpendicular.dy * halfWidth,
      )
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant EdgesPainter oldDelegate) => true;
}

class GridPainter extends CustomPainter {
  GridPainter({required this.camera}) : super(repaint: camera);

  final BoardCamera camera;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = camera.scale;
    if (scale <= 0) return;

    final visible = camera.visibleWorldRect;
    double step = 64;
    while (step * scale < 34 && step < 8192) {
      step *= 2;
    }
    while (step * scale > 150 && step > 8) {
      step /= 2;
    }

    final startX = (visible.left / step).floorToDouble() * step;
    final startY = (visible.top / step).floorToDouble() * step;
    final dotPaint = Paint()..color = const Color(0xFF343844);
    final majorPaint = Paint()..color = const Color(0xFF4A505E);

    var row = (startY / step).round();
    for (double worldY = startY;
        worldY <= visible.bottom + step;
        worldY += step, row++) {
      var column = (startX / step).round();
      for (double worldX = startX;
          worldX <= visible.right + step;
          worldX += step, column++) {
        final screen = camera.worldToScreen(Offset(worldX, worldY));
        if (screen.dx < -4 ||
            screen.dx > size.width + 4 ||
            screen.dy < -4 ||
            screen.dy > size.height + 4) {
          continue;
        }
        final major = column % 4 == 0 && row % 4 == 0;
        canvas.drawCircle(
          screen,
          major ? 2.0 : 1.3,
          major ? majorPaint : dotPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant GridPainter oldDelegate) => false;
}
