import 'dart:math' as math;
import 'lua_ast.dart';
import 'lua_parser.dart';
import 'lua_types.dart';

class LuaError implements Exception {
  final String message;
  const LuaError(this.message);
  @override
  String toString() => 'LuaError: $message';
}

class _ReturnSignal {
  final List<dynamic> values;
  _ReturnSignal(this.values);
}

class _Builtin {
  final String name;
  final dynamic Function(List<dynamic>) call;
  const _Builtin(this.name, this.call);
  @override
  String toString() => 'Builtin($name)';
}

class _LuaFunction {
  final List<String> params;
  final List<Stmt> body;
  final LuaEnv closure;
  _LuaFunction(this.params, this.body, this.closure);
}

class _KV {
  final dynamic key, value;
  const _KV(this.key, this.value);
}

class _IpairsResult {
  final List<_KV> items;
  const _IpairsResult(this.items);
}

// ===== Доп. типы (не входят в lua_types.dart) =====

class LuaVector2 {
  final double x, y;
  const LuaVector2(this.x, this.y);
  LuaVector2 operator +(LuaVector2 o) => LuaVector2(x + o.x, y + o.y);
  LuaVector2 operator -(LuaVector2 o) => LuaVector2(x - o.x, y - o.y);
  LuaVector2 operator *(double s) => LuaVector2(x * s, y * s);
  LuaVector2 operator /(double s) => LuaVector2(x / s, y / s);
  double get length => math.sqrt(x * x + y * y);
  @override
  String toString() => 'Vector2($x, $y)';
  bool equals(LuaVector2 o) => x == o.x && y == o.y;
}

class LuaNumberRange {
  final double min, max;
  const LuaNumberRange(this.min, this.max);
}

class LuaColorSequence {
  final List<LuaColor3> colors;
  const LuaColorSequence(this.colors);
}

class LuaNumberSequence {
  final List<dynamic> keypoints;
  const LuaNumberSequence(this.keypoints);
}

// ===== Env =====

class LuaEnv {
  final Map<String, dynamic> vars = {};
  final LuaEnv? parent;
  LuaEnv({this.parent});

  void declare(String name, dynamic value) => vars[name] = value;

  bool has(String name) => vars.containsKey(name) || (parent?.has(name) ?? false);

  dynamic get(String name) {
    if (vars.containsKey(name)) return vars[name];
    return parent?.get(name);
  }

  void set(String name, dynamic value) {
    if (vars.containsKey(name)) { vars[name] = value; return; }
    if (parent != null && parent!.has(name)) { parent!.set(name, value); return; }
    var root = this;
    while (root.parent != null) root = root.parent!;
    root.vars[name] = value;
  }
}

// ===== Evaluator =====

class LuaEvaluator {
  final LuaWorkspace workspace = LuaWorkspace();
  final List<String> log = [];
  final List<LuaEnv> _stack = [LuaEnv()];
  final math.Random _rng = math.Random();

  LuaEnv get _env => _stack.last;
  void _push() => _stack.add(LuaEnv(parent: _stack.last));
  void _pop() => _stack.removeLast();

  LuaEvaluator() { _installBuiltins(); }

  void run(String source) {
    final program = LuaParser(source).parseProgram();
    for (final s in program) _execStmt(s);
  }

  void runProgram(List<Stmt> program) {
    for (final s in program) _execStmt(s);
  }

  // ===== Statements =====

