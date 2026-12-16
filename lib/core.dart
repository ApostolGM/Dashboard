import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'sync_server.dart';

// ============ ТЕМЫ ============

class NodeTypeDef {
  final String key;
  final String label;
  final Color color;
  final bool isCircle;
  final bool isRoot;
  const NodeTypeDef({
    required this.key, required this.label, required this.color,
    this.isCircle = false, this.isRoot = false,
  });
}

class BoardTheme {
  final String id;
  final String name;
  final List<NodeTypeDef> types;
  const BoardTheme({required this.id, required this.name, required this.types});

  NodeTypeDef? getType(String key) {
    for (final t in types) if (t.key == key) return t;
    return null;
  }

  NodeTypeDef get fallbackType => types.last;
}

const defaultTheme = BoardTheme(
  id: 'default', name: 'Обычная',
  types: [
    NodeTypeDef(key: 'root', label: 'Автор', color: Color(0xFFffd700), isCircle: true, isRoot: true),
    NodeTypeDef(key: 'idea', label: 'Идея', color: Color(0xFF4a90e2)),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFF4caf50)),
  ],
);

const developerTheme = BoardTheme(
  id: 'developer', name: 'Разработчик',
  types: [
    NodeTypeDef(key: 'object', label: 'Объект', color: Color(0xFFffd700), isRoot: true),
    NodeTypeDef(key: 'function', label: 'Функция', color: Color(0xFF4a90e2)),
    NodeTypeDef(key: 'mechanic', label: 'Механика', color: Color(0xFF4caf50)),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFFff8c00)),
  ],
);

const designerTheme = BoardTheme(
  id: 'designer', name: 'Дизайнер',
  types: [
    NodeTypeDef(key: 'object', label: 'Объект', color: Color(0xFFffd700), isRoot: true),
    NodeTypeDef(key: 'function', label: 'Функция', color: Color(0xFF4a90e2)),
    NodeTypeDef(key: 'mechanic', label: 'Механика', color: Color(0xFF4caf50)),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFFff8c00)),
  ],
);

const studyTheme = BoardTheme(
  id: 'study', name: 'Учёба',
  types: [
    NodeTypeDef(key: 'object', label: 'Тема', color: Color(0xFFffd700), isRoot: true),
    NodeTypeDef(key: 'function', label: 'Глава', color: Color(0xFF4a90e2)),
    NodeTypeDef(key: 'mechanic', label: 'Понятие', color: Color(0xFF4caf50)),
    NodeTypeDef(key: 'task', label: 'Задание', color: Color(0xFFff8c00)),
  ],
);

const projectTheme = BoardTheme(
  id: 'project', name: 'Проект',
  types: [
    NodeTypeDef(key: 'object', label: 'Цель', color: Color(0xFFffd700), isRoot: true),
    NodeTypeDef(key: 'function', label: 'Этап', color: Color(0xFF4a90e2)),
    NodeTypeDef(key: 'mechanic', label: 'Ресурс', color: Color(0xFF4caf50)),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFFff8c00)),
  ],
);

const allThemes = [defaultTheme, developerTheme, designerTheme, studyTheme, projectTheme];

// ============ МОДЕЛИ ============

class BoardNode {
  final String id;
  double x, y;
  String text;
  String type;
  int updatedAt;
  bool deleted;
  BoardNode({
    required this.id, required this.x, required this.y,
    required this.text, required this.type,
    required this.updatedAt, this.deleted = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id, 'x': x, 'y': y, 'text': text, 'type': type,
    'updatedAt': updatedAt, 'deleted': deleted,
  };

  factory BoardNode.fromJson(Map<String, dynamic> j) => BoardNode(
    id: j['id'].toString(),
    x: (j['x'] as num?)?.toDouble() ?? 0,
    y: (j['y'] as num?)?.toDouble() ?? 0,
    text: (j['text'] ?? '').toString(),
    type: (j['type'] ?? 'task').toString(),
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
    deleted: (j['deleted'] ?? false) as bool,
  );
}

class BoardEdge {
  final String id;
  final String from, to;
  int updatedAt;
  bool deleted;
  BoardEdge({
    required this.id, required this.from, required this.to,
    required this.updatedAt, this.deleted = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id, 'from': from, 'to': to,
    'updatedAt': updatedAt, 'deleted': deleted,
  };

  factory BoardEdge.fromJson(Map<String, dynamic> j) => BoardEdge(
    id: j['id'].toString(),
    from: j['from'].toString(),
    to: j['to'].toString(),
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
    deleted: (j['deleted'] ?? false) as bool,
  );
}

// ============ СОСТОЯНИЕ ============

class BoardState extends ChangeNotifier {
  List<BoardNode> nodes = [];
  List<BoardEdge> edges = [];
  BoardTheme theme = defaultTheme;

  double scale = 1.0;
  Offset pan = Offset.zero;

  String syncUrl = '';
  String syncToken = '';
  String localToken = '';

