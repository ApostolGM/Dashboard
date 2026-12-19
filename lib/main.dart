import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'core.dart';
import 'qr_page.dart';

void main() {
  runApp(const BoardApp());
}

class BoardApp extends StatelessWidget {
  const BoardApp({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF5A5A5A),
      brightness: Brightness.dark,
    ).copyWith(
      surface: const Color(0xFF1B1D22),
      onSurface: const Color(0xFFE6E8EC),
      primary: const Color(0xFF9EA4AE),
    );

    return MaterialApp(
      title: 'Доска',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFF15161A),
        dialogTheme: const DialogThemeData(
          backgroundColor: Color(0xFF22252C),
        ),
      ),
      home: const BoardScreen(),
    );
  }
}

enum SyncStatus { idle, syncing, success, error }

class BoardScreen extends StatefulWidget {
  const BoardScreen({super.key});

  @override
  State<BoardScreen> createState() => _BoardScreenState();
}

class _BoardScreenState extends State<BoardScreen> {
  final BoardState state = BoardState();
  final TransformationController _tc = TransformationController();
  SyncStatus _syncStatus = SyncStatus.idle;
  bool _centered = false;

  String? _dropTargetId;
  Set<String> _dragDescendants = {};

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    state.addListener(_onState);
    state.load().then((_) {
      if (mounted) _centerOnContent();
    });
    _tc.addListener(_onTc);
  }

  void _onState() => setState(() {});

  void _onTc() {
    final m = _tc.value;
    state.scale = m.getMaxScaleOnAxis();
    final t = m.getTranslation();
    state.pan = Offset(t.x, t.y);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    state.removeListener(_onState);
    _tc.removeListener(_onTc);
    _tc.dispose();
    super.dispose();
  }

  // ============ ГОРЯЧИЕ КЛАВИШИ ============

  bool _isTextInputFocused() {
    final focus = FocusManager.instance.primaryFocus;
    if (focus == null) return false;
    final ctx = focus.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _match(String action, KeyEvent e) {
    final combo = state.hotkeys[action];
    if (combo == null || combo.isEmpty) return false;
    return matchesCombo(e, combo);
  }

  bool _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;

    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return false;
    if (_isTextInputFocused()) return false;

    if (_match('escape', event)) {
      _handleEscape();
      return true;
    }

    final selId = state.selectedNodeId;
    if (selId != null) {
      final sel = state.getNode(selId);
      if (sel != null) {
        if (_match('edit', event)) {
          _editNode(sel);
          return true;
        }
        if (_match('duplicate', event)) {
          _duplicateSelected();
          return true;
        }
        if (_match('delete', event)) {
          _deleteSelected();
          return true;
        }
        if (_match('group_into', event)) {
          _showGroupPicker(sel);
          return true;
        }
        if (_match('ungroup', event)) {
          state.setGroup(sel.id, null);
          return true;
        }
        if (_match('toggle_collapse', event)) {
          if (state.childCount(sel.id) > 0) {
            state.toggleCollapse(sel.id);
            return true;
          }
        }
        if (_match('status_todo', event)) {
          state.setStatus(sel.id, 'todo');
          return true;
        }
        if (_match('status_doing', event)) {
          state.setStatus(sel.id, 'doing');
          return true;
        }
        if (_match('status_done', event)) {
          state.setStatus(sel.id, 'done');
          return true;
        }
      }
    }

    if (_match('search', event)) {
      _showSearch();
      return true;
    }
    if (_match('add_node', event)) {
      _pickTypeAndAdd();
      return true;
    }
    if (_match('link', event)) {
      state.toggleLinkMode();
      return true;
    }
    if (_match('sync', event)) {
      _sync();
      return true;
    }
    if (_match('fit', event)) {
      _fitToContent();
      return true;
    }

    return false;
  }

  void _deleteSelected() {
    final id = state.selectedNodeId;
    if (id == null) return;
    state.deleteNode(id);
    state.clearSelection();
  }

  void _duplicateSelected() {
    final id = state.selectedNodeId;
    if (id == null) return;
    final copy = state.duplicateNode(id);
    if (copy != null) state.selectNode(copy.id);
  }

  void _handleEscape() {
    if (state.linkMode) {
      state.toggleLinkMode();
      return;
    }
    if (state.selectedNodeId != null) {
      state.clearSelection();
    }
  }

  // ============ КАНВАС ============

  void _centerOnContent() {
    if (_centered) return;
    final nodes = state.visibleNodes;
    final size = MediaQuery.of(context).size;

    if (nodes.isEmpty) {
      _tc.value = Matrix4.identity();
      _centered = true;
      return;
    }

    double minX = nodes.first.x, minY = nodes.first.y;
    double maxX = nodes.first.x + 240, maxY = nodes.first.y + 90;

    for (final n in nodes) {
      final s = state.nodeSizes[n.id];
      final w = s?.width ?? 180;
      final h = s?.height ?? 64;
      if (n.x < minX) minX = n.x;
      if (n.y < minY) minY = n.y;
      if (n.x + w > maxX) maxX = n.x + w;
      if (n.y + h > maxY) maxY = n.y + h;
    }

    final contentW = maxX - minX;
    final contentH = maxY - minY;
    const padding = 130.0;
    final scale = math
        .min(
          (size.width - padding * 2) / contentW,
          (size.height - padding * 2) / contentH,
        )
        .clamp(0.1, 1.5);

    final cx = (minX + maxX) / 2;
    final cy = (minY + maxY) / 2;
    final tx = size.width / 2 - cx * scale;
    final ty = size.height / 2 - cy * scale;

    _tc.value = Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
    _centered = true;
  }

  void _fitToContent() {
    _centered = false;
    _centerOnContent();
  }

  void _fitAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitToContent();
    });
  }

  void _centerOnNode(BoardNode n) {
    final size = MediaQuery.of(context).size;
    final s = state.nodeSizes[n.id];
    final w = s?.width ?? 180;
    final h = s?.height ?? 64;
    final cx = n.x + w / 2;
    final cy = n.y + h / 2;
    const scale = 1.0;
    final tx = size.width / 2 - cx * scale;
    final ty = size.height / 2 - cy * scale;
    _tc.value = Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  // ============ DRAG-TO-GROUP ============

  void _updateDropTarget(BoardNode dragged, Offset globalPos) {
    final inv = Matrix4.inverted(_tc.value);
    final world = MatrixUtils.transformPoint(inv, globalPos);

    String? hit;
    for (final node in state.visibleNodes) {
      if (node.id == dragged.id) continue;
      if (node.id == dragged.groupId) continue;
      if (_dragDescendants.contains(node.id)) continue;

      final s = state.nodeSizes[node.id] ?? const Size(180, 64);
      final rect = Rect.fromLTWH(node.x, node.y, s.width, s.height);
      final inner = Rect.fromLTWH(
        rect.left + rect.width * 0.12,
        rect.top + rect.height * 0.12,
        rect.width * 0.76,
        rect.height * 0.76,
      );
      if (inner.contains(world)) {
        hit = node.id;
        break;
      }
    }

    if (hit != _dropTargetId) {
      setState(() => _dropTargetId = hit);
    }
  }

  void _finishDrag(BoardNode n) {
    final targetId = _dropTargetId;
    _dropTargetId = null;
    _dragDescendants = {};

    if (targetId != null && targetId != n.id && targetId != n.groupId) {
      state.setGroup(n.id, targetId);
    } else {
      setState(() {});
    }

    state.save();
  }

  // ============ ПОИСК ============

  Future<void> _showSearch() async {
    final result = await showDialog<BoardNode>(
      context: context,
      builder: (ctx) => _SearchDialog(state: state),
    );
    if (result == null || !mounted) return;
    final fresh = state.getNode(result.id);
    if (fresh == null) return;
    state.selectNode(fresh.id);
    _centerOnNode(fresh);
  }

  // ============ СИНК ============

  Future<void> _sync() async {
    if (state.syncUrl.isEmpty || state.syncToken.isEmpty) {
      _snack('Настрой адрес и токен в настройках');
      return;
    }

    setState(() => _syncStatus = SyncStatus.syncing);

    try {
      final msg = await state.syncNow(
        (u, t) async {
          final r = await http.get(
            Uri.parse('$u/boards'),
            headers: {'X-Auth-Token': t},
          );
          if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
          return jsonDecode(r.body) as Map<String, dynamic>;
        },
        (u, t, data) async {
          final r = await http.put(
            Uri.parse('$u/boards'),
            headers: {
              'X-Auth-Token': t,
              'Content-Type': 'application/json',
            },
            body: jsonEncode(data),
          );
          if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        },
      );

      if (msg.startsWith('Ошибка') || msg.contains('Не настроен')) {
        throw Exception(msg);
      }

      if (mounted) {
        setState(() => _syncStatus = SyncStatus.success);
        _snack(msg);
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) setState(() => _syncStatus = SyncStatus.idle);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _syncStatus = SyncStatus.error);
        _snack('Ошибка синхронизации: $e');
        Future.delayed(const Duration(seconds: 3), () {
          if (mounted) setState(() => _syncStatus = SyncStatus.idle);
        });
      }
    }
  }

  void _snack(String msg) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(msg, style: const TextStyle(color: Color(0xFFECEEF2))),
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xFF23262E),
      elevation: 8,
      margin: const EdgeInsets.only(left: 24, right: 24, bottom: 82),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF343844)),
      ),
      duration: const Duration(seconds: 2),
    ));
  }

  // ============ ДОБАВЛЕНИЕ / РЕДАКТИРОВАНИЕ ============

  Future<void> _pickTypeAndAdd() async {
    final size = MediaQuery.of(context).size;
    final types = state.theme.types;

    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF1E2127),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF3A3F4A),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ...types.map((t) => ListTile(
                    leading: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: t.color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(
                          color: t.color.withValues(alpha: 0.32),
                        ),
                      ),
                      child: Icon(t.icon, size: 17, color: t.color),
                    ),
                    title: Text(
                      t.label,
                      style: const TextStyle(
                        color: Color(0xFFE6E8EC),
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    onTap: () => Navigator.pop(ctx, t.key),
                  )),
            ],
          ),
        ),
      ),
    );

    if (chosen == null || !mounted) return;

    final cx = (size.width / 2 - state.pan.dx) / state.scale;
    final cy = (size.height / 2 - state.pan.dy) / state.scale;

    state.addNode(
      chosen,
      cx - 70 + (DateTime.now().microsecond % 50),
      cy - 26 + (DateTime.now().microsecond % 40),
    );
  }

  Future<void> _editNode(BoardNode n) async {
    final ctrl = TextEditingController(text: n.text);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Текст'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: null,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('OK'),
          ),
        ],
      ),
    );

    if (res != null && res.trim().isNotEmpty) {
      state.editNodeText(n.id, res.trim());
    }
  }

  // ============ BUILD ============

  @override
  Widget build(BuildContext context) {
    if (!state.loaded) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final bottomPad = MediaQuery.of(context).padding.bottom;

    return Scaffold(
      backgroundColor: const Color(0xFF15161A),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF181A20), Color(0xFF121318)],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(
                  painter: _GridPainter(controller: _tc),
                ),
              ),
            ),
            Positioned.fill(
              child: InteractiveViewer(
                transformationController: _tc,
                minScale: 0.1,
                maxScale: 3.0,
                boundaryMargin: const EdgeInsets.all(100000),
                clipBehavior: Clip.none,
                child: SizedBox(
                  width: 20000,
                  height: 20000,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      if (state.selectedNodeId != null) state.clearSelection();
                    },
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: EdgesPainter(state: state),
                          ),
                        ),
                        ...state.visibleNodes.map(_buildNode),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              left: 14,
              top: 14,
              child: _boardChip(),
            ),
            if (!state.linkMode && state.selectedNodeId != null)
              Positioned(
                left: 220,
                right: 80,
                top: 14,
                child: Center(child: _breadcrumbs()),
              ),
            Positioned(
              right: 16,
              bottom: 16 + bottomPad,
              child: _MiniMap(state: state, tc: _tc),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 16 + bottomPad,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xF217191E),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFF2D3139)),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black45,
                        blurRadius: 24,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _DockButton(
                        icon: Icons.add_rounded,
                        tip: _tipWithHotkey('Добавить', 'add_node'),
                        onTap: _pickTypeAndAdd,
                      ),
                      _DockButton(
                        icon: Icons.search_rounded,
                        tip: _tipWithHotkey('Поиск', 'search'),
                        onTap: _showSearch,
                      ),
                      _DockButton(
                        icon: Icons.link_rounded,
                        tip: _tipWithHotkey('Связать', 'link'),
                        active: state.linkMode,
                        onTap: () => state.toggleLinkMode(),
                      ),
                      _dockDivider(),
                      _syncBtn(),
                      _DockButton(
                        icon: Icons.center_focus_strong_rounded,
                        tip: _tipWithHotkey('Показать всё', 'fit'),
                        onTap: _fitToContent,
                      ),
                      _dockDivider(),
                      _DockButton(
                        icon: Icons.tune_rounded,
                        tip: 'Настройки синка',
                        onTap: () => _showSyncSettings(context),
                      ),
                      _DockButton(
                        icon: Icons.settings_outlined,
                        tip: 'Настройки',
                        onTap: () => _showSettings(context),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (state.linkMode)
              Positioned(
                top: 14,
                left: 0,
                right: 0,
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xF21B1D23),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF3A3F4B)),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black38,
                          blurRadius: 12,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.link_rounded,
                          size: 16,
                          color: Color(0xFFB0B7C3),
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Выбери две карточки',
                          style: TextStyle(
                            color: Color(0xFFE5E7EB),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _tipWithHotkey(String label, String action) {
    final hk = state.hotkeys[action];
    if (hk == null || hk.isEmpty) return label;
    return '$label ($hk)';
  }

  Widget _dockDivider() {
    return Container(
      width: 1,
      height: 22,
      margin: const EdgeInsets.symmetric(horizontal: 5),
      color: const Color(0xFF30343D),
    );
  }

  // ============ ХЛЕБНЫЕ КРОШКИ ============

  Widget _breadcrumbs() {
    final id = state.selectedNodeId;
    if (id == null) return const SizedBox.shrink();
    final node = state.getNode(id);
    if (node == null) return const SizedBox.shrink();

    final chain = <BoardNode>[node];
    String? cursor = node.groupId;
    final visited = <String>{};
    while (cursor != null) {
      if (!visited.add(cursor)) break;
      final p = state.getNode(cursor);
      if (p == null) break;
      chain.insert(0, p);
      cursor = p.groupId;
    }

    final boardName = state.activeBoard?.name ?? 'Доска';
    final children = <Widget>[];
    children.add(_crumb(boardName, null));
    for (final n in chain) {
      children.add(const Padding(
        padding: EdgeInsets.symmetric(horizontal: 2),
        child: Icon(
          Icons.chevron_right_rounded,
          size: 16,
          color: Color(0xFF4B5563),
        ),
      ));
      children.add(_crumb(n.text, n));
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xF217191E),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF2D3139)),
        boxShadow: const [
          BoxShadow(
            color: Colors.black38,
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  Widget _crumb(String label, BoardNode? node) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () {
        if (node == null) {
          state.clearSelection();
        } else {
          state.selectNode(node.id);
          _centerOnNode(node);
        }
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 150),
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: node == null
                  ? const Color(0xFF8B93A1)
                  : const Color(0xFFF1F3F5),
              fontSize: 12,
              fontWeight: node == null ? FontWeight.w500 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }

  // ============ ЧИП ДОСКИ / ШТОРКА ДОСОК ============

  Widget _boardChip() {
    final name = state.activeBoard?.name ?? 'Доска';
    return Material(
      color: const Color(0xF217191E),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: _showBoardsSheet,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF2D3139)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.layers_outlined,
                size: 16,
                color: Color(0xFF9CA3AF),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Color(0xFFE6E8EC),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.expand_more_rounded,
                size: 16,
                color: Color(0xFF6B7280),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _askBoardName({String? initial}) async {
    final ctrl = TextEditingController(text: initial ?? '');
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(initial == null ? 'Новая доска' : 'Переименовать'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Название'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (res == null || res.isEmpty) return null;
    return res;
  }

  Future<void> _showBoardsSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1E2127),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheet) {
            final list = state.visibleBoards;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Доски',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () async {
                              final name = await _askBoardName();
                              if (name == null) return;
                              state.createBoard(name);
                              if (ctx.mounted) Navigator.pop(ctx);
                              _fitAfterFrame();
                            },
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Новая'),
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        children: list.map((b) {
                          final isActive = b.id == state.activeBoardId;
                          final count =
                              b.nodes.where((n) => !n.deleted).length;
                          return ListTile(
                            leading: Icon(
                              isActive
                                  ? Icons.radio_button_checked_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              color: isActive
                                  ? const Color(0xFFE5E7EB)
                                  : const Color(0xFF6B7280),
                            ),
                            title: Text(
                              b.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '$count узлов',
                              style: const TextStyle(
                                color: Color(0xFF8B93A1),
                                fontSize: 12,
                              ),
                            ),
                            trailing: PopupMenuButton<String>(
                              icon: const Icon(
                                Icons.more_horiz_rounded,
                                color: Color(0xFF8B93A1),
                              ),
                              onSelected: (v) async {
                                if (v == 'rename') {
                                  final name =
                                      await _askBoardName(initial: b.name);
                                  if (name != null) {
                                    state.renameBoard(b.id, name);
                                    setSheet(() {});
                                  }
                                } else if (v == 'delete') {
                                  final ok = await showDialog<bool>(
                                    context: ctx,
                                    builder: (c) => AlertDialog(
                                      title: Text('Удалить «${b.name}»?'),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(c, false),
                                          child: const Text('Нет'),
                                        ),
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(c, true),
                                          child: const Text('Да'),
                                        ),
                                      ],
                                    ),
                                  );
                                  if (ok == true) {
                                    state.deleteBoard(b.id);
                                    setSheet(() {});
                                    _fitAfterFrame();
                                  }
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'rename',
                                  child: Text('Переименовать'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Удалить'),
                                ),
                              ],
                            ),
                            onTap: () {
                              state.switchBoard(b.id);
                              Navigator.pop(ctx);
                              _fitAfterFrame();
                            },
                          );
                        }).toList(),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ============ ИКОНКА СИНКА ============

  Widget _syncBtn() {
    IconData icon;
    Color color;

    switch (_syncStatus) {
      case SyncStatus.idle:
        icon = Icons.cloud_download_outlined;
        color = const Color(0xFFB0B7C3);
        break;
      case SyncStatus.syncing:
        icon = Icons.cloud_sync_rounded;
        color = Colors.white;
        break;
      case SyncStatus.success:
        icon = Icons.cloud_done_rounded;
        color = const Color(0xFF7DD3A0);
        break;
      case SyncStatus.error:
        icon = Icons.cloud_off_rounded;
        color = const Color(0xFFEF8A8A);
        break;
    }

    return _DockButton(
      icon: icon,
      tip: _tipWithHotkey('Синхронизация', 'sync'),
      onTap: _sync,
      color: color,
    );
  }

  // ============ УЗЛЫ ============

   Widget _buildNode(BoardNode n) {
    final def = state.theme.getType(n.type) ?? state.theme.fallbackType;
    final selected =
        state.selectedForLink == n.id || state.selectedNodeId == n.id;
    final isDropTarget = _dropTargetId == n.id;
    final childCount = state.childCount(n.id);

    return Positioned(
      key: ValueKey(n.id),
      left: n.x,
      top: n.y,
      child: Listener(
        onPointerDown: (_) {
          if (state.linkMode) return;
          state.selectNode(n.id);
        },
        child: GestureDetector(
          onPanStart: state.linkMode
              ? null
              : (_) {
                  _dragDescendants =
                      state.descendantsOf(n.id).map((e) => e.id).toSet();
                },
          onPanUpdate: state.linkMode
              ? null
              : (d) {
                  state.moveNodeWithChildren(n.id, d.delta.dx, d.delta.dy);
                  _updateDropTarget(n, d.globalPosition);
                },
          onPanEnd: state.linkMode ? null : (_) => _finishDrag(n),
          onPanCancel: () {
            if (_dropTargetId != null) {
              setState(() => _dropTargetId = null);
            }
            _dragDescendants = {};
          },
          onTap: state.linkMode ? () => state.selectForLink(n.id) : null,
          onDoubleTap: state.linkMode ? null : () => _editNode(n),
          onLongPressStart: state.linkMode
              ? null
              : (d) => _showNodeContextMenu(n, d.globalPosition),
          onSecondaryTapDown: state.linkMode
              ? null
              : (d) => _showNodeContextMenu(n, d.globalPosition),
          child: _NodeCard(
            node: n,
            def: def,
            selected: selected,
            state: state,
            isDropTarget: isDropTarget,
            childCount: childCount,
          ),
        ),
      ),
    );
  }

  Widget _menuItem(String label, String action) {
    final shortcut = state.hotkeys[action];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label),
        if (shortcut != null && shortcut.isNotEmpty) ...[
          const SizedBox(width: 24),
          Text(
            shortcut,
            style: const TextStyle(
              color: Color(0xFF7A8190),
              fontSize: 12,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _showNodeContextMenu(BoardNode n, Offset globalPos) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final localPos = overlay.globalToLocal(globalPos);

    final items = <PopupMenuEntry<String>>[];
    items.add(PopupMenuItem(
      value: 'edit',
      child: _menuItem('Редактировать', 'edit'),
    ));
    items.add(PopupMenuItem(
      value: 'link',
      child: _menuItem('Связать', 'link'),
    ));
    items.add(PopupMenuItem(
      value: 'duplicate',
      child: _menuItem('Дублировать', 'duplicate'),
    ));

    if (state.childCount(n.id) > 0) {
      items.add(PopupMenuItem(
        value: 'toggle_collapse',
        child: _menuItem(n.collapsed ? 'Развернуть' : 'Свернуть', 'toggle_collapse'),
      ));
    }

    if (n.groupId != null) {
      items.add(PopupMenuItem(
        value: 'ungroup',
        child: _menuItem('Убрать из группы', 'ungroup'),
      ));
    }

    final others = state.activeNodes.where((o) => o.id != n.id).toList();
    if (others.isNotEmpty) {
      items.add(PopupMenuItem(
        value: 'group_into',
        child: _menuItem('В группу...', 'group_into'),
      ));
    }

    items.add(const PopupMenuDivider());

    items.add(PopupMenuItem(
      value: 'status_todo',
      child: _statusMenuItem(
        'Запланировано',
        const Color(0xFF9CA3AF),
        n.status == 'todo',
        'status_todo',
      ),
    ));
    items.add(PopupMenuItem(
      value: 'status_doing',
      child: _statusMenuItem(
        'В работе',
        const Color(0xFFD4A44C),
        n.status == 'doing',
        'status_doing',
      ),
    ));
    items.add(PopupMenuItem(
      value: 'status_done',
      child: _statusMenuItem(
        'Готово',
        const Color(0xFF6CB26C),
        n.status == 'done',
        'status_done',
      ),
    ));

    items.add(const PopupMenuDivider());
    items.add(PopupMenuItem(
      value: 'delete',
      child: _menuItem('Удалить', 'delete'),
    ));

    final res = await showMenu<String>(
      context: context,
      color: const Color(0xFF22252C),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF343844)),
      ),
      position: RelativeRect.fromLTRB(
        localPos.dx, localPos.dy, localPos.dx, localPos.dy,
      ),
      items: items,
    );
    if (res == null || !mounted) return;

    switch (res) {
      case 'edit':
        await _editNode(n);
        break;
      case 'link':
        if (!state.linkMode) state.toggleLinkMode();
        state.selectForLink(n.id);
        break;
      case 'duplicate':
        final copy = state.duplicateNode(n.id);
        if (copy != null) state.selectNode(copy.id);
        break;
      case 'toggle_collapse':
        state.toggleCollapse(n.id);
        break;
      case 'ungroup':
        state.setGroup(n.id, null);
        break;
      case 'group_into':
        await _showGroupPicker(n);
        break;
      case 'status_todo':
        state.setStatus(n.id, 'todo');
        break;
      case 'status_doing':
        state.setStatus(n.id, 'doing');
        break;
      case 'status_done':
        state.setStatus(n.id, 'done');
        break;
      case 'delete':
        await _confirmDelete(n);
        break;
    }
  }

  Widget _statusMenuItem(
    String label,
    Color color,
    bool active,
    String action,
  ) {
    final shortcut = state.hotkeys[action];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 9, color: color),
        const SizedBox(width: 8),
        Text(label),
        if (active)
          const Padding(
            padding: EdgeInsets.only(left: 8),
            child: Icon(Icons.check_rounded, size: 14),
          ),
        if (shortcut != null && shortcut.isNotEmpty) ...[
          const SizedBox(width: 20),
          Text(
            shortcut,
            style: const TextStyle(
              color: Color(0xFF7A8190),
              fontSize: 12,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _showGroupPicker(BoardNode n) async {
    final all = state.visibleNodes.where((o) => o.id != n.id).toList();
    final candidates = <BoardNode>[];
    for (final o in all) {
      bool isDescendant = false;
      String? cursor = o.groupId;
      final visited = <String>{};
      while (cursor != null) {
        if (cursor == n.id) {
          isDescendant = true;
          break;
        }
        if (!visited.add(cursor)) break;
        cursor = state.getNode(cursor)?.groupId;
      }
      if (!isDescendant) candidates.add(o);
    }

    if (candidates.isEmpty) {
      _snack('Нет других узлов для группировки');
      return;
    }

    final searchCtrl = TextEditingController();

    final selected = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final query = searchCtrl.text.toLowerCase();
          final filtered = query.isEmpty
              ? candidates
              : candidates
                  .where((c) => c.text.toLowerCase().contains(query))
                  .toList();
          return AlertDialog(
            title: const Text('В группу к...'),
            content: SizedBox(
              width: 320,
              height: 420,
              child: Column(
                children: [
                  TextField(
                    controller: searchCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: 'Поиск...',
                      prefixIcon: Icon(Icons.search_rounded),
                    ),
                    onChanged: (_) => setDlg(() {}),
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: filtered.isEmpty
                        ? const Center(child: Text('Ничего не найдено'))
                        : ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (_, i) => ListTile(
                              title: Text(
                                filtered[i].text,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () =>
                                  Navigator.pop(ctx, filtered[i].id),
                            ),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена'),
              ),
            ],
          );
        },
      ),
    );

    if (selected != null) {
      state.setGroup(n.id, selected);
    }
  }

  Future<void> _confirmDelete(BoardNode n) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить?'),
        content: Text(n.text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Нет'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Да'),
          ),
        ],
      ),
    );

    if (ok == true) state.deleteNode(n.id);
  }

  // ============ ОБНОВЛЕНИЕ APK ============

  Future<void> _downloadAndInstallUpdate(String url, String token) async {
    try {
      final base = url.endsWith('/')
          ? url.substring(0, url.length - 1)
          : url;
      final full = Uri.parse('$base/update.apk');
      _snack('Скачиваю update.apk...');

      final r = await http.get(
        full,
        headers: {'X-Auth-Token': token},
      );

      if (r.statusCode != 200) {
        _snack('Не удалось скачать: HTTP ${r.statusCode}');
        return;
      }

      final tmp = await getTemporaryDirectory();
      final file = File('${tmp.path}/update.apk');
      await file.writeAsBytes(r.bodyBytes, flush: true);

      final result = await OpenFilex.open(
        file.path,
        type: 'application/vnd.android.package-archive',
      );

      if (mounted && result.type != ResultType.done) {
        _snack('Установщик: ${result.message}');
      }
    } catch (e) {
      _snack('Ошибка обновления: $e');
    }
  }

  bool _isValidIPv4(String s) {
    final parts = s.split('.');
    if (parts.length != 4) return false;
    for (final p in parts) {
      if (p.isEmpty) return false;
      final n = int.tryParse(p);
      if (n == null || n < 0 || n > 255) return false;
    }
    return true;
  }

  // ============ НАСТРОЙКИ СИНКА ============

  Future<void> _showSyncSettings(BuildContext context) async {
    final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
        Theme.of(context).platform == TargetPlatform.linux ||
        Theme.of(context).platform == TargetPlatform.macOS;

    final detectedIps = isDesktop ? await state.getLocalIps() : <String>[];

    if (!mounted) return;

    if (!context.mounted) return;

    final ipCtrl = TextEditingController(text: state.syncIp);
    final tokenCtrl = TextEditingController(text: state.syncToken);
    String? ipError;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Синхронизация'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isDesktop) ...[
                  ElevatedButton.icon(
                    icon: const Icon(Icons.qr_code_rounded),
                    label: const Text('Показать QR для телефона'),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      if (!mounted) return;
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => QrPage(state: state),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.folder_open_rounded),
                    label: const Text('Открыть папку для update.apk'),
                    onPressed: () async {
                      final dir = await state.getDataDir();
                      if (Platform.isWindows) {
                        await Process.start('explorer', [dir.path]);
                      }
                      if (ctx.mounted) {
                        _snack('Положи APK сюда как update.apk: ${dir.path}');
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  if (detectedIps.isNotEmpty) ...[
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'IPv4 этого ПК:',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: detectedIps
                          .map((ip) => ActionChip(
                                label: Text(ip),
                                onPressed: () {
                                  ipCtrl.text = ip;
                                  setDlg(() => ipError = null);
                                },
                              ))
                          .toList(),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
                if (!isDesktop) ...[
                  ElevatedButton.icon(
                    icon: const Icon(Icons.qr_code_scanner_rounded),
                    label: const Text('Сканировать QR с ПК'),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      final result = await Navigator.push<String>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const QrScanPage(),
                        ),
                      );
                      if (!mounted) return;
                      if (result != null) _applyQr(result);
                    },
                  ),
                  const SizedBox(height: 8),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.system_update_rounded),
                    label: const Text('Обновить приложение (APK)'),
                    onPressed: () async {
                      final ip = ipCtrl.text.trim();
                      final t = tokenCtrl.text.trim();
                      Navigator.pop(ctx);

                      if (!_isValidIPv4(ip) || t.isEmpty) {
                        _snack('Сначала укажи корректный IP и токен ПК');
                        return;
                      }

                      await _downloadAndInstallUpdate('http://$ip:8765', t);
                    },
                  ),
                  const SizedBox(height: 12),
                ],
                TextField(
                  controller: ipCtrl,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'IPv4 сервера',
                    hintText: '192.168.1.42',
                    errorText: ipError,
                  ),
                  onChanged: (v) {
                    if (ipError != null) {
                      setDlg(() => ipError =
                          _isValidIPv4(v.trim()) ? null : 'Неверный IPv4');
                    }
                  },
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: tokenCtrl,
                  decoration: const InputDecoration(labelText: 'Токен'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена'),
            ),
            TextButton(
              onPressed: () {
                final ip = ipCtrl.text.trim();
                if (!_isValidIPv4(ip)) {
                  setDlg(() => ipError = 'Неверный IPv4');
                  return;
                }
                state.setSync('http://$ip:8765', tokenCtrl.text.trim());
                Navigator.pop(ctx);
              },
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
  }

  void _applyQr(String payload) {
    try {
      final uri = Uri.parse(payload);
      final url = uri.queryParameters['url'];
      final token = uri.queryParameters['token'];

      if (url != null && token != null) {
        state.setSync(url, token);
        _snack('Адрес и токен применены');
      }
    } catch (e) {
      _snack('Ошибка QR: $e');
    }
  }

  // ============ НАСТРОЙКИ ============

  Future<void> _showSettings(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1E2127),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Тема',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              RadioGroup<String>(
                groupValue: state.theme.id,
                onChanged: (v) {
                  if (v == null) return;
                  final t = allThemes.firstWhere((t) => t.id == v);
                  state.setTheme(t);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: Column(
                  children: allThemes
                      .map((t) => RadioListTile<String>(
                            value: t.id,
                            title: Text(t.name),
                          ))
                      .toList(),
                ),
              ),
              const Divider(height: 32),
              ListTile(
                leading: const Icon(Icons.keyboard_outlined),
                title: const Text('Горячие клавиши'),
                subtitle: const Text(
                  'Настроить бинды действий',
                  style: TextStyle(
                    color: Color(0xFF8B93A1),
                    fontSize: 12,
                  ),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _showHotkeysDialog(context);
                },
              ),
              ListTile(
                leading: const Icon(Icons.copy_rounded),
                title: const Text('Экспорт доски в JSON (в буфер)'),
                onTap: () async {
                  final data = {
                    'nodes': state.nodes.map((n) => n.toJson()).toList(),
                    'edges': state.edges.map((e) => e.toJson()).toList(),
                  };
                  await Clipboard.setData(
                    ClipboardData(text: jsonEncode(data)),
                  );
                  _snack('Скопировано');
                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: const Icon(Icons.paste_rounded),
                title: const Text('Импорт JSON в текущую доску'),
                onTap: () async {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  if (data?.text == null) return;

                  try {
                    final parsed =
                        jsonDecode(data!.text!) as Map<String, dynamic>;
                    state.applyJson(parsed);
                    await state.save();
                    _snack('Импортировано');
                    _fitAfterFrame();
                  } catch (e) {
                    _snack('Ошибка: $e');
                  }

                  if (ctx.mounted) Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_forever_rounded,
                  color: Color(0xFFEF8A8A),
                ),
                title: const Text('Очистить текущую доску'),
                onTap: () async {
                  final ok = await showDialog<bool>(
                    context: ctx,
                    builder: (c) => AlertDialog(
                      title: const Text('Удалить всё на этой доске?'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('Нет'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('Да'),
                        ),
                      ],
                    ),
                  );

                  if (ok == true) {
                    state.clearCurrentBoard();
                    if (ctx.mounted) Navigator.pop(ctx);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showHotkeysDialog(BuildContext context) async {
    const actions = [
      ('search', 'Поиск'),
      ('add_node', 'Добавить узел'),
      ('link', 'Режим связывания'),
      ('sync', 'Синхронизация'),
      ('fit', 'Показать всё'),
      ('edit', 'Редактировать выбранный'),
      ('duplicate', 'Дублировать выбранный'),
      ('delete', 'Удалить выбранный'),
      ('group_into', 'В группу...'),
      ('ungroup', 'Убрать из группы'),
      ('toggle_collapse', 'Свернуть/развернуть'),
      ('status_todo', 'Статус: Запланировано'),
      ('status_doing', 'Статус: В работе'),
      ('status_done', 'Статус: Готово'),
      ('escape', 'Снять выделение / Esc'),
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: const Text('Горячие клавиши'),
          content: SizedBox(
            width: 420,
            height: 520,
            child: ListView(
              children: actions.map((a) {
                final id = a.$1;
                final title = a.$2;
                final combo = state.hotkeys[id] ?? '';
                return ListTile(
                  dense: true,
                  title: Text(title),
                  trailing: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () async {
                      final newCombo = await showDialog<String>(
                        context: ctx,
                        builder: (_) =>
                            _HotkeyCaptureDialog(actionTitle: title),
                      );
                      if (newCombo != null) {
                        state.setHotkey(id, newCombo);
                        setDlg(() {});
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2A2E37),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF3A3F4A)),
                      ),
                      child: Text(
                        combo.isEmpty ? '—' : combo,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                state.resetHotkeys();
                setDlg(() {});
              },
              child: const Text('Сбросить'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Готово'),
            ),
          ],
        ),
      ),
    );
  }
}

// ============ ДИАЛОГ ЗАХВАТА ХОТКЕЯ ============

class _HotkeyCaptureDialog extends StatelessWidget {
  final String actionTitle;
  const _HotkeyCaptureDialog({required this.actionTitle});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Назначить: $actionTitle'),
      content: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent) {
            final combo = comboFromEvent(event);
            if (combo.isNotEmpty) {
              if (combo == 'ESCAPE') {
                Navigator.pop(context);
                return KeyEventResult.handled;
              }
              Navigator.pop(context, combo);
              return KeyEventResult.handled;
            }
          }
          return KeyEventResult.ignored;
        },
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Нажмите новое сочетание клавиш...'),
            SizedBox(height: 12),
            Text(
              'Esc — отмена',
              style: TextStyle(color: Color(0xFF8B93A1), fontSize: 12),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отмена'),
        ),
      ],
    );
  }
}