  void _execStmt(Stmt s) {
    if (s is LocalAssign) {
      final vals = s.values.map(_evalExpr).toList();
      for (int i = 0; i < s.names.length; i++) {
        _env.declare(s.names[i], i < vals.length ? vals[i] : null);
      }
    } else if (s is Assign) {
      _assignTarget(s.target, _evalExpr(s.value));
    } else if (s is ExprStmt) {
      _evalExpr(s.expr);
    } else if (s is ReturnStmt) {
      throw _ReturnSignal(s.values.map(_evalExpr).toList());
    } else if (s is FunctionDecl) {
      final fn = _LuaFunction(s.params, s.body, _env);
      if (s.isLocal) _env.declare(s.name, fn);
      else _env.set(s.name, fn);
    } else if (s is IfStmt) {
      if (_truthy(_evalExpr(s.cond))) {
        _push();
        try { for (final st in s.thenBody) _execStmt(st); } finally { _pop(); }
      } else if (s.elseBody != null) {
        _push();
        try { for (final st in s.elseBody!) _execStmt(st); } finally { _pop(); }
      }
    } else if (s is ForNumStmt) {
      final start = _toNum(_evalExpr(s.start));
      final finish = _toNum(_evalExpr(s.finish));
      final step = s.step != null ? _toNum(_evalExpr(s.step!)) : 1.0;
      if (step == 0) throw const LuaError('for step cannot be 0');
      for (double i = start; step > 0 ? i <= finish : i >= finish; i += step) {
        _push();
        _env.declare(s.varName, i);
        try { for (final st in s.body) _execStmt(st); } finally { _pop(); }
      }
    } else if (s is ForInStmt) {
      final iter = _evalExpr(s.iterator);
      final items = _iterPairs(iter);
      for (final kv in items) {
        _push();
        _env.declare(s.names[0], kv.key);
        if (s.names.length > 1) _env.declare(s.names[1], kv.value);
        try { for (final st in s.body) _execStmt(st); } finally { _pop(); }
      }
    } else if (s is DoStmt) {
      _push();
      try { for (final st in s.body) _execStmt(st); } finally { _pop(); }
    } else {
      throw LuaError('Unsupported stmt: $s');
    }
  }

  void _assignTarget(Expr target, dynamic val) {
    if (target is Ident) {
      _env.set(target.name, val);
    } else if (target is FieldAccess) {
      _setField(_evalExpr(target.object), target.field, val);
    } else if (target is Index) {
      final obj = _evalExpr(target.object);
      final key = _evalExpr(target.index);
      if (obj is LuaTable) obj.set(key, val);
      else if (obj is Map) obj[key] = val;
      else throw LuaError('Cannot index-assign to $obj');
    } else {
      throw LuaError('Cannot assign to $target');
    }
  }

  // ===== Expressions =====

  dynamic _evalExpr(Expr e) {
    if (e is NumLit) return e.value;
    if (e is StrLit) return e.value;
    if (e is BoolLit) return e.value;
    if (e is NilLit) return null;
    if (e is Ident) return _env.get(e.name);
    if (e is TableLit) {
      final list = e.arrayPart.map(_evalExpr).toList();
      final map = <String, dynamic>{};
      e.mapPart.forEach((k, v) => map[k] = _evalExpr(v));
      return LuaTable(list: list, map: map);
    }
    if (e is FieldAccess) return _getField(_evalExpr(e.object), e.field);
    if (e is Index) return _index(_evalExpr(e.object), _evalExpr(e.index));
    if (e is UnOp) {
      final v = _evalExpr(e.operand);
      if (e.op == '-') {
        if (v is num) return -v.toDouble();
        if (v is LuaVector3) return -v;
        if (v is LuaVector2) return LuaVector2(-v.x, -v.y);
        throw LuaError('Cannot negate $v');
      }
      if (e.op == 'not') return !_truthy(v);
      throw LuaError('Unknown unop ${e.op}');
    }
    if (e is BinOp) return _evalBinOp(e);
    if (e is Call) return _evalCall(e);
    throw LuaError('Unknown expr $e');
  }

  dynamic _evalBinOp(BinOp e) {
    if (e.op == 'and') {
      final l = _evalExpr(e.left);
      return _truthy(l) ? _evalExpr(e.right) : l;
    }
    if (e.op == 'or') {
      final l = _evalExpr(e.left);
      return _truthy(l) ? l : _evalExpr(e.right);
    }
    final a = _evalExpr(e.left);
    final b = _evalExpr(e.right);
    switch (e.op) {
      case '+': return _add(a, b);
      case '-': return _sub(a, b);
      case '*': return _mul(a, b);
      case '/': return _div(a, b);
      case '%': return _toNum(a) % _toNum(b);
      case '^': return math.pow(_toNum(a), _toNum(b)).toDouble();
      case '..': return _toStr(a) + _toStr(b);
      case '==': return _eq(a, b);
      case '~=': return !_eq(a, b);
      case '<': return _cmp(a, b) < 0;
      case '<=': return _cmp(a, b) <= 0;
      case '>': return _cmp(a, b) > 0;
      case '>=': return _cmp(a, b) >= 0;
    }
    throw LuaError('Unknown op ${e.op}');
  }