  bool linkMode = false;
  String? selectedForLink;

  final Map<String, Size> nodeSizes = {};

  LocalSyncServer? _server;
  LocalSyncServer? get server => _server;
  bool get serverRunning => _server?.isRunning ?? false;

  bool _loaded = false;
  bool get loaded => _loaded;

  Future<File> _boardFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/board.json');
  }

  Future<File> _settingsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/settings.json');
  }

  Future<Directory> _backupDir() async {
    final dir = await getApplicationDocumentsDirectory();
    return Directory('${dir.path}/backups');
  }

  Future<Directory> getDataDir() => getApplicationDocumentsDirectory();

  Future<void> load() async {
    try {
      final f = await _boardFile();
      if (await f.exists()) {
        final data = jsonDecode(await f.readAsString());
        applyJson(data as Map<String, dynamic>);
      }
      final sf = await _settingsFile();
      if (await sf.exists()) {
        final s = jsonDecode(await sf.readAsString()) as Map<String, dynamic>;
        syncUrl = (s['url'] ?? '').toString();
        syncToken = (s['token'] ?? '').toString();
        localToken = (s['localToken'] ?? '').toString();
        final tid = (s['theme'] ?? 'default').toString();
        theme = allThemes.firstWhere((t) => t.id == tid, orElse: () => defaultTheme);
      }
      if (localToken.isEmpty) {
        localToken = _generateToken();
      }
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        final bf = await _boardFile();
        final bd = await _backupDir();
        _server = LocalSyncServer(
          token: localToken,
          boardFile: bf,
          backupDir: bd,
        );
        try {
          await _server!.start();
        } catch (e) {
          debugPrint('Server start failed: $e');
        }
        if (syncUrl.isEmpty) {
          syncUrl = 'http://127.0.0.1:8765';
          syncToken = localToken;
        }
      }
    } catch (e) {
      debugPrint('load error: $e');
    }
    _loaded = true;
    await save();
    notifyListeners();
  }

  String _generateToken() {
    final r = Random.secure();
    final bytes = List<int>.generate(24, (_) => r.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  Future<String> getLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4, includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback) return addr.address;
        }
      }
    } catch (_) {}
    return '127.0.0.1';
  }

  void applyJson(Map<String, dynamic> data) {
    nodes = ((data['nodes'] ?? []) as List)
        .map((e) => BoardNode.fromJson(e as Map<String, dynamic>)).toList();
    edges = ((data['edges'] ?? []) as List)
        .map((e) => BoardEdge.fromJson(e as Map<String, dynamic>)).toList();
  }

  void refresh() => notifyListeners();

  Future<void> save() async {
    try {
      final f = await _boardFile();
      await f.writeAsString(jsonEncode({
        'nodes': nodes.map((n) => n.toJson()).toList(),
        'edges': edges.map((e) => e.toJson()).toList(),
      }));
      final sf = await _settingsFile();
      await sf.writeAsString(jsonEncode({
        'url': syncUrl,
        'token': syncToken,
        'localToken': localToken,
        'theme': theme.id,
      }));
    } catch (e) {
      debugPrint('save error: $e');
    }
  }

  List<BoardNode> get activeNodes => nodes.where((n) => !n.deleted).toList();
  List<BoardEdge> get activeEdges => edges.where((e) => !e.deleted).toList();

  BoardNode? getNode(String id) {
    for (final n in nodes) {
      if (n.id == id && !n.deleted) return n;
    }
    return null;
  }

  int _now() => DateTime.now().millisecondsSinceEpoch;

  void addNode(String type, double x, double y) {
    final id = 'n${_now()}';
    final label = theme.getType(type)?.label ?? 'Новый';
    nodes.add(BoardNode(
      id: id, x: x, y: y, text: label, type: type, updatedAt: _now(),
    ));
    save();
    notifyListeners();
  }

  void editNodeText(String id, String text) {
    final n = getNode(id);
    if (n == null) return;
    n.text = text;
    n.updatedAt = _now();
    save();
    notifyListeners();
  }

  void deleteNode(String id) {
    final n = getNode(id);
    if (n == null) return;
    n.deleted = true;
    n.updatedAt = _now();
    for (final e in edges) {
      if (!e.deleted && (e.from == id || e.to == id)) {
        e.deleted = true;
        e.updatedAt = _now();
      }
    }
    save();
    notifyListeners();
  }

  void toggleLinkMode() {
    linkMode = !linkMode;
    selectedForLink = null;
    notifyListeners();
  }

  void selectForLink(String id) {
    if (selectedForLink == null) {
      selectedForLink = id;
      notifyListeners();
      return;
    }
    if (selectedForLink == id) {
      selectedForLink = null;
      notifyListeners();
      return;
    }
    final from = selectedForLink!;
    final to = id;
    final exists = edges.any((e) =>
        !e.deleted && ((e.from == from && e.to == to) || (e.from == to && e.to == from)));
    if (!exists) {
      edges.add(BoardEdge(
        id: 'e${_now()}', from: from, to: to, updatedAt: _now(),
      ));
      save();
    }
    selectedForLink = null;
    linkMode = false;
    notifyListeners();
  }

  void setTheme(BoardTheme t) {
    theme = t;
    save();
    notifyListeners();
  }

  void setSync(String url, String token) {
    syncUrl = url.trim();
    syncToken = token.trim();
    save();
    notifyListeners();
  }

  // ============ SYNC ============

  void mergeFrom(Map<String, dynamic> remote) {
    final rNodes = ((remote['nodes'] ?? []) as List)
        .map((e) => BoardNode.fromJson(e as Map<String, dynamic>));
    final rEdges = ((remote['edges'] ?? []) as List)
        .map((e) => BoardEdge.fromJson(e as Map<String, dynamic>));

    final nmap = {for (final n in nodes) n.id: n};
    for (final rn in rNodes) {
      final mine = nmap[rn.id];
      if (mine == null || rn.updatedAt > mine.updatedAt) {
        nmap[rn.id] = rn;
      }
    }
    nodes = nmap.values.toList();

    final emap = {for (final e in edges) e.id: e};
    for (final re in rEdges) {
      final mine = emap[re.id];
      if (mine == null || re.updatedAt > mine.updatedAt) {
        emap[re.id] = re;
      }
    }
    edges = emap.values.toList();
    notifyListeners();
  }

  Future<String> syncNow(
      Future<Map<String, dynamic>> Function(String, String) pull,
      Future<void> Function(String, String, Map<String, dynamic>) push) async {
    if (syncUrl.isEmpty || syncToken.isEmpty) return 'Не настроен адрес/токен';
    try {
      final remote = await pull(syncUrl, syncToken);
      mergeFrom(remote);
      final payload = {
        'nodes': nodes.map((n) => n.toJson()).toList(),
        'edges': edges.map((e) => e.toJson()).toList(),
      };
      await push(syncUrl, syncToken, payload);
      await save();
      final activeN = activeNodes.length;
      final activeE = activeEdges.length;
      notifyListeners();
      return 'OK: $activeN узлов, $activeE связей';
    } catch (e) {
      return 'Ошибка: $e';
    }
  }
}