// ============ СЕТКА ФОНА ============

class _GridPainter extends CustomPainter {
  final TransformationController controller;

  _GridPainter({required this.controller}) : super(repaint: controller);

  @override
  void paint(Canvas canvas, Size size) {
    final m = controller.value;
    final scale = m.getMaxScaleOnAxis();
    if (scale <= 0) return;
    final t = m.getTranslation();
    final tx = t.x;
    final ty = t.y;

    final left = -tx / scale;
    final top = -ty / scale;
    final right = (size.width - tx) / scale;
    final bottom = (size.height - ty) / scale;

    double step = 64.0;
    while (step * scale < 34 && step < 8192) {
      step *= 2;
    }
    while (step * scale > 150 && step > 8) {
      step /= 2;
    }

    final startX = (left / step).floorToDouble() * step;
    final startY = (top / step).floorToDouble() * step;

    final dotPaint = Paint()..color = const Color(0xFF2B2E37);
    final majorPaint = Paint()..color = const Color(0xFF3A3F4C);

    final ix0 = (startX / step).round();
    final iy0 = (startY / step).round();

    int ix = ix0;
    for (double wx = startX; wx <= right + step; wx += step, ix++) {
      int iy = iy0;
      for (double wy = startY; wy <= bottom + step; wy += step, iy++) {
        final sx = wx * scale + tx;
        final sy = wy * scale + ty;
        if (sx < -4 || sx > size.width + 4 || sy < -4 || sy > size.height + 4) {
          continue;
        }
        final isMajor = ix % 4 == 0 && iy % 4 == 0;
        canvas.drawCircle(
          Offset(sx, sy),
          isMajor ? 1.5 : 1.0,
          isMajor ? majorPaint : dotPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) => false;
}

// ============ КНОПКА ДОКА ============

class _DockButton extends StatefulWidget {
  final IconData icon;
  final String tip;
  final VoidCallback onTap;
  final bool active;
  final Color? color;

  const _DockButton({
    required this.icon,
    required this.tip,
    required this.onTap,
    this.active = false,
    this.color,
  });

  @override
  State<_DockButton> createState() => _DockButtonState();
}

class _DockButtonState extends State<_DockButton> {
  bool _hover = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final isActive = widget.active || _pressed;
    final fg = widget.color ??
        (isActive
            ? Colors.white
            : (_hover ? Colors.white : const Color(0xFFB0B7C3)));

    return Tooltip(
      message: widget.tip,
      waitDuration: const Duration(milliseconds: 350),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() {
          _hover = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: isActive
                  ? Colors.white.withValues(alpha: 0.12)
                  : (_hover
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.transparent),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: isActive
                    ? Colors.white.withValues(alpha: 0.28)
                    : Colors.transparent,
                width: 1,
              ),
            ),
            child: Icon(widget.icon, size: 20, color: fg),
          ),
        ),
      ),
    );
  }
}