  dynamic _evalCall(Call c) {
    final args = c.args.map(_evalExpr).toList();
    if (c.isMethod) {
      final fa = c.callee as FieldAccess;
      final receiver = _evalExpr(fa.object);
      return _callMethod(receiver, fa.field, args);
    }
    final callee = _evalExpr(c.callee);
    return _invoke(callee, args);
  }

  dynamic _invoke(dynamic fn, List<dynamic> args) {
    if (fn is _Builtin) return fn.call(args);
    if (fn is _LuaFunction) return _callLua(fn, args);
    throw LuaError('Not callable: $fn');
  }

  dynamic _callLua(_LuaFunction fn, List<dynamic> args) {
    _stack.add(LuaEnv(parent: fn.closure));
    try {
      for (int i = 0; i < fn.params.length; i++) {
        _env.declare(fn.params[i], i < args.length ? args[i] : null);
      }
      try {
        for (final s in fn.body) _execStmt(s);
      } on _ReturnSignal catch (r) {
        return r.values.isEmpty ? null : r.values.first;
      }
      return null;
    } finally {
      _stack.removeLast();
    }
  }

  // ===== Field / index access =====

  dynamic _index(dynamic obj, dynamic key) {
    if (obj == null) return null;
    if (obj is LuaTable) return obj.get(key);
    if (obj is Map) return obj[key];
    if (obj is LuaInstance) return obj.props[key];
    if (obj is List) {
      final i = _toNum(key).toInt();
      if (i >= 1 && i <= obj.length) return obj[i - 1];
      return null;
    }
    return null;
  }

  dynamic _getField(dynamic obj, String name) {
    if (obj == null) return null;

    if (obj is LuaInstance) {
      switch (name) {
        case 'Parent': return obj.parent;
        case 'Name': return obj.name ?? obj.type;
        case 'ClassName': return obj.type;
        case 'Position': return obj.position;
        case 'CFrame': return obj.cframe;
        case 'Children': return LuaTable(list: List.of(obj.children));
      }
      return obj.props[name];
    }
    if (obj is LuaTable) return obj.map[name];
    if (obj is Map) return obj[name];
    if (obj is LuaEnumRoot) return LuaEnumCategory(name);
    if (obj is LuaEnumCategory) return LuaEnumRef('${obj.name}.$name');
    if (obj is LuaVector3) {
      switch (name) {
        case 'X': case 'x': return obj.x;
        case 'Y': case 'y': return obj.y;
        case 'Z': case 'z': return obj.z;
        case 'Magnitude': return obj.length;
        case 'Unit': return obj.length > 1e-9 ? obj / obj.length : const LuaVector3(0, 0, 0);
      }
      return null;
    }
    if (obj is LuaVector2) {
      switch (name) {
        case 'X': case 'x': return obj.x;
        case 'Y': case 'y': return obj.y;
        case 'Magnitude': return obj.length;
      }
      return null;
    }
    if (obj is LuaColor3) {
      switch (name) {
        case 'R': case 'r': return obj.r;
        case 'G': case 'g': return obj.g;
        case 'B': case 'b': return obj.b;
      }
      return null;
    }
    if (obj is LuaCFrame) {
      switch (name) {
        case 'Position': case 'p': return obj.position;
        case 'X': case 'x': return obj.position.x;
        case 'Y': case 'y': return obj.position.y;
        case 'Z': case 'z': return obj.position.z;
        case 'LookVector':
          return LuaVector3(-obj.rotation[0][2], -obj.rotation[1][2], -obj.rotation[2][2]);
        case 'RightVector':
          return LuaVector3(obj.rotation[0][0], obj.rotation[1][0], obj.rotation[2][0]);
        case 'UpVector':
          return LuaVector3(obj.rotation[0][1], obj.rotation[1][1], obj.rotation[2][1]);
      }
      return null;
    }
    return null;
  }

