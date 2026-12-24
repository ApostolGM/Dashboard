import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'app_storage.dart';
import '../features/sync/sync_server.dart';
import '../features/lua3d/lua_preview_cache.dart';
import 'hotkeys.dart';
import 'ip_utils.dart' as ip_utils;
import 'models.dart';
import 'themes.dart';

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
  final Map<String, String> previewPaths = {};
  // Для автосортировки: сохраняем позиции до применения layout'а
  Map<String, Offset>? _preLayoutPositions;

  LocalSyncServer? _server;
  LocalSyncServer? get server => _server;
  bool get serverRunning => _server?.isRunning ?? false;

  bool _loaded = false;
  bool get loaded => _loaded;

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
      bool get _isDesktop =>
      Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  Future<void> _refreshPreview(BoardNode n) async {
    if (!_isDesktop) return;
    final code = n.scriptCode;
    if (code == null || code.isEmpty) {
      previewPaths.remove(n.id);
      await LuaPreviewCache.delete(n.id);
      notifyListeners();
      return;
    }
    try {
      final path = await LuaPreviewCache.renderFromSource(code, n.id);
      if (path != null) {
        previewPaths[n.id] = path;
        try { await FileImage(File(path)).evict(); } catch (_) {}
      } else {
        previewPaths.remove(n.id);
        await LuaPreviewCache.delete(n.id);
      }
      notifyListeners();
    } catch (e) {
      debugPrint('preview render error: $e');
    }
  }

  Future<void> reloadFromDisk() async {
    
    try {
      final diskBoards = await _readBoardsFromDisk();
      mergeBoardsFrom(diskBoards);
      await saveAll();
    } catch (e) {
      debugPrint('reload error: $e');
    }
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
      if (gid != null) (map[gid] ??= []).add(n);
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

  BoardViewMode get viewMode => activeBoard?.viewMode ?? BoardViewMode.board;

  void setViewMode(BoardViewMode mode) {
    final b = activeBoard;
    if (b == null) return;
    if (b.viewMode == mode) return;
    b.viewMode = mode;
    b.updatedAt = _now();
    save();
    notifyListeners();
  }

  List<BoardDoc> get visibleBoards => boards.where((b) => !b.deleted).toList();
  List<BoardNode> get nodes => activeBoard?.nodes ?? const <BoardNode>[];
  List<BoardEdge> get edges => activeBoard?.edges ?? const <BoardEdge>[];

  /// Returns measured node geometry, with a content-aware estimate before the
  /// card has been laid out in the current viewport.
  Size nodeSizeFor(BoardNode node) {
    final measured = nodeSizes[node.id];
    if (measured != null) return measured;
    return previewPaths.containsKey(node.id)
        ? const Size(250, 240)
        : const Size(180, 64);
  }

  Future<File> _settingsFile() async {
    final dir = await AppStorage.ensureRootDirectory();
    return File('${dir.path}/settings.json');
  }

  Future<Directory> _boardsDir() async {
    final dir = await AppStorage.ensureRootDirectory();
    return Directory('${dir.path}/boards');
  }

  Future<Directory> _backupDir() async {
    final dir = await AppStorage.ensureRootDirectory();
    return Directory('${dir.path}/backups');
  }

  Future<Directory> getDataDir() => AppStorage.ensureRootDirectory();

  Future<void> _copyLegacyFileIfMissing(
    File source,
    File destination,
  ) async {
    if (!await source.exists() || await destination.exists()) return;
    await destination.parent.create(recursive: true);
    await source.copy(destination.path);
  }

  Future<void> _copyLegacyDirectory(
    Directory source,
    Directory destination,
  ) async {
    if (!await source.exists()) return;
    await destination.create(recursive: true);
    await for (final entity in source.list(followLinks: false)) {
      if (entity is! File) continue;
      final segments = entity.uri.pathSegments;
      if (segments.isEmpty) continue;
      final name = segments.last;
      if (name.isEmpty) continue;
      await _copyLegacyFileIfMissing(
        entity,
        File('${destination.path}${Platform.pathSeparator}$name'),
      );
    }
  }

  Future<void> _migrateLegacyWindowsData(Directory destination) async {
    if (!Platform.isWindows) return;

    try {
      final marker = File(
        '${destination.path}${Platform.pathSeparator}.legacy_storage_migrated',
      );
      if (await marker.exists()) return;

      final legacyRoot = await getApplicationDocumentsDirectory();
      if (legacyRoot.absolute.path.toLowerCase() ==
          destination.absolute.path.toLowerCase()) {
        await marker.writeAsString(DateTime.now().toIso8601String());
        return;
      }

      await _copyLegacyFileIfMissing(
        File('${legacyRoot.path}${Platform.pathSeparator}settings.json'),
        File('${destination.path}${Platform.pathSeparator}settings.json'),
      );
      await _copyLegacyFileIfMissing(
        File('${legacyRoot.path}${Platform.pathSeparator}board.json'),
        File('${destination.path}${Platform.pathSeparator}board.json'),
      );
      await _copyLegacyDirectory(
        Directory('${legacyRoot.path}${Platform.pathSeparator}boards'),
        Directory('${destination.path}${Platform.pathSeparator}boards'),
      );
      await _copyLegacyDirectory(
        Directory('${legacyRoot.path}${Platform.pathSeparator}backups'),
        Directory('${destination.path}${Platform.pathSeparator}backups'),
      );

      await marker.writeAsString(DateTime.now().toIso8601String());
    } catch (e) {
      debugPrint('legacy storage migration error: $e');
    }
  }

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
      final dir = await AppStorage.ensureRootDirectory();
      await _migrateLegacyWindowsData(dir);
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

      if (localToken.isEmpty) localToken = _generateToken();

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
    if (_isDesktop) {
      for (final b in boards) {
        for (final n in b.nodes) {
          if (n.deleted) continue;
          final code = n.scriptCode;
          if (code == null || code.isEmpty) continue;
          final p = await LuaPreviewCache.existingPath(n.id);
          if (p != null) { previewPaths[n.id] = p; } else { await _refreshPreview(n); }
        }
      }
    }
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

  Future<List<String>> getLocalIps() => ip_utils.getLocalIps();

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
      if (active != null) await _writeBoard(active);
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

  void setStatus(String id, String status) {
    final n = getNode(id);
    if (n == null || n.status == status) return;
    n.status = status;
    n.updatedAt = _now();
    touchBoard();
    save();
    notifyListeners();
  }

  void setDueDate(String id, DateTime? date) {
    final n = getNode(id);
    if (n == null) return;
    n.dueDate = date;
    n.updatedAt = _now();
    touchBoard();
    save();
    notifyListeners();
  }

  void setScript(String id, String? code, String? lang) {
    final n = getNode(id);
    if (n == null) return;
    n.scriptCode = code;
    n.scriptLanguage = lang;
    n.updatedAt = _now();
    touchBoard();
    save();
    notifyListeners();
    _refreshPreview(n);
  }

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
        cursor = map[cursor]?.groupId;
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
      collapsed: n.collapsed,
      dueDate: n.dueDate,
      scriptCode: n.scriptCode,
      scriptLanguage: n.scriptLanguage,
    );
    b.nodes.add(copy);
    b.updatedAt = _now();
    _invalidateCache();
    save();
    notifyListeners();
    if (copy.scriptCode != null && copy.scriptCode!.isNotEmpty) {
      _refreshPreview(copy);
    }
    return copy;
  }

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

  void removeAllEdgesOf(String id) {
    bool changed = false;
    for (final e in edges) {
      if (!e.deleted && (e.from == id || e.to == id)) {
        e.deleted = true;
        e.updatedAt = _now();
        changed = true;
      }
    }
    if (changed) {
      _invalidateCache();
      touchBoard();
      save();
      notifyListeners();
    }
  }

  void removeEdge(String edgeId) {
    for (final e in edges) {
      if (e.id == edgeId && !e.deleted) {
        e.deleted = true;
        e.updatedAt = _now();
        _invalidateCache();
        touchBoard();
        save();
        notifyListeners();
        return;
      }
    }
  }

  // ============ АВТОСОРТИРОВКА ============

  void _rememberPreLayout() {
    _preLayoutPositions ??= {
      for (final n in visibleNodes) n.id: Offset(n.x, n.y),
    };
  }

  void layoutGrid() {
    _rememberPreLayout();
    final childrenBy = <String, List<BoardNode>>{};
    for (final n in visibleNodes) {
      if (n.groupId != null) {
        (childrenBy[n.groupId!] ??= []).add(n);
      }
    }
    final roots = visibleNodes.where((n) => n.groupId == null).toList();

    const nodeW = 180.0, nodeH = 56.0;
    const colGap = 30.0, rowGap = 24.0, groupGap = 70.0;
    const padX = 100.0, padY = 100.0;

    double curX = padX;
    final now = _now();
    for (final root in roots) {
      final kids = childrenBy[root.id] ?? [];
      final cols = max(1, sqrt(kids.length).ceil());
      final groupW = max(nodeW, cols * nodeW + (cols - 1) * colGap);

      root.x = curX;
      root.y = padY;
      root.updatedAt = now;

      for (int i = 0; i < kids.length; i++) {
        final r = i ~/ cols;
        final c = i % cols;
        kids[i].x = curX + c * (nodeW + colGap);
        kids[i].y = padY + nodeH + rowGap + r * (nodeH + 12);
        kids[i].updatedAt = now;
      }

      curX += groupW + groupGap;
    }

    touchBoard();
    notifyListeners();
    save();
  }

  void layoutTree() {
    _rememberPreLayout();
    final childrenBy = <String, List<BoardNode>>{};
    for (final n in visibleNodes) {
      if (n.groupId != null) {
        (childrenBy[n.groupId!] ??= []).add(n);
      }
    }
    final roots = visibleNodes.where((n) => n.groupId == null).toList();

    const nodeW = 180.0;
    const stepX = 220.0, stepY = 90.0;
    const padX = 100.0, padY = 100.0;
    double cursor = padX;
    final now = _now();

    for (final root in roots) {
      final kids = childrenBy[root.id] ?? [];
      final groupW = max(nodeW, kids.length * stepX - 40);

      root.x = cursor + (groupW - nodeW) / 2;
      root.y = padY;
      root.updatedAt = now;

      for (int i = 0; i < kids.length; i++) {
        kids[i].x = cursor + i * stepX;
        kids[i].y = padY + stepY;
        kids[i].updatedAt = now;
      }
      cursor += groupW + 70;
    }

    touchBoard();
    notifyListeners();
    save();
  }

  void layoutReset() {
    final prev = _preLayoutPositions;
    if (prev == null) return;
    final now = _now();
    for (final n in visibleNodes) {
      final p = prev[n.id];
      if (p != null) {
        n.x = p.dx;
        n.y = p.dy;
        n.updatedAt = now;
      }
    }
    _preLayoutPositions = null;
    touchBoard();
    notifyListeners();
    save();
  }

  // ============ ДОСКИ ============

  BoardDoc createBoard(String name) {
    final doc = BoardDoc(id: _newBoardId(), name: name, updatedAt: _now());
    boards.add(doc);
    activeBoardId = doc.id;
    nodeSizes.clear();
    selectedNodeId = null;
    _preLayoutPositions = null;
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
    _preLayoutPositions = null;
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
    for (final n in doc.nodes) {
      previewPaths.remove(n.id);
      LuaPreviewCache.delete(n.id);
    }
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
    for (final n in b.nodes) {
      previewPaths.remove(n.id);
      LuaPreviewCache.delete(n.id);
    }
    b.nodes.clear();
    b.edges.clear();
    b.updatedAt = _now();
    selectedNodeId = null;
    _invalidateCache();
    save();
    notifyListeners();
  }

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
    previewPaths.remove(id);
    LuaPreviewCache.delete(id);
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

  Future<List<BoardDoc>> _readBoardsFromDisk() async {
    final dir = await _boardsDir();
    final result = <BoardDoc>[];
    if (!await dir.exists()) return result;
    await for (final ent in dir.list()) {
      if (ent is! File || !ent.path.endsWith('.json')) continue;
      try {
        final data = jsonDecode(await ent.readAsString()) as Map<String, dynamic>;
        result.add(BoardDoc.fromJson(data));
      } catch (_) {}
    }
    return result;
  }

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
    try {
      // На десктопе — читаем с диска напрямую (сервер сам пишет туда же)
      final isDesktop =
          Platform.isWindows || Platform.isLinux || Platform.isMacOS;

      if (isDesktop) {
        final diskBoards = await _readBoardsFromDisk();
        mergeBoardsFrom(diskBoards);
        await saveAll();
        return 'OK: ${visibleBoards.length} досок (с диска)';
      }

      // На мобильном — через HTTP к серверу ПК
      if (syncUrl.isEmpty || syncToken.isEmpty) return 'Не настроен адрес/токен';
      final remote = await pull(syncUrl, syncToken);
      final rList = (remote['boards'] ?? []) as List;
      final remoteBoards = rList
          .map((e) => BoardDoc.fromJson(e as Map<String, dynamic>))
          .toList();
      mergeBoardsFrom(remoteBoards);
      final payload = {'boards': boards.map((b) => b.toJson()).toList()};
      await push(syncUrl, syncToken, payload);
      await saveAll();
      return 'OK: ${visibleBoards.length} досок, на текущей ${activeNodes.length} узлов';
    } catch (e) {
      return 'Ошибка: $e';
    }
  }
}