// ============ ДИАЛОГ ПОИСКА ============

class _SearchDialog extends StatefulWidget {
  final BoardState state;
  const _SearchDialog({required this.state});

  @override
  State<_SearchDialog> createState() => _SearchDialogState();
}

class _SearchDialogState extends State<_SearchDialog> {
  final ctrl = TextEditingController();
  String query = '';

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final all = widget.state.activeNodes;
    final q = query.toLowerCase();
    final filtered = q.isEmpty
        ? all
        : all.where((n) => n.text.toLowerCase().contains(q)).toList();

    return AlertDialog(
      title: const Text('Поиск'),
      content: SizedBox(
        width: 360,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                hintText: 'Что ищем?',
                prefixIcon: Icon(Icons.search_rounded),
              ),
              onChanged: (v) => setState(() => query = v),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(q.isEmpty ? 'Нет узлов' : 'Ничего не найдено'),
                    )
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final n = filtered[i];
                        final hasParent = n.groupId != null;
                        return ListTile(
                          title: Text(n.text, overflow: TextOverflow.ellipsis),
                          subtitle: hasParent
                              ? const Text(
                                  'в группе',
                                  style: TextStyle(
                                    color: Color(0xFF8B93A1),
                                    fontSize: 12,
                                  ),
                                )
                              : null,
                          onTap: () => Navigator.pop(context, n),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Закрыть'),
        ),
      ],
    );
  }
}

