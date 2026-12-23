import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'lua_scene.dart';
import 'lua_types.dart';

class Lua3DPainter extends CustomPainter {
  final LuaScene scene;
  final double yaw, pitch, distance, lightIntensity;
  final LuaVector3 target;

  Lua3DPainter({
    required this.scene,
    required this.yaw,
    required this.pitch,
    required this.distance,
    required this.lightIntensity,
    required this.target,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (scene.isEmpty) {
      final tp = TextPainter(
        text: const TextSpan(
          text: 'Сцена пуста',
          style: TextStyle(color: Color(0xFF6B7280), fontSize: 14),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset((size.width - tp.width) / 2, (size.height - tp.height) / 2));
      return;
    }

    final proj = _Projector(
      focal: size.height * 0.9,
      yaw: yaw, pitch: pitch, distance: distance,
      tx: target.x, ty: target.y, tz: target.z,
    );

    final items = <({ScenePrimitive p, double depth})>[
      for (final p in scene.primitives) (p: p, depth: proj.toView(p.center).z),
    ];
    items.sort((a, b) => b.depth.compareTo(a.depth));

    for (final item in items) {
      _drawPrimitive(canvas, size, proj, item.p, lightIntensity);
    }
  }

  @override
  bool shouldRepaint(covariant Lua3DPainter old) => true;
}

void _drawPrimitive(Canvas canvas, Size size, _Projector proj, ScenePrimitive p, double light) {
  switch (p.shape) {
    case PrimitiveShape.box:
      _drawBox(canvas, size, proj, p, light);
      break;
    case PrimitiveShape.wedge:
      _drawWedge(canvas, size, proj, p, light);
      break;
    case PrimitiveShape.sphere:
      _drawSphere(canvas, size, proj, p);
      break;
    case PrimitiveShape.cylinder:
      // MVP: цилиндр рисуем как box (визуально приемлемо)
      _drawBox(canvas, size, proj, p, light);
      break;
  }
}

class _Face {
  final List<int> indices;
  final LuaVector3 normal; // local-space нормаль
  const _Face(this.indices, this.normal);
}

void _drawBox(Canvas canvas, Size size, _Projector proj, ScenePrimitive p, double light) {
  final w = p.size.x / 2, h = p.size.y / 2, d = p.size.z / 2;
  final verts = [
    LuaVector3(-w, -h, -d), LuaVector3(w, -h, -d),
    LuaVector3(w, h, -d), LuaVector3(-w, h, -d),
    LuaVector3(-w, -h, d), LuaVector3(w, -h, d),
    LuaVector3(w, h, d), LuaVector3(-w, h, d),
  ];
  final faces = [
    _Face([0, 1, 2, 3], const LuaVector3(0, 0, -1)),
    _Face([5, 4, 7, 6], const LuaVector3(0, 0, 1)),
    _Face([4, 0, 3, 7], const LuaVector3(-1, 0, 0)),
    _Face([1, 5, 6, 2], const LuaVector3(1, 0, 0)),
    _Face([4, 5, 1, 0], const LuaVector3(0, -1, 0)),
    _Face([3, 2, 6, 7], const LuaVector3(0, 1, 0)),
  ];
  _drawFaces(canvas, size, proj, p, verts, faces, light);
}

void _drawWedge(Canvas canvas, Size size, _Projector proj, ScenePrimitive p, double light) {
  final w = p.size.x / 2, h = p.size.y / 2, d = p.size.z / 2;
  final verts = [
    LuaVector3(-w, -h, -d), LuaVector3(w, -h, -d),
    LuaVector3(-w, -h, d), LuaVector3(w, -h, d),
    LuaVector3(-w, h, -d), LuaVector3(w, h, -d),
  ];
  final nLen = math.sqrt(p.size.y * p.size.y + p.size.z * p.size.z);
  final sloped = LuaVector3(0, p.size.z / nLen, p.size.y / nLen);
  final faces = [
    _Face([0, 1, 3, 2], const LuaVector3(0, -1, 0)),
    _Face([0, 4, 5, 1], const LuaVector3(0, 0, -1)),
    _Face([5, 4, 2, 3], sloped),
    _Face([0, 2, 4], const LuaVector3(-1, 0, 0)),
    _Face([1, 5, 3], const LuaVector3(1, 0, 0)),
  ];
  _drawFaces(canvas, size, proj, p, verts, faces, light);
}

void _drawFaces(
  Canvas canvas, Size size, _Projector proj, ScenePrimitive p,
  List<LuaVector3> localVerts, List<_Face> faces, double light,
) {
  final worldVerts = [for (final v in localVerts) _localToWorld(v, p.position, p.rotation)];

  for (final face in faces) {
    final wNorm = _rotate(p.rotation, face.normal);
    final vNorm = proj.viewNormal(wNorm);
    if (vNorm.z > 0) continue;

    final pts = <Offset>[];
    bool ok = true;
    for (final idx in face.indices) {
      final pt = proj.project(worldVerts[idx], size);
      if (pt == null) { ok = false; break; }
      pts.add(pt);
    }
    if (!ok || pts.length < 3) continue;

    final b = _brightness(wNorm, light);
    final color = _shade(p.color, b, 1.0 - p.transparency);

    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (int i = 1; i < pts.length; i++) path.lineTo(pts[i].dx, pts[i].dy);
    path.close();
    canvas.drawPath(path, Paint()..color = color);
    canvas.drawPath(path, Paint()
      ..color = Colors.black.withValues(alpha: 0.15)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.5);
  }
}

void _drawSphere(Canvas canvas, Size size, _Projector proj, ScenePrimitive p) {
  final vCenter = proj.toView(p.position);
  if (vCenter.z <= 0.1) return;
  final sCenter = Offset(
    size.width / 2 + proj.focal * vCenter.x / vCenter.z,
    size.height / 2 - proj.focal * vCenter.y / vCenter.z,
  );
  final r = math.max(p.size.x, math.max(p.size.y, p.size.z)) / 2;
  final sr = proj.focal * r / vCenter.z;
  if (sr < 0.5) return;

  final base = _shade(p.color, 0.85, 1.0 - p.transparency);
  final hi = _shade(p.color, 1.15, 1.0 - p.transparency);
  final paint = Paint()
    ..shader = RadialGradient(
      center: const Alignment(-0.3, -0.35),
      colors: [hi, base],
      stops: const [0.0, 1.0],
    ).createShader(Rect.fromCircle(center: sCenter, radius: sr));
  canvas.drawCircle(sCenter, sr, paint);
}

class _Projector {
  final double focal, yaw, pitch, distance, tx, ty, tz;
  _Projector({
    required this.focal, required this.yaw, required this.pitch,
    required this.distance, required this.tx, required this.ty, required this.tz,
  });

  LuaVector3 toView(LuaVector3 p) {
    final x0 = p.x - tx, y0 = p.y - ty, z0 = p.z - tz;
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final x1 = x0 * cy - z0 * sy;
    final z1 = x0 * sy + z0 * cy;
    final cp = math.cos(pitch), sp = math.sin(pitch);
    final y2 = y0 * cp + z1 * sp;
    final z2 = -y0 * sp + z1 * cp;
    return LuaVector3(x1, y2, z2 + distance);
  }

  LuaVector3 viewNormal(LuaVector3 n) {
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final x1 = n.x * cy - n.z * sy;
    final z1 = n.x * sy + n.z * cy;
    final cp = math.cos(pitch), sp = math.sin(pitch);
    final y2 = n.y * cp + z1 * sp;
    final z2 = -n.y * sp + z1 * cp;
    return LuaVector3(x1, y2, z2);
  }

  Offset? project(LuaVector3 p, Size size) {
    final v = toView(p);
    if (v.z <= 0.1) return null;
    return Offset(
      size.width / 2 + focal * v.x / v.z,
      size.height / 2 - focal * v.y / v.z,
    );
  }
}

LuaVector3 _localToWorld(LuaVector3 l, LuaVector3 pos, List<List<double>> r) =>
    LuaVector3(
      r[0][0] * l.x + r[0][1] * l.y + r[0][2] * l.z + pos.x,
      r[1][0] * l.x + r[1][1] * l.y + r[1][2] * l.z + pos.y,
      r[2][0] * l.x + r[2][1] * l.y + r[2][2] * l.z + pos.z,
    );

LuaVector3 _rotate(List<List<double>> r, LuaVector3 v) => LuaVector3(
      r[0][0] * v.x + r[0][1] * v.y + r[0][2] * v.z,
      r[1][0] * v.x + r[1][1] * v.y + r[1][2] * v.z,
      r[2][0] * v.x + r[2][1] * v.y + r[2][2] * v.z,
    );

double _brightness(LuaVector3 n, double light) {
  final dot = n.x * -0.4 + n.y * 0.8 + n.z * 0.3;
  final lambert = dot < 0 ? 0.0 : dot;
  return (0.45 + 0.55 * lambert * light).clamp(0.0, 1.6);
}

Color _shade(LuaColor3 c, double b, double alpha) {
  int ch(double v) => (v * 255 * b).round().clamp(0, 255);
  return Color.fromRGBO(ch(c.r), ch(c.g), ch(c.b), alpha.clamp(0.0, 1.0));
}