  void _setField(dynamic obj, String name, dynamic value) {
    if (obj is LuaInstance) {
      switch (name) {
        case 'Parent':
          obj.setParent(value is LuaInstance ? value : null);
          return;
        case 'Name':
          obj.name = value?.toString();
          return;
        case 'Position':
          if (value is LuaVector3) { obj.setPosition(value); return; }
          throw const LuaError('Position must be Vector3');
        case 'CFrame':
          if (value is LuaCFrame) { obj.setCFrame(value); return; }
          throw const LuaError('CFrame must be CFrame');
      }
      obj.props[name] = value;
      return;
    }
    if (obj is LuaTable) { obj.map[name] = value; return; }
    if (obj is Map) { obj[name] = value; return; }
    throw LuaError('Cannot set field "$name" on $obj');
  }

  // ===== Methods =====

  dynamic _callMethod(dynamic recv, String name, List<dynamic> args) {
    if (recv is LuaInstance) {
      switch (name) {
        case 'IsA': return args.isNotEmpty && recv.isA(args[0].toString());
        case 'Destroy': recv.setParent(null); return null;
        case 'FindFirstChild':
        case 'WaitForChild':
          if (args.isEmpty) return null;
          final n = args[0].toString();
          for (final c in recv.children) {
            if ((c.name ?? c.type) == n) return c;
          }
          return null;
        case 'GetChildren': return LuaTable(list: List.of(recv.children));
        case 'GetDescendants': return LuaTable(list: _descendants(recv));
        case 'Clone': return _cloneInstance(recv);
        case 'MoveTo':
          if (args.isNotEmpty && args[0] is LuaVector3) recv.setPosition(args[0]);
          return null;
        case 'PivotTo':
          if (args.isNotEmpty && args[0] is LuaCFrame) recv.setCFrame(args[0]);
          return null;
        case 'GetPivot': return recv.cframe;
        case 'ClearAllChildren':
          while (recv.children.isNotEmpty) recv.children.first.setParent(null);
          return null;
      }
    }
    if (recv is LuaVector3) {
      switch (name) {
        case 'Lerp':
          if (args.length >= 2 && args[0] is LuaVector3) {
            final t = _toNum(args[1]);
            final o = args[0] as LuaVector3;
            return LuaVector3(
              recv.x + (o.x - recv.x) * t,
              recv.y + (o.y - recv.y) * t,
              recv.z + (o.z - recv.z) * t,
            );
          }
          return recv;
        case 'Dot':
          if (args.isNotEmpty && args[0] is LuaVector3) {
            final o = args[0] as LuaVector3;
            return recv.x * o.x + recv.y * o.y + recv.z * o.z;
          }
          return 0.0;
        case 'Cross':
          if (args.isNotEmpty && args[0] is LuaVector3) {
            return _cross(recv, args[0] as LuaVector3);
          }
          return const LuaVector3(0, 0, 0);
      }
    }
    if (recv is String) {
      switch (name) {
        case 'upper': return recv.toUpperCase();
        case 'lower': return recv.toLowerCase();
        case 'len': return recv.length.toDouble();
        case 'rep': return args.isEmpty ? recv : recv * _toNum(args[0]).toInt();
        case 'sub':
          if (args.length >= 2) {
            var i = _toNum(args[0]).toInt();
            var j = _toNum(args[1]).toInt();
            if (i < 1) i = 1;
            if (j < 0) j = recv.length + j + 1;
            if (j > recv.length) j = recv.length;
            if (i > j) return '';
            return recv.substring(i - 1, j);
          }
          return recv;
        case 'find':
          if (args.isEmpty) return null;
          final idx = recv.indexOf(args[0].toString());
          if (idx < 0) return null;
          return LuaTable(list: [
            (idx + 1).toDouble(),
            (idx + args[0].toString().length).toDouble(),
          ]);
      }
    }
    if (recv is LuaTable) {
      if (name == 'insert') { recv.add(args.isNotEmpty ? args[0] : null); return null; }
      if (name == 'remove') {
        if (args.isEmpty) return null;
        final i = _toNum(args[0]).toInt();
        if (i >= 1 && i <= recv.list.length) return recv.list.removeAt(i - 1);
        return null;
      }
    }
    final f = _getField(recv, name);
    if (f != null) return _invoke(f, args);
    throw LuaError('Unknown method "$name" on $recv');
  }

  // ===== Builtins =====

