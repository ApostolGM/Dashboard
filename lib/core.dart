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
  final IconData icon;
  final bool isCircle;
  final bool isRoot;

  const NodeTypeDef({
    required this.key,
    required this.label,
    required this.color,
    required this.icon,
    this.isCircle = false,
    this.isRoot = false,
  });
}

class BoardTheme {
  final String id;
  final String name;
  final List<NodeTypeDef> types;

  const BoardTheme({
    required this.id,
    required this.name,
    required this.types,
  });

  NodeTypeDef? getType(String key) {
    for (final t in types) {
      if (t.key == key) return t;
    }
    return null;
  }

  NodeTypeDef get fallbackType => types.last;
}

const defaultTheme = BoardTheme(
  id: 'default',
  name: 'Обычная',
  types: [
    NodeTypeDef(key: 'root', label: 'Автор', color: Color(0xFF8E8E93), icon: Icons.person_outline, isRoot: true),
    NodeTypeDef(key: 'idea', label: 'Идея', color: Color(0xFF7C9A92), icon: Icons.lightbulb_outline),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFF8A9A7B), icon: Icons.check_box_outlined),
  ],
);

const developerTheme = BoardTheme(
  id: 'developer',
  name: 'Разработчик',
  types: [
    NodeTypeDef(key: 'object', label: 'Объект', color: Color(0xFF8E8E93), icon: Icons.view_in_ar_outlined, isRoot: true),
    NodeTypeDef(key: 'function', label: 'Функция', color: Color(0xFF7C8FA3), icon: Icons.code),
    NodeTypeDef(key: 'mechanic', label: 'Механика', color: Color(0xFF8A9A7B), icon: Icons.build_outlined),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFFA38F7C), icon: Icons.task_alt),
  ],
);

const designerTheme = BoardTheme(
  id: 'designer',
  name: 'Дизайнер',
  types: [
    NodeTypeDef(key: 'object', label: 'Объект', color: Color(0xFF8E8E93), icon: Icons.view_in_ar_outlined, isRoot: true),
    NodeTypeDef(key: 'function', label: 'Функция', color: Color(0xFF7C8FA3), icon: Icons.brush_outlined),
    NodeTypeDef(key: 'mechanic', label: 'Механика', color: Color(0xFF8A9A7B), icon: Icons.widgets_outlined),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFFA38F7C), icon: Icons.task_alt),
  ],
);

const studyTheme = BoardTheme(
  id: 'study',
  name: 'Учёба',
  types: [
    NodeTypeDef(key: 'object', label: 'Тема', color: Color(0xFF8E8E93), icon: Icons.menu_book_outlined, isRoot: true),
    NodeTypeDef(key: 'function', label: 'Глава', color: Color(0xFF7C8FA3), icon: Icons.code),
    NodeTypeDef(key: 'mechanic', label: 'Понятие', color: Color(0xFF8A9A7B), icon: Icons.lightbulb_outline),
    NodeTypeDef(key: 'task', label: 'Задание', color: Color(0xFFA38F7C), icon: Icons.edit_outlined),
  ],
);

const projectTheme = BoardTheme(
  id: 'project',
  name: 'Проект',
  types: [
    NodeTypeDef(key: 'object', label: 'Цель', color: Color(0xFF8E8E93), icon: Icons.flag_outlined, isRoot: true),
    NodeTypeDef(key: 'function', label: 'Этап', color: Color(0xFF7C8FA3), icon: Icons.route_outlined),
    NodeTypeDef(key: 'mechanic', label: 'Ресурс', color: Color(0xFF8A9A7B), icon: Icons.inventory_2_outlined),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFFA38F7C), icon: Icons.task_alt),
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

  int? color;

  BoardNode({
    required this.id,
    required this.x,
    required this.y,
    required this.text,
    required this.type,
    required this.updatedAt,
    this.deleted = false,
    this.color,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'x': x,
        'y': y,
        'text': text,
        'type': type,
        'updatedAt': updatedAt,
        'deleted': deleted,
        if (color != null) 'color': color,
      };

  factory BoardNode.fromJson(Map<String, dynamic> j) => BoardNode(
        id: j['id'].toString(),
        x: (j['x'] as num?)?.toDouble() ?? 0,
        y: (j['y'] as num?)?.toDouble() ?? 0,
        text: (j['text'] ?? '').toString(),
        type: (j['type'] ?? 'task').toString(),
        updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
        deleted: (j['deleted'] ?? false) as bool,
        color: (j['color'] as num?)?.toInt(),
      );
}