// ============ МИНИ-КАРТА ============

class _MiniMap extends StatelessWidget {
  final BoardState state;
  final TransformationController tc;

  const _MiniMap({required this.state, required this.tc});

  void _jumpTo(
    BuildContext context,
    Offset local,
    double minX,
    double minY,
    double scale,
    double ox,
    double oy,
  ) {
    final worldX = minX + (local.dx - ox) / scale;
    final worldY = minY + (local.dy - oy) / scale;
    final screen = MediaQuery.sizeOf(context);
    final viewScale = tc.value.getMaxScaleOnAxis().clamp(0.35, 1.8).toDouble();
    final tx = screen.width / 2 - worldX * viewScale;
    final ty = screen.height / 2 - worldY * viewScale;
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
    double minX = nodes.first.x;
    double minY = nodes.first.y;
    double maxX = nodes.first.x + firstSize.width;
    double maxY = nodes.first.y + firstSize.height;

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

    final screenSize = MediaQuery.sizeOf(context);

    return Tooltip(
      message: 'Мини-карта — клик для перехода',
      waitDuration: const Duration(milliseconds: 500),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanDown: (d) => _jumpTo(
          context, d.localPosition, minX, minY, scale, ox, oy,
        ),
        onPanUpdate: (d) => _jumpTo(
          context, d.localPosition, minX, minY, scale, ox, oy,
        ),
        child: Container(
          width: mapW,
          height: mapH,
          decoration: BoxDecoration(
            color: const Color(0xF2141519),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF2D3139)),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 16,
                offset: Offset(0, 6),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: CustomPaint(
              size: const Size(mapW, mapH),
              painter: _MiniMapPainter(
                tc: tc,
                nodes: nodes,
                nodeSizes: state.nodeSizes,
                theme: state.theme,
                minX: minX,
                minY: minY,
                scale: scale,
                ox: ox,
                oy: oy,
                mapW: mapW,
                mapH: mapH,
                screenSize: screenSize,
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
  final Size screenSize;

  _MiniMapPainter({
    required this.tc,
    required this.nodes,
    required this.nodeSizes,
    required this.theme,
    required this.minX,
    required this.minY,
    required this.scale,
    required this.ox,
    required this.oy,
    required this.mapW,
    required this.mapH,
    required this.screenSize,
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
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, y, w, h),
          const Radius.circular(2.5),
        ),
        Paint()..color = c.withValues(alpha: 0.82),
      );
    }

    final m = tc.value;
    final viewScale = m.getMaxScaleOnAxis();
    if (viewScale <= 0) return;
    final t = m.getTranslation();
    final vxWorld = -t.x / viewScale;
    final vyWorld = -t.y / viewScale;
    final vwWorld = screenSize.width / viewScale;
    final vhWorld = screenSize.height / viewScale;

    final vx = ox + (vxWorld - minX) * scale;
    final vy = oy + (vyWorld - minY) * scale;
    final vw = vwWorld * scale;
    final vh = vhWorld * scale;

    final rect = Rect.fromLTWH(vx, vy, vw, vh);

    canvas.drawRect(
      rect,
      Paint()..color = Colors.white.withValues(alpha: 0.05),
    );
    canvas.drawRect(
      rect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniMapPainter old) => true;
}

// ============ QR-СКАНЕР ============

class QrScanPage extends StatefulWidget {
  const QrScanPage({super.key});

  @override
  State<QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<QrScanPage> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Сканировать QR')),
      body: MobileScanner(
        onDetect: (capture) {
          if (_handled) return;
          final barcodes = capture.barcodes;
          if (barcodes.isEmpty) return;

          final raw = barcodes.first.rawValue;
          if (raw != null) {
            _handled = true;
            Navigator.pop(context, raw);
          }
        },
      ),
    );
  }
}

