import 'dart:math' as math;
import 'lua_types.dart';

enum PrimitiveShape { box, sphere, cylinder, wedge }

class ScenePrimitive {
  final PrimitiveShape shape;
  final LuaVector3 position;
  final List<List<double>> rotation; // 3x3
  final LuaVector3 size;
  final LuaColor3 color;
  final double transparency; // 0..1
  final String name;
  final String sourceType; // Part / WedgePart / MeshPart / ...

  const ScenePrimitive({
    required this.shape,
    required this.position,
    required this.rotation,
    required this.size,
    required this.color,
    required this.transparency,
    required this.name,
    required this.sourceType,
  });

  /// Радиус описанной сферы — для сортировки по глубине (painter's).
  double get boundingRadius =>
      math.sqrt(size.x * size.x + size.y * size.y + size.z * size.z) / 2;

  /// Центр примитива в мире (Position у Part — это центр, не угол).
  LuaVector3 get center => position;
}

class LuaScene {
  final List<ScenePrimitive> primitives;
  final List<String> skipped; // невизуальные типы, для отладки
  final List<String> warnings; // нулевой размер, нет размера и т.п.

  const LuaScene({
    required this.primitives,
    required this.skipped,
    required this.warnings,
  });

  factory LuaScene.fromWorkspace(LuaWorkspace workspace) {
    final prims = <ScenePrimitive>[];
    final skipped = <String>[];
    final warnings = <String>[];

    void walk(LuaInstance node) {
      for (final child in node.children) {
        _maybeAdd(child, prims, skipped, warnings);
        walk(child);
      }
    }

    walk(workspace);
    return LuaScene(
      primitives: prims,
      skipped: skipped,
      warnings: warnings,
    );
  }

  bool get isEmpty => primitives.isEmpty;
  int get count => primitives.length;
}

/// Типы, которые точно не рендерим.
const _ignoredTypes = {
  'ParticleEmitter', 'PointLight', 'SpotLight', 'SurfaceLight',
  'Script', 'LocalScript', 'ModuleScript',
  'Sound', 'WeldConstraint', 'Weld', 'Motor6D', 'JointInstance',
  'Humanoid', 'Accessory', 'Shirt', 'Pants', 'Decal', 'Texture',
  'Attachment', 'SpecialMesh', 'CharacterMesh',
  'UIListLayout', 'UIGridLayout', 'Frame', 'TextLabel', 'TextButton',
};

/// Контейнеры — пропускаем как примитив, но обходим детей.
const _containerTypes = {'Model', 'Folder', 'Configuration', 'Workspace'};

const _partTypes = {
  'Part', 'MeshPart', 'SpawnLocation', 'WedgePart', 'CornerWedgePart',
};

void _maybeAdd(
  LuaInstance inst,
  List<ScenePrimitive> out,
  List<String> skipped,
  List<String> warnings,
) {
  final type = inst.type;

  if (inst is LuaWorkspace) return;
  if (_containerTypes.contains(type)) return; // дети пройдёт walk()

  if (!_partTypes.contains(type)) {
    if (_ignoredTypes.contains(type)) {
      skipped.add(type);
    } else {
      skipped.add(type); // неизвестный — тоже пропускаем
    }
    return;
  }

  final isWedge = type == 'WedgePart' || type == 'CornerWedgePart';

  // ===== Shape =====
  PrimitiveShape shape;
  if (isWedge) {
    shape = PrimitiveShape.wedge;
  } else {
    final shapeProp = inst.props['Shape'];
    final leaf = _enumLeaf(shapeProp);
    switch (leaf) {
      case 'Ball':
        shape = PrimitiveShape.sphere;
        break;
      case 'Cylinder':
        shape = PrimitiveShape.cylinder;
        break;
      case 'Block':
        shape = PrimitiveShape.box;
        break;
      default:
        shape = PrimitiveShape.box;
    }
  }

  // ===== Position + Rotation =====
  final pos = inst.position ?? const LuaVector3(0, 0, 0);
  final cf = inst.cframe;
  final rotation = cf?.rotation ?? LuaCFrame.identity;

  // ===== Size =====
  final sizeProp = inst.props['Size'];
  final LuaVector3 size;
  if (sizeProp is LuaVector3) {
    size = sizeProp;
  } else {
    size = const LuaVector3(4, 1, 2); // дефолт Roblox Part
  }

  if (size.x.abs() < 1e-6 || size.y.abs() < 1e-6 || size.z.abs() < 1e-6) {
    warnings.add('${inst.name ?? inst.type}: нулевой размер (${size.x}x${size.y}x${size.z}), пропущен');
    return;
  }

  // ===== Color =====
  final colorProp = inst.props['Color'];
  final LuaColor3 color;
  if (colorProp is LuaColor3) {
    color = colorProp;
  } else {
    color = const LuaColor3(0.639, 0.635, 0.647); // серый дефолт Roblox
  }

  // ===== Transparency =====
  final transpProp = inst.props['Transparency'];
  final double transparency;
  if (transpProp is num) {
    transparency = transpProp.toDouble().clamp(0.0, 1.0);
  } else {
    transparency = 0.0;
  }
  if (transparency >= 0.99) return; // полностью прозрачный — не рисуем

  out.add(ScenePrimitive(
    shape: shape,
    position: pos,
    rotation: rotation,
    size: size,
    color: color,
    transparency: transparency,
    name: inst.name ?? inst.type,
    sourceType: type,
  ));
}

String _enumLeaf(dynamic v) {
  if (v is LuaEnumRef) {
    final parts = v.path.split('.');
    return parts.isEmpty ? '' : parts.last;
  }
  return '';
}

({LuaVector3 target, double distance}) computeSceneFrame(LuaScene scene) {
  if (scene.isEmpty) {
    return (target: const LuaVector3(0, 0, 0), distance: 20.0);
  }
  double minX = double.infinity, minY = double.infinity, minZ = double.infinity;
  double maxX = -double.infinity, maxY = -double.infinity, maxZ = -double.infinity;
  for (final p in scene.primitives) {
    final c = p.position;
    final r = p.boundingRadius;
    if (c.x - r < minX) minX = c.x - r;
    if (c.y - r < minY) minY = c.y - r;
    if (c.z - r < minZ) minZ = c.z - r;
    if (c.x + r > maxX) maxX = c.x + r;
    if (c.y + r > maxY) maxY = c.y + r;
    if (c.z + r > maxZ) maxZ = c.z + r;
  }
  final cx = (minX + maxX) / 2;
  final cy = (minY + maxY) / 2;
  final cz = (minZ + maxZ) / 2;
  final dx = maxX - minX, dy = maxY - minY, dz = maxZ - minZ;
  final diag = math.sqrt(dx * dx + dy * dy + dz * dz);
  return (
    target: LuaVector3(cx, cy, cz),
    distance: diag < 1 ? 12.0 : diag * 1.5,
  );
}