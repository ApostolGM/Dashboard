import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'sync_server.dart';

// ============ ХОТКЕИ ============

const Map<String, String> defaultHotkeys = {
  'search': 'Ctrl+F',
  'add_node': 'A',
  'link': 'L',
  'sync': 'Ctrl+S',
  'fit': 'F',
  'edit': 'F2',
  'duplicate': 'Ctrl+D',
  'delete': 'Delete',
  'group_into': 'G',
  'ungroup': 'Shift+G',
  'toggle_collapse': 'Space',
  'status_todo': 'Alt+1',
  'status_doing': 'Alt+2',
  'status_done': 'Alt+3',
  'escape': 'Escape',
};

String comboFromEvent(KeyEvent event) {
  final hk = HardwareKeyboard.instance;
  final ctrl = hk.isControlPressed;
  final shift = hk.isShiftPressed;
  final alt = hk.isAltPressed;
  final meta = hk.isMetaPressed;

  final key = event.logicalKey;
  if (key == LogicalKeyboardKey.controlLeft ||
      key == LogicalKeyboardKey.controlRight ||
      key == LogicalKeyboardKey.shiftLeft ||
      key == LogicalKeyboardKey.shiftRight ||
      key == LogicalKeyboardKey.altLeft ||
      key == LogicalKeyboardKey.altRight ||
      key == LogicalKeyboardKey.metaLeft ||
      key == LogicalKeyboardKey.metaRight) {
    return '';
  }

  final parts = <String>[];
  if (ctrl) parts.add('Ctrl');
  if (alt) parts.add('Alt');
  if (shift) parts.add('Shift');
  if (meta) parts.add('Meta');
  parts.add(key.keyLabel.toUpperCase());
  return parts.join('+');
}

bool matchesCombo(KeyEvent event, String combo) {
  final normalized = combo.trim();
  if (normalized.isEmpty) return false;

  final parts = normalized
      .split('+')
      .map((e) => e.trim().toUpperCase())
      .where((e) => e.isNotEmpty)
      .toList();
  if (parts.isEmpty) return false;

  final keyPart = parts.lastWhere(
    (p) =>
        p != 'CTRL' &&
        p != 'SHIFT' &&
        p != 'ALT' &&
        p != 'META',
    orElse: () => '',
  );
  if (keyPart.isEmpty) return false;

  final hk = HardwareKeyboard.instance;
  final wantCtrl = parts.contains('CTRL');
  final wantShift = parts.contains('SHIFT');
  final wantAlt = parts.contains('ALT');
  final wantMeta = parts.contains('META');

  if (hk.isControlPressed != wantCtrl) return false;
  if (hk.isShiftPressed != wantShift) return false;
  if (hk.isAltPressed != wantAlt) return false;
  if (hk.isMetaPressed != wantMeta) return false;

  final label = event.logicalKey.keyLabel.toUpperCase();
  return label == keyPart;
}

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
    NodeTypeDef(key: 'root', label: 'Автор', color: Color(0xFF9AA0AA), icon: Icons.person_outline_rounded, isRoot: true),
    NodeTypeDef(key: 'idea', label: 'Идея', color: Color(0xFF7FA69C), icon: Icons.lightbulb_outline_rounded),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFF8FA982), icon: Icons.check_box_outlined),
  ],
);

const developerTheme = BoardTheme(
  id: 'developer',
  name: 'Разработчик',
  types: [
    NodeTypeDef(key: 'object', label: 'Объект', color: Color(0xFF9AA0AA), icon: Icons.view_in_ar_outlined, isRoot: true),
    NodeTypeDef(key: 'function', label: 'Функция', color: Color(0xFF7F95AD), icon: Icons.code_rounded),
    NodeTypeDef(key: 'mechanic', label: 'Механика', color: Color(0xFF8FA982), icon: Icons.build_outlined),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFFB09A84), icon: Icons.task_alt_rounded),
  ],
);