// ============ PAINTER ============

class EdgesPainter extends CustomPainter {
  final BoardState state;
  EdgesPainter({required this.state});

  @override
  void paint(Canvas canvas, Size size) {
    for (final edge in state.activeEdges) {
      final from = state.getNode(edge.from);
      final to = state.getNode(edge.to);
      if (from == null || to == null) continue;
      if (from.id == to.id) continue;

      final fromSize = state.nodeSizes[from.id] ?? const Size(110, 44);
      final toSize = state.nodeSizes[to.id] ?? const Size(110, 44);
      final fromDef = state.theme.getType(from.type) ?? state.theme.fallbackType;
      final toDef = state.theme.getType(to.type) ?? state.theme.fallbackType;

      final fromCenter = Offset(from.x + fromSize.width / 2, from.y + fromSize.height / 2);
      final toCenter = Offset(to.x + toSize.width / 2, to.y + toSize.height / 2);

      final start = _boundaryPoint(fromCenter, fromSize, toCenter, fromDef.isCircle) + _dir(fromCenter, toCenter) * 2;
      final end = _boundaryPoint(toCenter, toSize, fromCenter, toDef.isCircle) - _dir(toCenter, fromCenter) * 2;

      final mid = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
      final dir = end - start;
      final len = dir.distance;
      if (len < 1) continue;
      final perp = Offset(-dir.dy / len, dir.dx / len);

      final hasReverse = state.activeEdges.any((e) =>
          e.from == edge.to && e.to == edge.from);
      final double sign = hasReverse
          ? (edge.from.compareTo(edge.to) >= 0 ? 1.0 : -1.0)
          : 1.0;
      final curveOffset = (len * 0.2).clamp(24.0, 180.0).toDouble();
      final control = mid + perp * curveOffset * sign;

      final color = fromDef.color;

      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);

      canvas.drawPath(path, Paint()
        ..color = color
        ..strokeWidth = 3
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round);

      _drawArrowhead(canvas, end, control, color);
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

  void _drawArrowhead(Canvas canvas, Offset tip, Offset control, Color color) {
    final dir = _dir(control, tip);
    if (dir == Offset.zero) return;
    final perp = Offset(-dir.dy, dir.dx);
    const sz = 12.0;
    final p1 = tip;
    final p2 = tip - dir * sz + perp * sz * 0.4;
    final p3 = tip - dir * sz - perp * sz * 0.4;
    final path = Path()
      ..moveTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..lineTo(p3.dx, p3.dy)
      ..close();
    canvas.drawPath(path, Paint()..color = color..style = PaintingStyle.fill);
  }

  @override
  bool shouldRepaint(covariant EdgesPainter old) => true;
}