import 'package:flutter/material.dart';
import '../../core/board_state.dart';

class EdgesPainter extends CustomPainter {
  final BoardState state;
  final TransformationController tc;
  final Offset origin;

  EdgesPainter({required this.state, required this.tc, required this.origin})
      : super(repaint: Listenable.merge([state, tc]));

  @override
  void paint(Canvas canvas, Size size) {
    final m = tc.value;
    final scale = m.getMaxScaleOnAxis();
    if (scale <= 0) return;
    final t = m.getTranslation();

    Offset toScreen(Offset w) => Offset(
          (w.dx - origin.dx) * scale + t.x,
          (w.dy - origin.dy) * scale + t.y,
        );

    final viewLeft = origin.dx - t.x / scale - 200;
    final viewTop = origin.dy - t.y / scale - 200;
    final viewRight = origin.dx + (size.width - t.x) / scale + 200;
    final viewBottom = origin.dy + (size.height - t.y) / scale + 200;

    final edges = state.visibleEdges;
    for (final edge in edges) {
      final from = state.getNode(edge.from);
      final to = state.getNode(edge.to);
      if (from == null || to == null) continue;
      if (from.id == to.id) continue;

      final fs = state.nodeSizes[from.id] ?? const Size(140, 52);
      final ts = state.nodeSizes[to.id] ?? const Size(140, 52);
      final fCenter = Offset(from.x + fs.width / 2, from.y + fs.height / 2);
      final tCenter = Offset(to.x + ts.width / 2, to.y + ts.height / 2);
      if (fCenter.dx < viewLeft && tCenter.dx < viewLeft) continue;
      if (fCenter.dx > viewRight && tCenter.dx > viewRight) continue;
      if (fCenter.dy < viewTop && tCenter.dy < viewTop) continue;
      if (fCenter.dy > viewBottom && tCenter.dy > viewBottom) continue;

      final fromDef = state.theme.getType(from.type) ?? state.theme.fallbackType;
      final toDef = state.theme.getType(to.type) ?? state.theme.fallbackType;
      final fromColor = from.color != null ? Color(from.color!) : fromDef.color;
      final edgeColor = fromColor.withValues(alpha: 0.72);
      final arrowColor = fromColor.withValues(alpha: 0.95);

      final delta = tCenter - fCenter;
      final dist = delta.distance;
      if (dist < 1) continue;
      final dir = delta / dist;
      final perp = Offset(-dir.dy, dir.dx);

      var start = _boundaryPoint(fCenter, fs, tCenter, fromDef.isCircle);
      var end = _boundaryPoint(tCenter, ts, fCenter, toDef.isCircle);

      final hasReverse = edges.any((e) => e.from == edge.to && e.to == edge.from);
      if (hasReverse) {
        final shift = edge.from.compareTo(edge.to) >= 0 ? 7.0 : -7.0;
        start += perp * shift;
        end += perp * shift;
      }
      start += dir * 3;
      end -= dir * 4;

      Offset c1, c2;
      if (delta.dx.abs() >= delta.dy.abs()) {
        final off = (delta.dx.abs() * 0.5).clamp(30.0, 240.0).toDouble();
        final sign = delta.dx >= 0 ? 1.0 : -1.0;
        c1 = Offset(start.dx + off * sign, start.dy);
        c2 = Offset(end.dx - off * sign, end.dy);
      } else {
        final off = (delta.dy.abs() * 0.5).clamp(30.0, 240.0).toDouble();
        final sign = delta.dy >= 0 ? 1.0 : -1.0;
        c1 = Offset(start.dx, start.dy + off * sign);
        c2 = Offset(end.dx, end.dy - off * sign);
      }

      final sStart = toScreen(start);
      final sEnd = toScreen(end);
      final sC1 = toScreen(c1);
      final sC2 = toScreen(c2);

      final path = Path()
        ..moveTo(sStart.dx, sStart.dy)
        ..cubicTo(sC1.dx, sC1.dy, sC2.dx, sC2.dy, sEnd.dx, sEnd.dy);

      canvas.drawPath(
        path,
        Paint()
          ..color = edgeColor
          ..strokeWidth = 2.2 * scale
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );

      final tangent = sEnd - sC2;
      final tlen = tangent.distance;
      final tdir = tlen < 1e-6 ? dir : tangent / tlen;
      _drawObsidianArrow(canvas, sEnd, tdir, arrowColor, scale);
    }
  }

  Offset _dir(Offset a, Offset b) {
    final d = b - a;
    final len = d.distance;
    return len < 1e-6 ? Offset.zero : d / len;
  }

  Offset _boundaryPoint(Offset center, Size size, Offset toward, bool isCircle) {
    final dir = _dir(center, toward);
    if (dir == Offset.zero) return center;
    if (isCircle) {
      final r = size.shortestSide / 2;
      return center + dir * r;
    }
    final hw = size.width / 2;
    final hh = size.height / 2;
    final tx = dir.dx.abs() > 1e-6 ? hw / dir.dx.abs() : double.infinity;
    final ty = dir.dy.abs() > 1e-6 ? hh / dir.dy.abs() : double.infinity;
    final t = tx < ty ? tx : ty;
    return center + dir * t;
  }

  void _drawObsidianArrow(Canvas canvas, Offset tip, Offset dir, Color color, double scale) {
    final perp = Offset(-dir.dy, dir.dx);
    final len = 12.0 * scale;
    final halfW = 5.5 * scale;
    final notch = 8.0 * scale;
    final p1 = tip;
    final p2 = tip - dir * len + perp * halfW;
    final p3 = tip - dir * notch;
    final p4 = tip - dir * len - perp * halfW;
    final path = Path()
      ..moveTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..lineTo(p3.dx, p3.dy)
      ..lineTo(p4.dx, p4.dy)
      ..close();
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(covariant EdgesPainter old) => true;
}

class GridPainter extends CustomPainter {
  final TransformationController controller;
  final Offset origin;
  GridPainter({required this.controller, required this.origin})
      : super(repaint: controller);

  @override
  void paint(Canvas canvas, Size size) {
    final m = controller.value;
    final scale = m.getMaxScaleOnAxis();
    if (scale <= 0) return;
    final t = m.getTranslation();
    final tx = t.x;
    final ty = t.y;

    final left = origin.dx - tx / scale;
    final top = origin.dy - ty / scale;
    final right = origin.dx + (size.width - tx) / scale;
    final bottom = origin.dy + (size.height - ty) / scale;

    double step = 64.0;
    while (step * scale < 34 && step < 8192) { step *= 2; }
    while (step * scale > 150 && step > 8) { step /= 2; }

    final startX = (left / step).floorToDouble() * step;
    final startY = (top / step).floorToDouble() * step;

    final dotPaint = Paint()..color = const Color(0xFF343844);
    final majorPaint = Paint()..color = const Color(0xFF4A505E);

    final ix0 = (startX / step).round();
    final iy0 = (startY / step).round();

    int ix = ix0;
    for (double wx = startX; wx <= right + step; wx += step, ix++) {
      int iy = iy0;
      for (double wy = startY; wy <= bottom + step; wy += step, iy++) {
        final sx = (wx - origin.dx) * scale + tx;
        final sy = (wy - origin.dy) * scale + ty;
        if (sx < -4 || sx > size.width + 4 || sy < -4 || sy > size.height + 4) { continue; }
        final isMajor = ix % 4 == 0 && iy % 4 == 0;
        canvas.drawCircle(
          Offset(sx, sy),
          isMajor ? 2.0 : 1.3,
          isMajor ? majorPaint : dotPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant GridPainter oldDelegate) => false;
}