  void _installBuiltins() {
    _env.declare('workspace', workspace);
    _env.declare('game', {'Workspace': workspace, 'workspace': workspace});
    _env.declare('Enum', const LuaEnumRoot());
    _env.declare('Instance', {'new': _Builtin('Instance.new', _instanceNew)});
    _env.declare('Vector3', {'new': _Builtin('Vector3.new', _vector3New)});
    _env.declare('Vector2', {'new': _Builtin('Vector2.new', _vector2New)});
    _env.declare('Color3', {
      'new': _Builtin('Color3.new', _color3New),
      'fromRGB': _Builtin('Color3.fromRGB', _color3FromRGB),
    });
    _env.declare('CFrame', {
      'new': _Builtin('CFrame.new', _cframeNew),
      'Angles': _Builtin('CFrame.Angles', _cframeAngles),
      'fromEulerAnglesXYZ': _Builtin('CFrame.fromEulerAnglesXYZ', _cframeAngles),
      'fromOrientation': _Builtin('CFrame.fromOrientation', _cframeAngles),
      'lookAt': _Builtin('CFrame.lookAt', _cframeLookAt),
    });
    _env.declare('math', _mathNs());
    _env.declare('NumberRange', {'new': _Builtin('NumberRange.new', (a) => LuaNumberRange(
      a.isNotEmpty ? _toNum(a[0]) : 0, a.length > 1 ? _toNum(a[1]) : 0))});
    _env.declare('ColorSequence', {'new': _Builtin('ColorSequence.new', (a) => const LuaColorSequence([]))});
    _env.declare('NumberSequence', {'new': _Builtin('NumberSequence.new', (a) => const LuaNumberSequence([]))});
    _env.declare('ipairs', _Builtin('ipairs', _ipairs));
    _env.declare('pairs', _Builtin('pairs', _pairs));
    _env.declare('print', _Builtin('print', (args) {
      log.add(args.map(_toStr).join(' '));
      return null;
    }));
    _env.declare('tostring', _Builtin('tostring', (a) => a.isEmpty ? 'nil' : _toStr(a[0])));
    _env.declare('tonumber', _Builtin('tonumber', (a) {
      if (a.isEmpty) return null;
      if (a[0] is num) return (a[0] as num).toDouble();
      return double.tryParse(a[0].toString());
    }));
    _env.declare('type', _Builtin('type', _typeOf));
    _env.declare('table', {
      'insert': _Builtin('table.insert', (a) {
        if (a.length >= 2 && a[0] is LuaTable) (a[0] as LuaTable).add(a[1]);
        return null;
      }),
      'remove': _Builtin('table.remove', (a) {
        if (a.isNotEmpty && a[0] is LuaTable) {
          final t = a[0] as LuaTable;
          if (a.length >= 2) {
            final i = _toNum(a[1]).toInt();
            if (i >= 1 && i <= t.list.length) return t.list.removeAt(i - 1);
          } else if (t.list.isNotEmpty) return t.list.removeLast();
        }
        return null;
      }),
      'concat': _Builtin('table.concat', (a) {
        if (a.isEmpty || a[0] is! LuaTable) return '';
        final sep = a.length > 1 ? a[1].toString() : '';
        return (a[0] as LuaTable).list.map(_toStr).join(sep);
      }),
    });
    _env.declare('string', {
      'upper': _Builtin('string.upper', (a) => a.isEmpty ? '' : a[0].toString().toUpperCase()),
      'lower': _Builtin('string.lower', (a) => a.isEmpty ? '' : a[0].toString().toLowerCase()),
      'len': _Builtin('string.len', (a) => a.isEmpty ? 0.0 : a[0].toString().length.toDouble()),
      'rep': _Builtin('string.rep', (a) => a.length >= 2 ? a[0].toString() * _toNum(a[1]).toInt() : ''),
      'sub': _Builtin('string.sub', (a) {
        if (a.length < 2) return a.isEmpty ? '' : a[0].toString();
        final s = a[0].toString();
        var i = _toNum(a[1]).toInt();
        var j = a.length > 2 ? _toNum(a[2]).toInt() : s.length;
        if (i < 1) i = 1;
        if (j < 0) j = s.length + j + 1;
        if (j > s.length) j = s.length;
        if (i > j) return '';
        return s.substring(i - 1, j);
      }),
    });
  }