const designerTheme = BoardTheme(
  id: 'designer',
  name: 'Дизайнер',
  types: [
    NodeTypeDef(key: 'object', label: 'Объект', color: Color(0xFF9AA0AA), icon: Icons.view_in_ar_outlined, isRoot: true),
    NodeTypeDef(key: 'function', label: 'Функция', color: Color(0xFF7F95AD), icon: Icons.brush_outlined),
    NodeTypeDef(key: 'mechanic', label: 'Механика', color: Color(0xFF8FA982), icon: Icons.widgets_outlined),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFFB09A84), icon: Icons.task_alt_rounded),
  ],
);

const studyTheme = BoardTheme(
  id: 'study',
  name: 'Учёба',
  types: [
    NodeTypeDef(key: 'object', label: 'Тема', color: Color(0xFF9AA0AA), icon: Icons.menu_book_outlined, isRoot: true),
    NodeTypeDef(key: 'function', label: 'Глава', color: Color(0xFF7F95AD), icon: Icons.code_rounded),
    NodeTypeDef(key: 'mechanic', label: 'Понятие', color: Color(0xFF8FA982), icon: Icons.lightbulb_outline_rounded),
    NodeTypeDef(key: 'task', label: 'Задание', color: Color(0xFFB09A84), icon: Icons.edit_outlined),
  ],
);

