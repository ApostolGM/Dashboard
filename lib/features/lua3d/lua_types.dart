import 'dart:math' as math;

class LuaVector3 {
  final double x, y, z;
  const LuaVector3(this.x, this.y, this.z);
  LuaVector3 operator +(LuaVector3 o) => LuaVector3(x + o.x, y + o.y, z + o.z);
  LuaVector3 operator -(LuaVector3 o) => LuaVector3(x - o.x, y - o.y, z - o.z);
  LuaVector3 operator *(double s) => LuaVector3(x * s, y * s, z * s);
  LuaVector3 operator /(double s) => LuaVector3(x / s, y / s, z / s);
  LuaVector3 operator -() => LuaVector3(-x, -y, -z);
  double get length => math.sqrt(x * x + y * y + z * z);
  @override
  String toString() => 'Vector3($x, $y, $z)';
}

class LuaColor3 {
  final double r, g, b; // 0..1
  const LuaColor3(this.r, this.g, this.b);
  const LuaColor3.white() : r = 1, g = 1, b = 1;
  const LuaColor3.black() : r = 0, g = 0, b = 0;
  @override
  String toString() => 'Color3($r, $g, $b)';
}

class LuaCFrame {
  final LuaVector3 position;
  final List<List<double>> rotation; // 3x3
  const LuaCFrame(this.position, this.rotation);

  static final List<List<double>> identity = [
    [1.0, 0.0, 0.0],
    [0.0, 1.0, 0.0],
    [0.0, 0.0, 1.0],
  ];


  factory LuaCFrame.angles(double rx, double ry, double rz) {
    final cx = math.cos(rx), sx = math.sin(rx);
    final cy = math.cos(ry), sy = math.sin(ry);
    final cz = math.cos(rz), sz = math.sin(rz);
    // R = Rz * Ry * Rx (порядок как в Roblox fromEulerAnglesXYZ)
    final r = [
      [cz * cy, cz * sy * sx - sz * cx, cz * sy * cx + sz * sx],
      [sz * cy, sz * sy * sx + cz * cx, sz * sy * cx - cz * sx],
      [-sy, cy * sx, cy * cx],
    ];
    return LuaCFrame(const LuaVector3(0, 0, 0), r);
  }

  LuaCFrame operator *(LuaCFrame o) {
    final r = List<List<double>>.generate(3, (i) =>
      List<double>.generate(3, (j) =>
        rotation[i][0] * o.rotation[0][j] +
        rotation[i][1] * o.rotation[1][j] +
        rotation[i][2] * o.rotation[2][j]));
    final t = LuaVector3(
      rotation[0][0] * o.position.x + rotation[0][1] * o.position.y + rotation[0][2] * o.position.z + position.x,
      rotation[1][0] * o.position.x + rotation[1][1] * o.position.y + rotation[1][2] * o.position.z + position.y,
      rotation[2][0] * o.position.x + rotation[2][1] * o.position.y + rotation[2][2] * o.position.z + position.z,
    );
    return LuaCFrame(t, r);
  }

  LuaVector3 transformVector(LuaVector3 v) => LuaVector3(
    rotation[0][0] * v.x + rotation[0][1] * v.y + rotation[0][2] * v.z,
    rotation[1][0] * v.x + rotation[1][1] * v.y + rotation[1][2] * v.z,
    rotation[2][0] * v.x + rotation[2][1] * v.y + rotation[2][2] * v.z,
  );

  LuaVector3 transformPoint(LuaVector3 p) => transformVector(p) + position;
}

/// Ссылка на Enum-значение: path = "PartType.Ball", "Material.Wood" и т.п.
class LuaEnumRef {
  final String path;
  const LuaEnumRef(this.path);
  @override
  String toString() => 'Enum.$path';
  bool equals(LuaEnumRef o) => path == o.path;
}

/// Специальный sentinel: `Enum` (родитель), `Enum.PartType` (категория).
class LuaEnumRoot { const LuaEnumRoot(); }
class LuaEnumCategory {
  final String name;
  const LuaEnumCategory(this.name);
}

class LuaInstance {
  String type;
  String? name;
  final Map<String, dynamic> props;
  LuaInstance? parent;
  final List<LuaInstance> children;
  // Кэш для Position/CFrame: при установке одного обновляем другое.
  LuaVector3? _position;
  LuaCFrame? _cframe;

  LuaInstance(this.type, {Map<String, dynamic>? initialProps})
      : props = initialProps ?? {},
        children = [];

  LuaVector3? get position {
    if (_position != null) return _position;
    if (_cframe != null) return _cframe!.position;
    return null;
  }

  LuaCFrame? get cframe {
    if (_cframe != null) return _cframe;
    if (_position != null) return LuaCFrame(_position!, LuaCFrame.identity);
    return null;
  }

  void setPosition(LuaVector3 v) {
    _position = v;
    _cframe = LuaCFrame(v, LuaCFrame.identity);
  }

  void setCFrame(LuaCFrame c) {
    _cframe = c;
    _position = c.position;
  }

  void setParent(LuaInstance? p) {
    parent?.children.remove(this);
    parent = p;
    p?.children.add(this);
  }

  List<LuaInstance> getChildren() => List.of(children);

  bool isA(String typeName) {
    if (type == typeName) return true;
    const baseParts = ['Part', 'MeshPart', 'WedgePart', 'CornerWedgePart', 'SpawnLocation'];
    if (typeName == 'BasePart' && baseParts.contains(type)) return true;
    if (typeName == 'PVInstance' && (baseParts.contains(type) || type == 'Model')) return true;
    return false;
  }
}

class LuaWorkspace extends LuaInstance {
  LuaWorkspace() : super('Workspace');
}

/// Обёртка над Lua-таблицей. Для массивов (ipairs) — List.
class LuaTable {
  final List<dynamic> list;
  final Map<String, dynamic> map;
  LuaTable({List<dynamic>? list, Map<String, dynamic>? map})
      : list = list ?? [],
        map = map ?? {};
  void add(dynamic v) => list.add(v);
  dynamic get(dynamic key) {
    if (key is num) { final i = key.toInt(); if (key == i && i >= 1 && i <= list.length) return list[i - 1]; }
    if (key is String) return map[key];
    return null;
  }
  void set(dynamic key, dynamic v) { if (key is num) { final i = key.toInt(); if (key == i && i >= 1) { while (list.length < i) list.add(null); list[i - 1] = v; return; } }
    if (key is int && key >= 1) {
      while (list.length < key) list.add(null);
      list[key - 1] = v;
    } else if (key is String) {
      map[key] = v;
    }
  }
}

/// Значения из Roblox, которые не влияют на 3D-рендер (частицы, свет, звук).
class LuaIgnored {
  final String kind;
  const LuaIgnored(this.kind);
}