  Map<String, dynamic> _mathNs() {
    return {
      'sin': _Builtin('math.sin', (a) => math.sin(_toNum(a[0]))),
      'cos': _Builtin('math.cos', (a) => math.cos(_toNum(a[0]))),
      'tan': _Builtin('math.tan', (a) => math.tan(_toNum(a[0]))),
      'asin': _Builtin('math.asin', (a) => math.asin(_toNum(a[0]))),
      'acos': _Builtin('math.acos', (a) => math.acos(_toNum(a[0]))),
      'atan': _Builtin('math.atan', (a) => math.atan(_toNum(a[0]))),
      'atan2': _Builtin('math.atan2', (a) => math.atan2(_toNum(a[0]), _toNum(a[1]))),
      'sqrt': _Builtin('math.sqrt', (a) => math.sqrt(_toNum(a[0]))),
      'floor': _Builtin('math.floor', (a) => _toNum(a[0]).floorToDouble()),
      'ceil': _Builtin('math.ceil', (a) => _toNum(a[0]).ceilToDouble()),
      'abs': _Builtin('math.abs', (a) => _toNum(a[0]).abs()),
      'min': _Builtin('math.min', (a) => a.map(_toNum).reduce(math.min)),
      'max': _Builtin('math.max', (a) => a.map(_toNum).reduce(math.max)),
      'pow': _Builtin('math.pow', (a) => math.pow(_toNum(a[0]), _toNum(a[1])).toDouble()),
      'exp': _Builtin('math.exp', (a) => math.exp(_toNum(a[0]))),
      'log': _Builtin('math.log', (a) => math.log(_toNum(a[0]))),
      'rad': _Builtin('math.rad', (a) => _toNum(a[0]) * math.pi / 180),
      'deg': _Builtin('math.deg', (a) => _toNum(a[0]) * 180 / math.pi),
      'random': _Builtin('math.random', (a) {
        if (a.isEmpty) return _rng.nextDouble();
        if (a.length == 1) return (_rng.nextInt(_toNum(a[0]).toInt()) + 1).toDouble();
        final lo = _toNum(a[0]).toInt();
        final hi = _toNum(a[1]).toInt();
        return (lo + _rng.nextInt(hi - lo + 1)).toDouble();
      }),
      'pi': math.pi,
      'huge': double.infinity,
    };
  }

  dynamic _instanceNew(List<dynamic> args) {
    final typeName = args.isNotEmpty ? args[0].toString() : 'Part';
    final inst = LuaInstance(typeName);
    if (args.length >= 2 && args[1] is LuaInstance) {
      inst.setParent(args[1] as LuaInstance);
    }
    return inst;
  }

  dynamic _vector3New(List<dynamic> a) => LuaVector3(
    a.length > 0 ? _toNum(a[0]) : 0.0,
    a.length > 1 ? _toNum(a[1]) : 0.0,
    a.length > 2 ? _toNum(a[2]) : 0.0,
  );

  dynamic _vector2New(List<dynamic> a) => LuaVector2(
    a.length > 0 ? _toNum(a[0]) : 0.0,
    a.length > 1 ? _toNum(a[1]) : 0.0,
  );

  dynamic _color3New(List<dynamic> a) => LuaColor3(
    (a.length > 0 ? _toNum(a[0]) : 0.0).clamp(0.0, 1.0),
    (a.length > 1 ? _toNum(a[1]) : 0.0).clamp(0.0, 1.0),
    (a.length > 2 ? _toNum(a[2]) : 0.0).clamp(0.0, 1.0),
  );

  dynamic _color3FromRGB(List<dynamic> a) => LuaColor3(
    ((a.length > 0 ? _toNum(a[0]) : 0.0) / 255).clamp(0.0, 1.0),
    ((a.length > 1 ? _toNum(a[1]) : 0.0) / 255).clamp(0.0, 1.0),
    ((a.length > 2 ? _toNum(a[2]) : 0.0) / 255).clamp(0.0, 1.0),
  );

  dynamic _cframeNew(List<dynamic> a) {
    if (a.isEmpty) return LuaCFrame(const LuaVector3(0, 0, 0), LuaCFrame.identity);
    if (a[0] is LuaVector3) {
      final pos = a[0] as LuaVector3;
      if (a.length >= 2 && a[1] is LuaVector3) return _cframeLookAt([pos, a[1]]);
      return LuaCFrame(pos, LuaCFrame.identity);
    }
    if (a.length >= 3) return LuaCFrame(LuaVector3(_toNum(a[0]), _toNum(a[1]), _toNum(a[2])), LuaCFrame.identity);
    return LuaCFrame(const LuaVector3(0, 0, 0), LuaCFrame.identity);
  }