class BoardEdge {
  final String id;
  final String from, to;
  int updatedAt;
  bool deleted;

  BoardEdge({
    required this.id,
    required this.from,
    required this.to,
    required this.updatedAt,
    this.deleted = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'from': from,
        'to': to,
        'updatedAt': updatedAt,
        'deleted': deleted,
      };

  factory BoardEdge.fromJson(Map<String, dynamic> j) => BoardEdge(
        id: j['id'].toString(),
        from: j['from'].toString(),
        to: j['to'].toString(),
        updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
        deleted: (j['deleted'] ?? false) as bool,
      );
}

class BoardDoc {
  final String id;
  String name;
  int updatedAt;
  bool deleted;
  List<BoardNode> nodes;
  List<BoardEdge> edges;

  BoardDoc({
    required this.id,
    required this.name,
    required this.updatedAt,
    this.deleted = false,
    List<BoardNode>? nodes,
    List<BoardEdge>? edges,
  })  : nodes = nodes ?? [],
        edges = edges ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'updatedAt': updatedAt,
        'deleted': deleted,
        'nodes': nodes.map((n) => n.toJson()).toList(),
        'edges': edges.map((e) => e.toJson()).toList(),
      };

  factory BoardDoc.fromJson(Map<String, dynamic> j) => BoardDoc(
        id: (j['id'] ?? '').toString(),
        name: (j['name'] ?? 'Доска').toString(),
        updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
        deleted: (j['deleted'] ?? false) as bool,
        nodes: ((j['nodes'] ?? []) as List)
            .map((e) => BoardNode.fromJson(e as Map<String, dynamic>))
            .toList(),
        edges: ((j['edges'] ?? []) as List)
            .map((e) => BoardEdge.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

// ============ СОСТОЯНИЕ ============

class BoardState extends ChangeNotifier {
  List<BoardDoc> boards = [];
  String? activeBoardId;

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

  BoardDoc? get activeBoard {
    for (final b in boards) {
      if (b.id == activeBoardId && !b.deleted) return b;
    }
    return null;
  }

  List<BoardDoc> get visibleBoards =>
      boards.where((b) => !b.deleted).toList();

  List<BoardNode> get nodes => activeBoard?.nodes ?? const <BoardNode>[];
  List<BoardEdge> get edges => activeBoard?.edges ?? const <BoardEdge>[];

  Future<File> _settingsFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/settings.json');
  }

  Future<Directory> _boardsDir() async {
    final dir = await getApplicationDocumentsDirectory();
    return Directory('${dir.path}/boards');
  }

  Future<Directory> _backupDir() async {
    final dir = await getApplicationDocumentsDirectory();
    return Directory('${dir.path}/backups');
  }

  Future<Directory> getDataDir() => getApplicationDocumentsDirectory();

  int _now() => DateTime.now().millisecondsSinceEpoch;

  String _newBoardId() {
    final r = Random.secure();
    final suffix = r.nextInt(0xFFFFFF).toRadixString(36);
    return 'b${_now().toRadixString(36)}$suffix';
  }

  Future<void> load() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      final boardsDir = Directory('${dir.path}/boards');
      await boardsDir.create(recursive: true);

      final legacy = File('${dir.path}/board.json');
      if (await legacy.exists()) {
        try {
          final data = jsonDecode(await legacy.readAsString()) as Map<String, dynamic>;
          final doc = BoardDoc(
            id: _newBoardId(),
            name: 'Основная',
            updatedAt: _now(),
            nodes: ((data['nodes'] ?? []) as List)
                .map((e) => BoardNode.fromJson(e as Map<String, dynamic>))
                .toList(),
            edges: ((data['edges'] ?? []) as List)
                .map((e) => BoardEdge.fromJson(e as Map<String, dynamic>))
                .toList(),
          );
          final f = File('${boardsDir.path}/${doc.id}.json');
          await f.writeAsString(jsonEncode(doc.toJson()));
          await legacy.rename('${legacy.path}.migrated');
        } catch (e) {
          debugPrint('migration error: $e');
        }
      }

      boards = [];
      await for (final ent in boardsDir.list()) {
        if (ent is! File || !ent.path.endsWith('.json')) continue;
        try {
          final data = jsonDecode(await ent.readAsString()) as Map<String, dynamic>;
          boards.add(BoardDoc.fromJson(data));
        } catch (e) {
          debugPrint('board read error: $e');
        }
      }

      final sf = await _settingsFile();
      if (await sf.exists()) {
        final s = jsonDecode(await sf.readAsString()) as Map<String, dynamic>;
        syncUrl = (s['url'] ?? '').toString();
        syncToken = (s['token'] ?? '').toString();
        localToken = (s['localToken'] ?? '').toString();
        activeBoardId = (s['activeBoardId'] ?? '').toString();
        final tid = (s['theme'] ?? 'default').toString();
        theme = allThemes.firstWhere((t) => t.id == tid, orElse: () => defaultTheme);
      }

      _migrateNodeColors();
      _ensureActiveBoard();

      if (localToken.isEmpty) {
        localToken = _generateToken();
      }

      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        final bd = await _backupDir();
        _server = LocalSyncServer(
          token: localToken,
          boardsDir: boardsDir,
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

  void _ensureActiveBoard() {
    if (activeBoard != null) return;
    final vis = visibleBoards;
    if (vis.isNotEmpty) {
      activeBoardId = vis.first.id;
    } else {
      final doc = BoardDoc(id: _newBoardId(), name: 'Доска 1', updatedAt: _now());
      boards.add(doc);
      activeBoardId = doc.id;
    }
  }

  void _migrateNodeColors() {
    for (final b in boards) {
      for (final n in b.nodes) {
        if (n.color == null) {
          final def = theme.getType(n.type) ?? theme.fallbackType;
          n.color = def.color.toARGB32();
        }
      }
    }
  }

  String _generateToken() {
    final r = Random.secure();
    final bytes = List<int>.generate(24, (_) => r.nextInt(256));
    return base64Url.encode(bytes).replaceAll('=', '');
  }

  Future<List<String>> getLocalIps() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );

      final virtualKeywords = [
        'vethernet', 'wsl', 'docker', 'virtualbox', 'vmware', 'hyper-v',
        'hyperv', 'radmin', 'zerotier', 'tailscale', 'tun', 'tap', 'wg',
        'loopback', 'bluetooth', 'npcap', 'hamachi',
      ];

      final wifiIps = <String>[];
      final ethernetIps = <String>[];
      final fallbackIps = <String>[];

      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        final isVirtual = virtualKeywords.any((kw) => name.contains(kw));

        for (final addr in iface.addresses) {
          if (addr.isLoopback) continue;
          final ip = addr.address;
          if (ip.startsWith('169.254.') || ip.startsWith('100.64.')) continue;

          if (isVirtual) {
            fallbackIps.add(ip);
            continue;
          }

          if (name.contains('wlan') || name.contains('wifi') ||
              name.contains('wi-fi') || name.contains('en0')) {
            wifiIps.add(ip);
          } else if (name.contains('eth') || name.contains('ethernet') ||
              name.contains('en')) {
            ethernetIps.add(ip);
          } else {
            fallbackIps.add(ip);
          }
        }
      }

      final all = <String>[...wifiIps, ...ethernetIps, ...fallbackIps];
      final unique = <String>[];
      for (final ip in all) {
        if (!unique.contains(ip)) unique.add(ip);
      }
      return unique.isEmpty ? ['127.0.0.1'] : unique;
    } catch (_) {
      return ['127.0.0.1'];
    }
  }

  Future<String> getLocalIp() async => (await getLocalIps()).first;

  String get syncIp {
    if (syncUrl.isEmpty) return '';
    try {
      final uri = Uri.parse(syncUrl.contains('://') ? syncUrl : 'http://$syncUrl');
      return uri.host;
    } catch (_) {
      return '';
    }
  }

  void applyJson(Map<String, dynamic> data) {
    final b = activeBoard;
    if (b == null) return;
    b.nodes = ((data['nodes'] ?? []) as List)
        .map((e) => BoardNode.fromJson(e as Map<String, dynamic>))
        .toList();
    b.edges = ((data['edges'] ?? []) as List)
        .map((e) => BoardEdge.fromJson(e as Map<String, dynamic>))
        .toList();
    b.updatedAt = _now();
    notifyListeners();
  }

  void refresh() => notifyListeners();

  Future<void> save() async {
    try {
      final boardsDir = await _boardsDir();
      await boardsDir.create(recursive: true);
      for (final b in boards) {
        final f = File('${boardsDir.path}/${b.id}.json');
        await f.writeAsString(jsonEncode(b.toJson()));
      }

      final sf = await _settingsFile();
      await sf.writeAsString(jsonEncode({
        'url': syncUrl,
        'token': syncToken,
        'localToken': localToken,
        'theme': theme.id,
        'activeBoardId': activeBoardId,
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

  void touchBoard() {
    final b = activeBoard;
    if (b != null) b.updatedAt = _now();
  }

  // ============ ДОСКИ ============

  BoardDoc createBoard(String name) {
    final doc = BoardDoc(id: _newBoardId(), name: name, updatedAt: _now());
    boards.add(doc);
    activeBoardId = doc.id;
    nodeSizes.clear();
    save();
    notifyListeners();
    return doc;
  }

  void switchBoard(String id) {
    if (activeBoardId == id) return;
    if (!boards.any((b) => b.id == id && !b.deleted)) return;
    activeBoardId = id;
    nodeSizes.clear();
    save();
    notifyListeners();
  }

  void renameBoard(String id, String name) {
    for (final b in boards) {
      if (b.id == id && !b.deleted) {
        b.name = name;
        b.updatedAt = _now();
        save();
        notifyListeners();
        return;
      }
    }
  }

  void deleteBoard(String id) {
    BoardDoc? doc;
    for (final b in boards) {
      if (b.id == id && !b.deleted) {
        doc = b;
        break;
      }
    }
    if (doc == null) return;

    doc.deleted = true;
    doc.updatedAt = _now();
    doc.nodes.clear();
    doc.edges.clear();

    if (activeBoardId == id) {
      nodeSizes.clear();
      activeBoardId = null;
      _ensureActiveBoard();
    }
    save();
    notifyListeners();
  }

  void clearCurrentBoard() {
    final b = activeBoard;
    if (b == null) return;
    b.nodes.clear();
    b.edges.clear();
    b.updatedAt = _now();
    save();
    notifyListeners();
  }

  // ============ УЗЛЫ ============

  void addNode(String type, double x, double y) {
    final b = activeBoard;
    if (b == null) return;
    final id = 'n${_now()}';
    final def = theme.getType(type) ?? theme.fallbackType;
    b.nodes.add(BoardNode(
      id: id,
      x: x,
      y: y,
      text: def.label,
      type: type,
      updatedAt: _now(),
      color: def.color.toARGB32(),
    ));
    b.updatedAt = _now();
    save();
    notifyListeners();
  }

  void editNodeText(String id, String text) {
    final n = getNode(id);
    if (n == null) return;
    n.text = text;
    n.updatedAt = _now();
    touchBoard();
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
    touchBoard();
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
        !e.deleted &&
        ((e.from == from && e.to == to) || (e.from == to && e.to == from)));
    if (!exists) {
      final b = activeBoard;
      if (b != null) {
        b.edges.add(BoardEdge(
          id: 'e${_now()}',
          from: from,
          to: to,
          updatedAt: _now(),
        ));
        b.updatedAt = _now();
        save();
      }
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

  void mergeBoardsFrom(List<BoardDoc> remote) {
    final byId = <String, BoardDoc>{for (final b in boards) b.id: b};

    for (final rb in remote) {
      final mine = byId[rb.id];
      if (mine == null) {
        byId[rb.id] = rb;
        continue;
      }

      if (rb.updatedAt > mine.updatedAt) {
        mine.name = rb.name;
        mine.updatedAt = rb.updatedAt;
        mine.deleted = rb.deleted;
      }

      final nmap = {for (final n in mine.nodes) n.id: n};
      for (final rn in rb.nodes) {
        final cur = nmap[rn.id];
        if (cur == null || rn.updatedAt > cur.updatedAt) nmap[rn.id] = rn;
      }
      mine.nodes = nmap.values.toList();

      final emap = {for (final e in mine.edges) e.id: e};
      for (final re in rb.edges) {
        final cur = emap[re.id];
        if (cur == null || re.updatedAt > cur.updatedAt) emap[re.id] = re;
      }
      mine.edges = emap.values.toList();

      byId[rb.id] = mine;
    }

    for (final b in byId.values) {
      if (b.deleted) {
        b.nodes.clear();
        b.edges.clear();
      }
    }

    boards = byId.values.toList();
    _ensureActiveBoard();
    notifyListeners();
  }

  Future<String> syncNow(
    Future<Map<String, dynamic>> Function(String, String) pull,
    Future<void> Function(String, String, Map<String, dynamic>) push,
  ) async {
    if (syncUrl.isEmpty || syncToken.isEmpty) return 'Не настроен адрес/токен';
    try {
      final remote = await pull(syncUrl, syncToken);
      final rList = (remote['boards'] ?? []) as List;
      final remoteBoards = rList
          .map((e) => BoardDoc.fromJson(e as Map<String, dynamic>))
          .toList();

      mergeBoardsFrom(remoteBoards);

      final payload = {
        'boards': boards.map((b) => b.toJson()).toList(),
      };
      await push(syncUrl, syncToken, payload);
      await save();

      final n = activeNodes.length;
      final e2 = activeEdges.length;
      notifyListeners();
      return 'OK: ${visibleBoards.length} досок, на текущей $n узлов, $e2 связей';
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

      final fromColor = from.color != null ? Color(from.color!) : fromDef.color;
      final edgeColor = fromColor.withValues(alpha: 0.7);

      final fromCenter = Offset(from.x + fromSize.width / 2, from.y + fromSize.height / 2);
      final toCenter = Offset(to.x + toSize.width / 2, to.y + toSize.height / 2);

      final start = _boundaryPoint(fromCenter, fromSize, toCenter, fromDef.isCircle) +
          _dir(fromCenter, toCenter) * 2;
      final end = _boundaryPoint(toCenter, toSize, fromCenter, toDef.isCircle) -
          _dir(toCenter, fromCenter) * 2;

      final mid = Offset((start.dx + end.dx) / 2, (start.dy + end.dy) / 2);
      final dir = end - start;
      final len = dir.distance;
      if (len < 1) continue;
      final perp = Offset(-dir.dy / len, dir.dx / len);

      final hasReverse = state.activeEdges
          .any((e) => e.from == edge.to && e.to == edge.from);
      final double sign = hasReverse
          ? (edge.from.compareTo(edge.to) >= 0 ? 1.0 : -1.0)
          : 1.0;
      final curveOffset = (len * 0.2).clamp(24.0, 180.0).toDouble();
      final control = mid + perp * curveOffset * sign;

      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..quadraticBezierTo(control.dx, control.dy, end.dx, end.dy);

      canvas.drawPath(
        path,
        Paint()
          ..color = edgeColor
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round,
      );

      _drawArrowhead(canvas, end, control, edgeColor);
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
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );
  }

  @override
  bool shouldRepaint(covariant EdgesPainter old) => true;
}