// ============ КАРТОЧКА УЗЛА ============

class _NodeCard extends StatefulWidget {
  final BoardNode node;
  final NodeTypeDef def;
  final bool selected;
  final BoardState state;
  final bool isDropTarget;
  final int childCount;

  const _NodeCard({
    required this.node,
    required this.def,
    required this.selected,
    required this.state,
    required this.childCount,
    this.isDropTarget = false,
  });

  @override
  State<_NodeCard> createState() => _NodeCardState();
}

class _NodeCardState extends State<_NodeCard> {
  bool _hover = false;

  void _reportSize() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final box = context.findRenderObject() as RenderBox?;
      if (box != null) {
        final newSize = box.size;
        final cur = widget.state.nodeSizes[widget.node.id];

        if (cur == null ||
            (cur.width - newSize.width).abs() > 0.5 ||
            (cur.height - newSize.height).abs() > 0.5) {
          widget.state.nodeSizes[widget.node.id] = newSize;
          widget.state.refresh();
        }
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _reportSize();
  }

  @override
  void didUpdateWidget(covariant _NodeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reportSize();
  }

  @override
  Widget build(BuildContext context) {
    final def = widget.def;

    final accent = widget.node.color != null
        ? Color(widget.node.color!)
        : def.color;

    Color borderColor;
    double borderWidth;
    List<BoxShadow> shadows;

    if (widget.isDropTarget) {
      borderColor = Colors.white;
      borderWidth = 2.5;
      shadows = [
        BoxShadow(
          color: Colors.white.withValues(alpha: 0.32),
          blurRadius: 18,
          spreadRadius: 1,
        ),
        const BoxShadow(
          color: Colors.black45,
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ];
    } else if (widget.selected) {
      borderColor = const Color(0xFFE5E7EB);
      borderWidth = 2.0;
      shadows = [
        BoxShadow(
          color: Colors.white.withValues(alpha: 0.10),
          blurRadius: 14,
        ),
        const BoxShadow(
          color: Colors.black45,
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ];
    } else if (_hover) {
      borderColor = const Color(0xFF5B6272);
      borderWidth = 1.5;
      shadows = const [
        BoxShadow(
          color: Colors.black45,
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ];
    } else {
      borderColor = const Color(0xFF343844);
      borderWidth = 1.0;
      shadows = const [
        BoxShadow(
          color: Colors.black38,
          blurRadius: 10,
          offset: Offset(0, 3),
        ),
      ];
    }

    final bgColors = _hover || widget.selected || widget.isDropTarget
        ? const [Color(0xFF2A2E37), Color(0xFF22252C)]
        : const [Color(0xFF252830), Color(0xFF1E2127)];

    Color? statusColor;
    if (widget.node.status == 'doing') statusColor = const Color(0xFFD4A44C);
    if (widget.node.status == 'done') statusColor = const Color(0xFF6CB26C);

    final hasChildren = widget.childCount > 0;
    final tooltipText = hasChildren
        ? widget.state.childrenOf(widget.node.id).take(5).map((c) => c.text).join(', ') +
            (widget.childCount > 5 ? '...' : '')
        : '';

    return MouseRegion(
      cursor: widget.state.linkMode
          ? SystemMouseCursors.click
          : SystemMouseCursors.grab,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        constraints: const BoxConstraints(maxWidth: 250),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: bgColors,
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: borderColor,
            width: borderWidth,
          ),
          boxShadow: shadows,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hasChildren)
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.state.linkMode
                    ? null
                    : () => widget.state.toggleCollapse(widget.node.id),
                child: Container(
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.only(right: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.04),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  alignment: Alignment.center,
                  child: AnimatedRotation(
                    turns: widget.node.collapsed ? -0.25 : 0,
                    duration: const Duration(milliseconds: 150),
                    curve: Curves.easeOut,
                    child: const Icon(
                      Icons.expand_more_rounded,
                      size: 18,
                      color: Color(0xFF9CA3AF),
                    ),
                  ),
                ),
              ),
            SizedBox(
              width: 32,
              height: 32,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(
                        color: accent.withValues(alpha: 0.32),
                        width: 1,
                      ),
                    ),
                    child: Icon(
                      def.icon,
                      size: 17,
                      color: accent,
                    ),
                  ),
                  if (statusColor != null)
                    Positioned(
                      right: -3,
                      top: -3,
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: statusColor,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: const Color(0xFF20232A),
                            width: 2,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: statusColor.withValues(alpha: 0.45),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                widget.node.text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFFEAECEF),
                  fontWeight: FontWeight.w500,
                  fontSize: 14,
                  height: 1.25,
                ),
              ),
            ),
            if (hasChildren)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Tooltip(
                  message: tooltipText,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '${widget.childCount}',
                      style: const TextStyle(
                        color: Color(0xFF9CA3AF),
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}