  dynamic _cframeAngles(List<dynamic> a) => LuaCFrame.angles(
    a.length > 0 ? _toNum(a[0]) : 0.0,
    a.length > 1 ? _toNum(a[1]) : 0.0,
    a.length > 2 ? _toNum(a[2]) : 0.0,
  );

  dynamic _cframeLookAt(List<dynamic> a) {
    if (a.length < 2) return LuaCFrame(const LuaVector3(0, 0, 0), LuaCFrame.identity);
    final from = a[0] is LuaVector3 ? a[0] as LuaVector3 : const LuaVector3(0, 0, 0);
    final to = a[1] is LuaVector3 ? a[1] as LuaVector3 : const LuaVector3(0, 0, 0);
    final diff = to - from;
    final fwd = diff.length < 1e-9 ? const LuaVector3(0, 0, -1) : diff / diff.length;
    var right = _cross(fwd, const LuaVector3(0, 1, 0));
    right = right.length < 1e-9
        ? const LuaVector3(1, 0, 0)
        : right / right.length;
    final up = _cross(right, fwd);
    final rot = [
      [right.x, up.x, -fwd.x],
      [right.y, up.y, -fwd.y],
      [right.z, up.z, -fwd.z],
    ];
    return LuaCFrame(from, rot);
  }

  dynamic _ipairs(List<dynamic> a) {
    if (a.isEmpty) throw const LuaError('ipairs expects 1 argument');
    final t = a[0];
    final items = <_KV>[];
    if (t is LuaTable) {
      for (int i = 0; i < t.list.length; i++) {
        items.add(_KV((i + 1).toDouble(), t.list[i]));
      }
    } else if (t is List) {
      for (int i = 0; i < t.length; i++) {
        items.add(_KV((i + 1).toDouble(), t[i]));
      }
    } else {
      throw LuaError('ipairs expects table, got $t');
    }
    return _IpairsResult(items);
  }

  dynamic _pairs(List<dynamic> a) {
    if (a.isEmpty) throw const LuaError('pairs expects 1 argument');
    final t = a[0];
    final items = <_KV>[];
    if (t is LuaTable) {
      t.map.forEach((k, v) => items.add(_KV(k, v)));
    } else if (t is Map) {
      t.forEach((k, v) => items.add(_KV(k, v)));
    }
    return _IpairsResult(items);
  }

  List<_KV> _iterPairs(dynamic iter) {
    if (iter is _IpairsResult) return iter.items;
    if (iter is LuaTable) {
      return [for (int i = 0; i < iter.list.length; i++) _KV((i + 1).toDouble(), iter.list[i])];
    }
    if (iter is List) {
      return [for (int i = 0; i < iter.length; i++) _KV((i + 1).toDouble(), iter[i])];
    }
    throw LuaError('Cannot iterate over $iter');
  }

  String _typeOf(List<dynamic> a) {
    final v = a.isEmpty ? null : a[0];
    if (v == null) return 'nil';
    if (v is bool) return 'boolean';
    if (v is num) return 'number';
    if (v is String) return 'string';
    if (v is LuaTable) return 'table';
    if (v is _LuaFunction || v is _Builtin) return 'function';
    return 'userdata';
  }

  // ===== Helpers =====

  bool _truthy(dynamic v) => v != null && v != false;

  double _toNum(dynamic v) {
    if (v is num) return v.toDouble();
    if (v is String) {
      final p = double.tryParse(v);
      if (p != null) return p;
    }
    throw LuaError('Expected number, got $v');
  }

  String _toStr(dynamic v) {
    if (v == null) return 'nil';
    if (v is bool) return v ? 'true' : 'false';
    if (v is double) {
      if (v == v.roundToDouble() && v.abs() < 1e15) return v.toInt().toString();
      return v.toString();
    }
    if (v is LuaInstance) return v.name ?? v.type;
    return v.toString();
  }