const projectTheme = BoardTheme(
  id: 'project',
  name: 'Проект',
  types: [
    NodeTypeDef(key: 'object', label: 'Цель', color: Color(0xFF9AA0AA), icon: Icons.flag_outlined, isRoot: true),
    NodeTypeDef(key: 'function', label: 'Этап', color: Color(0xFF7F95AD), icon: Icons.route_outlined),
    NodeTypeDef(key: 'mechanic', label: 'Ресурс', color: Color(0xFF8FA982), icon: Icons.inventory_2_outlined),
    NodeTypeDef(key: 'task', label: 'Задача', color: Color(0xFFB09A84), icon: Icons.task_alt_rounded),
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
  String? groupId;
  bool collapsed;
  String status;

  BoardNode({
    required this.id,
    required this.x,
    required this.y,
    required this.text,
    required this.type,
    required this.updatedAt,
    this.deleted = false,
    this.color,
    this.groupId,
    this.collapsed = false,
    this.status = 'todo',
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
        if (groupId != null) 'groupId': groupId,
        'collapsed': collapsed,
        'status': status,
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
        groupId: j['groupId']?.toString(),
        collapsed: (j['collapsed'] ?? false) as bool,
        status: (j['status'] ?? 'todo').toString(),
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
  Map<String, String> hotkeys = Map.of(defaultHotkeys);

  double scale = 1.0;
  Offset pan = Offset.zero;

  String syncUrl = '';
  String syncToken = '';
  String localToken = '';

  bool linkMode = false;
  String? selectedForLink;

  String? selectedNodeId;

  final Map<String, Size> nodeSizes = {};

  LocalSyncServer? _server;
  LocalSyncServer? get server => _server;
  bool get serverRunning => _server?.isRunning ?? false;

  bool _loaded = false;
  bool get loaded => _loaded;

  // ============ КЭШИ ============
  Map<String, BoardNode>? _nodeMapCache;
  Map<String, List<BoardNode>>? _childrenCache;
  List<BoardNode>? _visibleNodesCache;
  List<BoardEdge>? _visibleEdgesCache;

  void _invalidateCache() {
    _nodeMapCache = null;
    _childrenCache = null;
    _visibleNodesCache = null;
    _visibleEdgesCache = null;
  }

  Map<String, BoardNode> _nodeMap() {
    if (_nodeMapCache != null) return _nodeMapCache!;
    final map = <String, BoardNode>{};
    for (final n in nodes) {
      map[n.id] = n;
    }
    _nodeMapCache = map;
    return map;
  }

  Map<String, List<BoardNode>> _childrenMap() {
    if (_childrenCache != null) return _childrenCache!;
    final map = <String, List<BoardNode>>{};
    for (final n in activeNodes) {
      final gid = n.groupId;
      if (gid != null) {
        (map[gid] ??= []).add(n);
      }
    }
    _childrenCache = map;
    return map;
  }

  BoardDoc? get activeBoard {
    for (final b in boards) {
      if (b.id == activeBoardId && !b.deleted) return b;
    }
    return null;
  }

  List<BoardDoc> get visibleBoards => boards.where((b) => !b.deleted).toList();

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

  String _newNodeId() {
    final map = _nodeMap();
    for (int i = 0; i < 20; i++) {
      final id = 'n${_now()}_${Random().nextInt(0xFFFFFF)}';
      if (!map.containsKey(id)) return id;
    }
    return 'n${_now()}_${Random().nextInt(0xFFFFFF)}';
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

        final hk = s['hotkeys'];
        if (hk is Map) {
          hotkeys = Map.of(defaultHotkeys);
          hk.forEach((k, v) {
            if (v is String) hotkeys[k.toString()] = v;
          });
        }
      }

      _migrateNodeColors();
      _ensureActiveBoard();
      _invalidateCache();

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
    selectedNodeId = null;
    _invalidateCache();
    notifyListeners();
  }

  void refresh() => notifyListeners();

  Future<void> _writeBoard(BoardDoc b) async {
    final boardsDir = await _boardsDir();
    await boardsDir.create(recursive: true);
    final f = File('${boardsDir.path}/${b.id}.json');
    await f.writeAsString(jsonEncode(b.toJson()));
  }

  Future<void> _writeSettings() async {
    final sf = await _settingsFile();
    await sf.writeAsString(jsonEncode({
      'url': syncUrl,
      'token': syncToken,
      'localToken': localToken,
      'theme': theme.id,
      'activeBoardId': activeBoardId,
      'hotkeys': hotkeys,
    }));
  }

  Future<void> save() async {
    try {
      final active = activeBoard;
      if (active != null) {
        await _writeBoard(active);
      }
      await _writeSettings();
    } catch (e) {
      debugPrint('save error: $e');
    }
  }

  Future<void> saveAll() async {
    try {
      for (final b in boards) {
        await _writeBoard(b);
      }
      await _writeSettings();
    } catch (e) {
      debugPrint('save error: $e');
    }
  }

  List<BoardNode> get activeNodes => nodes.where((n) => !n.deleted).toList();
  List<BoardEdge> get activeEdges => edges.where((e) => !e.deleted).toList();

  BoardNode? getNode(String id) {
    final n = _nodeMap()[id];
    if (n == null || n.deleted) return null;
    return n;
  }

  void touchBoard() {
    final b = activeBoard;
    if (b != null) b.updatedAt = _now();
  }

  // ============ ХОТКЕИ ============

  void setHotkey(String action, String combo) {
    hotkeys[action] = combo;
    save();
    notifyListeners();
  }

  void resetHotkeys() {
    hotkeys = Map.of(defaultHotkeys);
    save();
    notifyListeners();
  }

  // ============ ВЫДЕЛЕНИЕ ============

  void selectNode(String id) {
    if (selectedNodeId == id) return;
    selectedNodeId = id;
    notifyListeners();
  }

  void clearSelection() {
    if (selectedNodeId == null) return;
    selectedNodeId = null;
    notifyListeners();
  }

  // ============ СТАТУС ============

  void setStatus(String id, String status) {
    final n = getNode(id);
    if (n == null) return;
    if (n.status == status) return;
    n.status = status;
    n.updatedAt = _now();
    touchBoard();
    save();
    notifyListeners();
  }

  // ============ ГРУППЫ ============

  List<BoardNode> childrenOf(String groupId) {
    return _childrenMap()[groupId] ?? const <BoardNode>[];
  }

  int childCount(String groupId) => childrenOf(groupId).length;

  List<BoardNode> descendantsOf(String id) {
    final result = <BoardNode>[];
    final visited = <String>{id};
    final queue = <String>[id];
    final cmap = _childrenMap();
    while (queue.isNotEmpty) {
      final cur = queue.removeLast();
      final kids = cmap[cur];
      if (kids == null) continue;
      for (final child in kids) {
        if (visited.add(child.id)) {
          result.add(child);
          queue.add(child.id);
        }
      }
    }
    return result;
  }

  bool isHiddenByCollapse(BoardNode n) {
    String? cursor = n.groupId;
    final visited = <String>{};
    final map = _nodeMap();
    while (cursor != null) {
      if (!visited.add(cursor)) return false;
      final parent = map[cursor];
      if (parent == null || parent.deleted) return false;
      if (parent.collapsed) return true;
      cursor = parent.groupId;
    }
    return false;
  }

  List<BoardNode> get visibleNodes {
    if (_visibleNodesCache != null) return _visibleNodesCache!;
    _visibleNodesCache =
        activeNodes.where((n) => !isHiddenByCollapse(n)).toList();
    return _visibleNodesCache!;
  }

  List<BoardEdge> get visibleEdges {
    if (_visibleEdgesCache != null) return _visibleEdgesCache!;
    final ids = {for (final n in visibleNodes) n.id};
    _visibleEdgesCache = activeEdges
        .where((e) => ids.contains(e.from) && ids.contains(e.to))
        .toList();
    return _visibleEdgesCache!;
  }

  void setGroup(String nodeId, String? groupId) {
    if (nodeId == groupId) return;
    final n = getNode(nodeId);
    if (n == null) return;

    if (groupId != null) {
      String? cursor = groupId;
      final visited = <String>{};
      final map = _nodeMap();
      while (cursor != null) {
        if (cursor == nodeId) return;
        if (!visited.add(cursor)) return;
        final p = map[cursor];
        cursor = p?.groupId;
      }
    }

    n.groupId = groupId;
    n.updatedAt = _now();

    if (groupId != null) {
      final parent = getNode(groupId);
      if (parent != null && parent.collapsed) {
        parent.collapsed = false;
        parent.updatedAt = _now();
      }
    }

    _invalidateCache();
    touchBoard();
    save();
    notifyListeners();
  }

  void toggleCollapse(String id) {
    final n = getNode(id);
    if (n == null) return;
    n.collapsed = !n.collapsed;
    n.updatedAt = _now();
    _invalidateCache();
    touchBoard();
    save();
    notifyListeners();
  }

  // ============ ДУБЛИРОВАНИЕ ============

  BoardNode? duplicateNode(String id) {
    final n = getNode(id);
    if (n == null) return null;
    final b = activeBoard;
    if (b == null) return null;
    final copy = BoardNode(
      id: _newNodeId(),
      x: n.x + 24,
      y: n.y + 24,
      text: n.text,
      type: n.type,
      updatedAt: _now(),
      color: n.color,
      groupId: n.groupId,
      status: n.status,
    );
    b.nodes.add(copy);
    b.updatedAt = _now();
    _invalidateCache();
    save();
    notifyListeners();
    return copy;
  }

  // ============ ПЕРЕМЕЩЕНИЕ ============

  void moveNodeWithChildren(String id, double dx, double dy) {
    final n = getNode(id);
    if (n == null) return;
    final now = _now();
    n.x += dx;
    n.y += dy;
    n.updatedAt = now;
    for (final d in descendantsOf(id)) {
      d.x += dx;
      d.y += dy;
      d.updatedAt = now;
    }
    touchBoard();
    notifyListeners();
  }

  // ============ ДОСКИ ============

  BoardDoc createBoard(String name) {
    final doc = BoardDoc(id: _newBoardId(), name: name, updatedAt: _now());
    boards.add(doc);
    activeBoardId = doc.id;
    nodeSizes.clear();
    selectedNodeId = null;
    _invalidateCache();
    save();
    notifyListeners();
    return doc;
  }

  void switchBoard(String id) {
    if (activeBoardId == id) return;
    if (!boards.any((b) => b.id == id && !b.deleted)) return;
    activeBoardId = id;
    nodeSizes.clear();
    selectedNodeId = null;
    _invalidateCache();
    save();
    notifyListeners();
  }

  void renameBoard(String id, String name) {
    for (final b in boards) {
      if (b.id == id && !b.deleted) {
        b.name = name;
        b.updatedAt = _now();
        if (id == activeBoardId) {
          save();
        } else {
          _writeBoard(b);
          _writeSettings();
        }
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
      selectedNodeId = null;
      activeBoardId = null;
      _ensureActiveBoard();
    }
    _invalidateCache();
    saveAll();
    notifyListeners();
  }

  void clearCurrentBoard() {
    final b = activeBoard;
    if (b == null) return;
    b.nodes.clear();
    b.edges.clear();
    b.updatedAt = _now();
    selectedNodeId = null;
    _invalidateCache();
    save();
    notifyListeners();
  }

  // ============ УЗЛЫ ============

  void addNode(String type, double x, double y) {
    final b = activeBoard;
    if (b == null) return;
    final id = _newNodeId();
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
    _invalidateCache();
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
    for (final other in nodes) {
      if (other.groupId == id && !other.deleted) {
        other.groupId = null;
        other.updatedAt = _now();
      }
    }
    if (selectedNodeId == id) selectedNodeId = null;
    _invalidateCache();
    touchBoard();
    save();
    notifyListeners();
  }

  void toggleLinkMode() {
    linkMode = !linkMode;
    selectedForLink = null;
    if (linkMode) selectedNodeId = null;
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
        _invalidateCache();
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
    _invalidateCache();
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
      await saveAll();

      final n = activeNodes.length;
      final e2 = activeEdges.length;
      notifyListeners();
      return 'OK: ${visibleBoards.length} досок, на текущей $n узлов, $e2 связей';
    } catch (e) {
      return 'Ошибка: $e';
    }
  }
}

// ============ PAINTER (OBSIDIAN-STYLE) ============

class EdgesPainter extends CustomPainter {
  final BoardState state;
  EdgesPainter({required this.state}) : super(repaint: state);

  @override
  void paint(Canvas canvas, Size size) {
    final edges = state.visibleEdges;
    for (final edge in edges) {
      final from = state.getNode(edge.from);
      final to = state.getNode(edge.to);
      if (from == null || to == null) continue;
      if (from.id == to.id) continue;

      final fromSize = state.nodeSizes[from.id] ?? const Size(140, 52);
      final toSize = state.nodeSizes[to.id] ?? const Size(140, 52);
      final fromDef = state.theme.getType(from.type) ?? state.theme.fallbackType;
      final toDef = state.theme.getType(to.type) ?? state.theme.fallbackType;

      final fromColor = from.color != null ? Color(from.color!) : fromDef.color;
      final edgeColor = fromColor.withValues(alpha: 0.72);
      final arrowColor = fromColor.withValues(alpha: 0.95);

      final fromCenter = Offset(from.x + fromSize.width / 2, from.y + fromSize.height / 2);
      final toCenter = Offset(to.x + toSize.width / 2, to.y + toSize.height / 2);

      final delta = toCenter - fromCenter;
      final dist = delta.distance;
      if (dist < 1) continue;
      final dir = delta / dist;
      final perp = Offset(-dir.dy, dir.dx);

      var start = _boundaryPoint(fromCenter, fromSize, toCenter, fromDef.isCircle);
      var end = _boundaryPoint(toCenter, toSize, fromCenter, toDef.isCircle);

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

      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);

      canvas.drawPath(
        path,
        Paint()
          ..color = edgeColor
          ..strokeWidth = 2.2
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );

      final tangent = end - c2;
      final tlen = tangent.distance;
      final tdir = tlen < 1e-6 ? dir : tangent / tlen;
      _drawObsidianArrow(canvas, end, tdir, arrowColor);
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

  void _drawObsidianArrow(Canvas canvas, Offset tip, Offset dir, Color color) {
    final perp = Offset(-dir.dy, dir.dx);
    const len = 12.0;
    const halfW = 5.5;
    const notch = 8.0;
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