import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/board_state.dart';
import '../../core/models.dart';

class MiniMap extends StatelessWidget {
  final BoardState state;
  final TransformationController tc;
  final Offset origin;
  final Size viewportSize;
  const MiniMap({
    super.key,
    required this.state,
    required this.tc,
    required this.origin,
    required this.viewportSize,
  });

  void _jumpTo(BuildContext context, Offset local, double minX, double minY, double scale, double ox, double oy) {
    final worldX = minX + (local.dx - ox) / scale;
    final worldY = minY + (local.dy - oy) / scale;
    final viewScale = tc.value.getMaxScaleOnAxis().clamp(0.35, 1.8).toDouble();
    final tx = viewportSize.width / 2 - (worldX - origin.dx) * viewScale;
    final ty = viewportSize.height / 2 - (worldY - origin.dy) * viewScale;
    tc.value = Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(viewScale, viewScale, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    const mapW = 168.0, mapH = 116.0;
    final nodes = state.visibleNodes;
    if (nodes.isEmpty) return const SizedBox.shrink();

    final firstSize = state.nodeSizes[nodes.first.id] ?? const Size(180, 64);
    double minX = nodes.first.x, minY = nodes.first.y;
    double maxX = nodes.first.x + firstSize.width, maxY = nodes.first.y + firstSize.height;

    for (final n in nodes) {
      final s = state.nodeSizes[n.id] ?? const Size(180, 64);
      if (n.x < minX) minX = n.x;
      if (n.y < minY) minY = n.y;
      if (n.x + s.width > maxX) maxX = n.x + s.width;
      if (n.y + s.height > maxY) maxY = n.y + s.height;
    }

    final contentW = (maxX - minX).clamp(1.0, 20000.0);
    final contentH = (maxY - minY).clamp(1.0, 20000.0);
    const pad = 10.0;
    final scale = math.min((mapW - pad * 2) / contentW, (mapH - pad * 2) / contentH);
    final drawW = contentW * scale;
    final drawH = contentH * scale;
    final ox = (mapW - drawW) / 2;
    final oy = (mapH - drawH) / 2;
    final screenSize = viewportSize;

    return Tooltip(
      message: 'Мини-карта — клик для перехода',
      waitDuration: const Duration(milliseconds: 500),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanDown: (d) => _jumpTo(context, d.localPosition, minX, minY, scale, ox, oy),
        onPanUpdate: (d) => _jumpTo(context, d.localPosition, minX, minY, scale, ox, oy),
        child: Container(
          width: mapW, height: mapH,
          decoration: BoxDecoration(
            color: const Color(0xF2141519),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF2D3139)),
            boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 16, offset: Offset(0, 6))],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: CustomPaint(
              size: const Size(mapW, mapH),
              painter: _MiniMapPainter(
                tc: tc, nodes: nodes, nodeSizes: state.nodeSizes, theme: state.theme,
                minX: minX, minY: minY, scale: scale, ox: ox, oy: oy,
                origin: origin,
                mapW: mapW, mapH: mapH, screenSize: screenSize,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniMapPainter extends CustomPainter {
  final TransformationController tc;
  final List<BoardNode> nodes;
  final Map<String, Size> nodeSizes;
  final BoardTheme theme;
  final double minX, minY, scale, ox, oy, mapW, mapH;
  final Offset origin;
  final Size screenSize;

  _MiniMapPainter({
    required this.tc, required this.nodes, required this.nodeSizes, required this.theme,
    required this.minX, required this.minY, required this.scale, required this.ox,
    required this.oy, required this.mapW, required this.mapH,
    required this.origin, required this.screenSize,
  }) : super(repaint: tc);

  @override
  void paint(Canvas canvas, Size size) {
    for (final n in nodes) {
      final s = nodeSizes[n.id] ?? const Size(180, 64);
      final x = ox + (n.x - minX) * scale;
      final y = oy + (n.y - minY) * scale;
      final w = (s.width * scale).clamp(3.0, mapW);
      final h = (s.height * scale).clamp(2.0, mapH);
      final def = theme.getType(n.type) ?? theme.fallbackType;
      final c = n.color != null ? Color(n.color!) : def.color;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), const Radius.circular(2.5)),
        Paint()..color = c.withValues(alpha: 0.82),
      );
    }

    final m = tc.value;
    final viewScale = m.getMaxScaleOnAxis();
    if (viewScale <= 0) return;
    final t = m.getTranslation();
    final vxWorld = origin.dx - t.x / viewScale;
    final vyWorld = origin.dy - t.y / viewScale;
    final vwWorld = screenSize.width / viewScale;
    final vhWorld = screenSize.height / viewScale;

    final vx = ox + (vxWorld - minX) * scale;
    final vy = oy + (vyWorld - minY) * scale;
    final vw = vwWorld * scale;
    final vh = vhWorld * scale;
    final rect = Rect.fromLTWH(vx, vy, vw, vh);

    canvas.drawRect(rect, Paint()..color = Colors.white.withValues(alpha: 0.05));
    canvas.drawRect(rect, Paint()
      ..color = Colors.white.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2);
  }

  @override
  bool shouldRepaint(covariant _MiniMapPainter old) => true;
}