  dynamic _add(dynamic a, dynamic b) {
    if (a is num && b is num) return a.toDouble() + b.toDouble();
    if (a is LuaVector3 && b is LuaVector3) return a + b;
    if (a is LuaVector3 && b is num) {
      final s = b.toDouble();
      return a + LuaVector3(s, s, s);
    }
    if (a is num && b is LuaVector3) {
      final s = a.toDouble();
      return LuaVector3(s, s, s) + b;
    }
    if (a is LuaVector2 && b is LuaVector2) return a + b;
    throw LuaError('Cannot add $a + $b');
  }

  dynamic _sub(dynamic a, dynamic b) {
    if (a is num && b is num) return a.toDouble() - b.toDouble();
    if (a is LuaVector3 && b is LuaVector3) return a - b;
    if (a is LuaVector3 && b is num) {
      final s = b.toDouble();
      return a - LuaVector3(s, s, s);
    }
    if (a is LuaVector2 && b is LuaVector2) return a - b;
    throw LuaError('Cannot sub $a - $b');
  }

  dynamic _mul(dynamic a, dynamic b) {
    if (a is num && b is num) return a.toDouble() * b.toDouble();
    if (a is LuaVector3 && b is num) return a * b.toDouble();
    if (a is num && b is LuaVector3) return b * a.toDouble();
    if (a is LuaVector2 && b is num) return a * b.toDouble();
    if (a is num && b is LuaVector2) return b * a.toDouble();
    if (a is LuaCFrame && b is LuaCFrame) return a * b;
    throw LuaError('Cannot mul $a * $b');
  }

  dynamic _div(dynamic a, dynamic b) {
    if (a is num && b is num) {
      if (b == 0) return a.toDouble().isNegative ? double.negativeInfinity : double.infinity;
      return a.toDouble() / b.toDouble();
    }
    if (a is LuaVector3 && b is num) return a / b.toDouble();
    if (a is LuaVector2 && b is num) return a / b.toDouble();
    throw LuaError('Cannot div $a / $b');
  }

  bool _eq(dynamic a, dynamic b) {
    if (a == null && b == null) return true;
    if (a == null || b == null) return false;
    if (a is num && b is num) return a.toDouble() == b.toDouble();
    if (a is LuaVector3 && b is LuaVector3) {
      return a.x == b.x && a.y == b.y && a.z == b.z;
    }
    if (a is LuaVector2 && b is LuaVector2) return a.equals(b);
    if (a is LuaColor3 && b is LuaColor3) return a.r == b.r && a.g == b.g && a.b == b.b;
    if (a is LuaEnumRef && b is LuaEnumRef) return a.equals(b);
    if (a is LuaEnumCategory && b is LuaEnumCategory) return a.name == b.name;
    return identical(a, b);
  }

  int _cmp(dynamic a, dynamic b) {
    if (a is num && b is num) return a.toDouble().compareTo(b.toDouble());
    if (a is String && b is String) return a.compareTo(b);
    throw LuaError('Cannot compare $a and $b');
  }

  LuaVector3 _cross(LuaVector3 a, LuaVector3 b) => LuaVector3(
    a.y * b.z - a.z * b.y,
    a.z * b.x - a.x * b.z,
    a.x * b.y - a.y * b.x,
  );

  List<LuaInstance> _descendants(LuaInstance root) {
    final out = <LuaInstance>[];
    void walk(LuaInstance n) {
      for (final c in n.children) {
        out.add(c);
        walk(c);
      }
    }
    walk(root);
    return out;
  }

  LuaInstance _cloneInstance(LuaInstance src) {
    final copy = LuaInstance(src.type);
    copy.name = src.name;
    copy.props.addAll(src.props);
    final p = src.position;
    if (p != null) copy.setPosition(p);
    final c = src.cframe;
    if (c != null) copy.setCFrame(c);
    for (final ch in src.children) {
      final chCopy = _cloneInstance(ch);
      chCopy.setParent(copy);
    }
    return copy;
  }
}

// ===== Convenience =====

class LuaRunResult {
  final bool ok;
  final String? error;
  final LuaWorkspace workspace;
  final List<String> log;
  LuaRunResult({required this.ok, this.error, required this.workspace, required this.log});
}

LuaRunResult executeLua(String source) {
  final ev = LuaEvaluator();
  try {
    ev.run(source);
    return LuaRunResult(ok: true, workspace: ev.workspace, log: ev.log);
  } catch (e) {
    return LuaRunResult(ok: false, error: e.toString(), workspace: ev.workspace, log: ev.log);
  }
}