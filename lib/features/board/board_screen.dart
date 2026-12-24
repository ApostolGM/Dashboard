import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../../core/board_state.dart';
import '../../core/hotkeys.dart';
import '../../core/models.dart';
import '../boards/boards_sheet.dart';
import '../lua3d/lua_editor_dialog.dart';
import '../search/search_dialog.dart';
import '../settings/settings_sheet.dart';
import '../splash/splash_screen.dart';
import '../splash/splash_sound.dart';
import '../sync/sync_ui.dart';
import '../timeline/timeline_view.dart';
import 'board_camera.dart';
import 'board_dialogs.dart';
import 'board_painters.dart';
import 'breadcrumbs.dart';
import 'dock_button.dart';
import 'minimap.dart';
import 'node_card.dart';

enum SyncStatus { idle, syncing, success, error }

class BoardScreen extends StatefulWidget {
  const BoardScreen({super.key});

  @override
  State<BoardScreen> createState() => _BoardScreenState();
}

class _BoardScreenState extends State<BoardScreen> {
  final BoardState state = BoardState();
  final BoardCamera _camera = BoardCamera();
  final GlobalKey _boardViewportKey = GlobalKey();
  Offset _gestureAnchorWorld = Offset.zero;
  double _gestureStartScale = 1.0;
  Offset _trackpadStartPosition = Offset.zero;
  Offset _trackpadAnchorWorld = Offset.zero;
  double _trackpadStartScale = 1.0;
  SyncStatus _syncStatus = SyncStatus.idle;
  bool _centered = false;
  String? _dropTargetId;
  Set<String> _dragDescendants = {};
  Set<String> _draggingNodeIds = {};
  Offset _lastNodeDragWorld = Offset.zero;
  Timer? _syncTimer;

  static bool _splashShownThisSession = false;
  bool _showIntro = false;

  void _maybeShowIntro() {
    if (_splashShownThisSession) return;
    _splashShownThisSession = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _showIntro = true);
    });
  }

  void _startSplash() {
    setState(() => _showIntro = false);
    Navigator.of(context).push(PageRouteBuilder(
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, __, ___) => const SplashScreen(overlay: true),
      transitionsBuilder: (_, anim, __, child) =>
          FadeTransition(opacity: anim, child: child),
    ));
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    state.addListener(_onState);
    SplashSound.preload();
    state.load().then((_) {
      if (!mounted) return;
      _centerOnContent();
      _maybeShowIntro();
    });
    _camera.addListener(_onCamera);

    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      _syncTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (mounted && state.loaded) {
          state.reloadFromDisk();
        }
      });
    }
  }

  void _onState() {
    if (mounted) setState(() {});
  }

  void _onCamera() {
    state.scale = _camera.scale;
    state.pan = Offset(
      _camera.viewportCenter.dx - _camera.center.dx * _camera.scale,
      _camera.viewportCenter.dy - _camera.center.dy * _camera.scale,
    );
  }

  Offset _globalToWorld(Offset globalPosition) {
    final viewport = _boardViewportKey.currentContext?.findRenderObject();
    if (viewport is RenderBox && viewport.hasSize) {
      return _camera.screenToWorld(viewport.globalToLocal(globalPosition));
    }
    return _camera.center;
  }

  void _onViewportScaleStart(ScaleStartDetails details) {
    _gestureAnchorWorld = _camera.screenToWorld(details.localFocalPoint);
    _gestureStartScale = _camera.scale;
  }

  void _onViewportScaleUpdate(ScaleUpdateDetails details) {
    _camera.updateGesture(
      anchorWorld: _gestureAnchorWorld,
      focalScreenPoint: details.localFocalPoint,
      initialScale: _gestureStartScale,
      gestureScale: details.scale,
    );
  }

  void _onViewportPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final factor = math.exp(-event.scrollDelta.dy * 0.0015);
    _camera.zoomAt(event.localPosition, factor);
  }

  void _onViewportPanZoomStart(PointerPanZoomStartEvent event) {
    _trackpadStartPosition = event.localPosition;
    _trackpadAnchorWorld = _camera.screenToWorld(event.localPosition);
    _trackpadStartScale = _camera.scale;
  }

  void _onViewportPanZoomUpdate(PointerPanZoomUpdateEvent event) {
    _camera.updateGesture(
      anchorWorld: _trackpadAnchorWorld,
      focalScreenPoint: _trackpadStartPosition + event.localPan,
      initialScale: _trackpadStartScale,
      gestureScale: event.scale,
    );
  }

  void _centerOnContent() {
    if (_centered) return;
    if (state.viewMode != BoardViewMode.board) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _centered) return;
      if (_camera.viewportSize.isEmpty) {
        _centerOnContent();
        return;
      }
      final nodes = state.visibleNodes;
      if (nodes.isEmpty) {
        _camera.reset();
      } else {
        var left = double.infinity;
        var top = double.infinity;
        var right = double.negativeInfinity;
        var bottom = double.negativeInfinity;
        for (final node in nodes) {
          final nodeSize = state.nodeSizeFor(node);
          left = math.min(left, node.x);
          top = math.min(top, node.y);
          right = math.max(right, node.x + nodeSize.width);
          bottom = math.max(bottom, node.y + nodeSize.height);
        }
        _camera.fitBounds(Rect.fromLTRB(left, top, right, bottom));
      }
      _centered = true;
    });
  }

  @override
  void dispose() {
    _syncTimer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    state.removeListener(_onState);
    _camera.removeListener(_onCamera);
    _camera.dispose();
    super.dispose();
  }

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

    if (_match('escape', event)) { _handleEscape(); return true; }
    if (_match('search', event)) { _showSearch(); return true; }
    if (_match('add_node', event)) { _pickTypeAndAdd(); return true; }
    if (_match('link', event)) { state.toggleLinkMode(); return true; }
    if (_match('sync', event)) { _sync(); return true; }
    if (_match('fit', event)) { _fitToContent(); return true; }
    if (_match('layout_grid', event)) { state.layoutGrid(); return true; }
    if (_match('layout_tree', event)) { state.layoutTree(); return true; }
    if (_match('layout_reset', event)) { state.layoutReset(); return true; }
    if (_match('toggle_view', event)) { _toggleView(); return true; }

    final selId = state.selectedNodeId;
    if (selId != null) {
      final sel = state.getNode(selId);
      if (sel != null) {
        if (_match('edit', event)) { editNodeDialog(context, state, sel); return true; }
        if (_match('duplicate', event)) { _duplicateSelected(); return true; }
        if (_match('delete', event)) { _deleteSelected(); return true; }
        if (_match('group_into', event)) { showGroupPicker(context, state, sel); return true; }
        if (_match('ungroup', event)) { state.setGroup(sel.id, null); return true; }
        if (_match('toggle_collapse', event)) {
          if (state.childCount(sel.id) > 0) { state.toggleCollapse(sel.id); return true; }
        }
        if (_match('status_todo', event)) { state.setStatus(sel.id, 'todo'); return true; }
        if (_match('status_doing', event)) { state.setStatus(sel.id, 'doing'); return true; }
        if (_match('status_done', event)) { state.setStatus(sel.id, 'done'); return true; }
        if (_match('remove_links', event)) { state.removeAllEdgesOf(sel.id); return true; }
      }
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
    if (state.linkMode) { state.toggleLinkMode(); return; }
    if (state.selectedNodeId != null) state.clearSelection();
  }

  void _toggleView() {
    final nextMode = state.viewMode == BoardViewMode.board
        ? BoardViewMode.timeline
        : BoardViewMode.board;
    state.setViewMode(nextMode);
    if (nextMode == BoardViewMode.board) {
      _centered = false;
      _centerOnContent();
    }
  }

  void _fitToContent() {
    if (state.viewMode != BoardViewMode.board) return;
    _centered = false;
    _centerOnContent();
  }

  void _fitAfterFrame() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fitToContent();
    });
  }

  void _centerOnNode(BoardNode n) {
    final nodeSize = state.nodeSizeFor(n);
    _camera.centerOn(
      Offset(
        n.x + nodeSize.width / 2,
        n.y + nodeSize.height / 2,
      ),
    );
  }

  void _startNodeDrag(BoardNode node, Offset globalPosition) {
    _dragDescendants =
        state.descendantsOf(node.id).map((child) => child.id).toSet();
    _draggingNodeIds = {node.id, ..._dragDescendants};
    _lastNodeDragWorld = _globalToWorld(globalPosition);
  }

  void _updateNodeDrag(BoardNode node, Offset globalPosition) {
    final currentWorld = _globalToWorld(globalPosition);
    final delta = currentWorld - _lastNodeDragWorld;
    if (delta != Offset.zero) {
      state.moveNodeWithChildren(node.id, delta.dx, delta.dy);
    }
    _lastNodeDragWorld = currentWorld;
    _updateDropTarget(node, globalPosition);
  }

  void _updateDropTarget(BoardNode dragged, Offset globalPos) {
    final world = _globalToWorld(globalPos);
    String? hit;
    for (final node in state.visibleNodes) {
      if (node.id == dragged.id) continue;
      if (node.id == dragged.groupId) continue;
      if (_dragDescendants.contains(node.id)) continue;
      final s = state.nodeSizeFor(node);
      final rect = Rect.fromLTWH(node.x, node.y, s.width, s.height);
      final inner = Rect.fromLTWH(
        rect.left + rect.width * 0.12,
        rect.top + rect.height * 0.12,
        rect.width * 0.76,
        rect.height * 0.76,
      );
      if (inner.contains(world)) { hit = node.id; break; }
    }
    if (hit != _dropTargetId) setState(() => _dropTargetId = hit);
  }

  void _finishDrag(BoardNode n) {
    final targetId = _dropTargetId;
    _dropTargetId = null;
    _dragDescendants = {};
    _draggingNodeIds = {};
    if (targetId != null && targetId != n.id && targetId != n.groupId) {
      state.setGroup(n.id, targetId);
    } else {
      setState(() {});
    }
    state.save();
  }

  Future<void> _showSearch() async {
    final result = await showDialog<BoardNode>(
      context: context,
      builder: (ctx) => SearchDialog(state: state),
    );
    if (result == null || !mounted) return;
    final fresh = state.getNode(result.id);
    if (fresh == null) return;
    state.selectNode(fresh.id);
    if (state.viewMode == BoardViewMode.board) _centerOnNode(fresh);
  }

  Future<void> _sync() async {
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
      if (state.syncUrl.isEmpty || state.syncToken.isEmpty) {
        _snack('Настрой адрес и токен в настройках');
        return;
      }
    }
    setState(() => _syncStatus = SyncStatus.syncing);
    try {
      final msg = await state.syncNow(
        (u, t) async {
          final r = await http.get(Uri.parse('$u/boards'),
              headers: {'X-Auth-Token': t});
          if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
          return jsonDecode(r.body) as Map<String, dynamic>;
        },
        (u, t, data) async {
          final r = await http.put(
            Uri.parse('$u/boards'),
            headers: {'X-Auth-Token': t, 'Content-Type': 'application/json'},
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

  Future<void> _pickTypeAndAdd() async {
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
                width: 36, height: 4,
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF3A3F4A),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ...types.map((t) => ListTile(
                    leading: Container(
                      width: 32, height: 32,
                      decoration: BoxDecoration(
                        color: t.color.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: t.color.withValues(alpha: 0.32)),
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
    final center = _camera.center;
    final cx = center.dx;
    final cy = center.dy;
    state.addNode(
      chosen,
      cx - 70 + (DateTime.now().microsecond % 50),
      cy - 26 + (DateTime.now().microsecond % 40),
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
          Text(shortcut,
              style: const TextStyle(color: Color(0xFF7A8190), fontSize: 12)),
        ],
      ],
    );
  }

  Widget _statusMenuItem(
      String label, Color color, bool active, String action) {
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
          Text(shortcut,
              style: const TextStyle(color: Color(0xFF7A8190), fontSize: 12)),
        ],
      ],
    );
  }

  Future<void> _showNodeContextMenu(BoardNode n, Offset globalPos) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final localPos = overlay.globalToLocal(globalPos);

    final items = <PopupMenuEntry<String>>[];
    items.add(PopupMenuItem(value: 'edit', child: _menuItem('Редактировать', 'edit')));
    items.add(PopupMenuItem(value: 'link', child: _menuItem('Связать', 'link')));
    items.add(PopupMenuItem(value: 'duplicate', child: _menuItem('Дублировать', 'duplicate')));
    items.add(PopupMenuItem(value: 'due_date', child: const Text('Срок...')));

    if (state.childCount(n.id) > 0) {
      items.add(PopupMenuItem(
        value: 'toggle_collapse',
        child: _menuItem(n.collapsed ? 'Развернуть' : 'Свернуть', 'toggle_collapse'),
      ));
    }
    if (n.groupId != null) {
      items.add(PopupMenuItem(
          value: 'ungroup', child: _menuItem('Убрать из группы', 'ungroup')));
    }
    final others = state.activeNodes.where((o) => o.id != n.id).toList();
    if (others.isNotEmpty) {
      items.add(PopupMenuItem(
          value: 'group_into', child: _menuItem('В группу...', 'group_into')));
    }
    items.add(PopupMenuItem(
        value: 'remove_links', child: _menuItem('Убрать все связи', 'remove_links')));
    items.add(const PopupMenuDivider());
    items.add(PopupMenuItem(
      value: 'status_todo',
      child: _statusMenuItem('Запланировано', const Color(0xFF9CA3AF),
          n.status == 'todo', 'status_todo'),
    ));
    items.add(PopupMenuItem(
      value: 'status_doing',
      child: _statusMenuItem('В работе', const Color(0xFFD4A44C),
          n.status == 'doing', 'status_doing'),
    ));
    items.add(PopupMenuItem(
      value: 'status_done',
      child: _statusMenuItem(
          'Готово', const Color(0xFF6CB26C), n.status == 'done', 'status_done'),
    ));
    items.add(const PopupMenuDivider());
    items.add(PopupMenuItem(value: 'delete', child: _menuItem('Удалить', 'delete')));

    final res = await showMenu<String>(
      context: context,
      color: const Color(0xFF22252C),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF343844)),
      ),
      position: RelativeRect.fromLTRB(
          localPos.dx, localPos.dy, localPos.dx, localPos.dy),
      items: items,
    );
    if (res == null || !mounted) return;

    switch (res) {
      case 'edit':
        await editNodeDialog(context, state, n);
        break;
      case 'link':
        if (!state.linkMode) state.toggleLinkMode();
        state.selectForLink(n.id);
        break;
      case 'duplicate':
        final copy = state.duplicateNode(n.id);
        if (copy != null) state.selectNode(copy.id);
        break;
      case 'due_date':
        await _pickDueDate(n);
        break;
      case 'toggle_collapse':
        state.toggleCollapse(n.id);
        break;
      case 'ungroup':
        state.setGroup(n.id, null);
        break;
      case 'group_into':
        await showGroupPicker(context, state, n);
        break;
      case 'remove_links':
        state.removeAllEdgesOf(n.id);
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
        await confirmDeleteNode(context, state, n);
        break;
    }
  }

  Future<void> _pickDueDate(BoardNode n) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: n.dueDate ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      state.setDueDate(n.id, picked);
    }
  }

  Future<void> _showLayoutMenu() async {
    final res = await showMenu<String>(
      context: context,
      color: const Color(0xFF22252C),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF343844)),
      ),
      position: const RelativeRect.fromLTRB(0, 0, 0, 0),
      items: [
        PopupMenuItem(value: 'grid', child: _menuItem('Сетка', 'layout_grid')),
        PopupMenuItem(value: 'tree', child: _menuItem('Дерево', 'layout_tree')),
        PopupMenuItem(value: 'reset', child: _menuItem('Сброс', 'layout_reset')),
      ],
    );
    if (res == 'grid') state.layoutGrid();
    if (res == 'tree') state.layoutTree();
    if (res == 'reset') state.layoutReset();
  }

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
    return DockButton(
      icon: icon,
      tip: _tipWithHotkey('Синхронизация', 'sync'),
      onTap: _sync,
      color: color,
    );
  }

  String _tipWithHotkey(String label, String action) {
    final hk = state.hotkeys[action];
    if (hk == null || hk.isEmpty) return label;
    return '$label ($hk)';
  }

  Widget _buildNode(BoardNode n) {
    final def = state.theme.getType(n.type) ?? state.theme.fallbackType;
    final selected =
        state.selectedForLink == n.id || state.selectedNodeId == n.id;
    final isDropTarget = _dropTargetId == n.id;
    final childCount = state.childCount(n.id);

    return Listener(
      onPointerDown: (_) {
        if (state.linkMode) return;
        state.selectNode(n.id);
      },
      child: GestureDetector(
        onPanStart: state.linkMode
            ? null
            : (details) => _startNodeDrag(n, details.globalPosition),
        onPanUpdate: state.linkMode
            ? null
            : (details) => _updateNodeDrag(n, details.globalPosition),
        onPanEnd: state.linkMode ? null : (_) => _finishDrag(n),
        onPanCancel: () {
          setState(() {
            _dropTargetId = null;
            _dragDescendants = {};
            _draggingNodeIds = {};
          });
        },
        onTap: state.linkMode ? () => state.selectForLink(n.id) : () {},
        onDoubleTap:
            state.linkMode ? null : () => editNodeDialog(context, state, n),
        onLongPressStart: state.linkMode
            ? null
            : (d) => _showNodeContextMenu(n, d.globalPosition),
        onSecondaryTapDown: state.linkMode
            ? null
            : (d) {
                final shift = HardwareKeyboard.instance.isShiftPressed;
                if (shift &&
                    (Platform.isWindows ||
                        Platform.isLinux ||
                        Platform.isMacOS)) {
                  showLuaEditorDialog(context, state, n);
                } else {
                  _showNodeContextMenu(n, d.globalPosition);
                }
              },
        child: NodeCard(
          node: n,
          def: def,
          selected: selected,
          state: state,
          isDropTarget: isDropTarget,
          childCount: childCount,
        ),
      ),
    );
  }

  Widget _boardChip() {
    final name = state.activeBoard?.name ?? 'Доска';
    return Material(
      color: const Color(0xF217191E),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => showBoardsSheet(context, state, _fitAfterFrame),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF2D3139)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.layers_outlined,
                  size: 16, color: Color(0xFF9CA3AF)),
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
              const Icon(Icons.expand_more_rounded,
                  size: 16, color: Color(0xFF6B7280)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dockDivider() {
    return Container(
      width: 1,
      height: 22,
      margin: const EdgeInsets.symmetric(horizontal: 5),
      color: const Color(0xFF30343D),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!state.loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final bottomPad = MediaQuery.of(context).padding.bottom;
    final isTimeline = state.viewMode == BoardViewMode.timeline;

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
            if (!isTimeline) ...[
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: GridPainter(camera: _camera),
                  ),
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: CustomPaint(
                    painter: EdgesPainter(
                      state: state,
                      camera: _camera,
                    ),
                  ),
                ),
              ),
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _camera,
                  builder: (context, _) => LayoutBuilder(
                    builder: (context, constraints) {
                      final viewportChanged =
                          _camera.setViewportSize(constraints.biggest);
                      if (viewportChanged) {
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          if (mounted) _camera.refresh();
                        });
                      }

                      final visibleWorld = _camera.visibleWorldRect.inflate(
                        320 / _camera.scale,
                      );
                      final nodes = state.visibleNodes.where((node) {
                        if (_draggingNodeIds.contains(node.id)) return true;
                        final nodeSize = state.nodeSizeFor(node);
                        return Rect.fromLTWH(
                          node.x,
                          node.y,
                          nodeSize.width,
                          nodeSize.height,
                        ).overlaps(visibleWorld);
                      });

                      return Listener(
                        key: _boardViewportKey,
                        onPointerSignal: _onViewportPointerSignal,
                        onPointerPanZoomStart: _onViewportPanZoomStart,
                        onPointerPanZoomUpdate: _onViewportPanZoomUpdate,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            if (state.linkMode) {
                              state.toggleLinkMode();
                            } else if (state.selectedNodeId != null) {
                              state.clearSelection();
                            }
                          },
                          onScaleStart: _onViewportScaleStart,
                          onScaleUpdate: _onViewportScaleUpdate,
                          child: SizedBox.expand(
                            child: Stack(
                              clipBehavior: Clip.hardEdge,
                              children: [
                                for (final node in nodes)
                                  Positioned(
                                    key: ValueKey(node.id),
                                    left: _camera
                                        .worldToScreen(Offset(node.x, node.y))
                                        .dx,
                                    top: _camera
                                        .worldToScreen(Offset(node.x, node.y))
                                        .dy,
                                    child: OverflowBox(
                                      alignment: Alignment.topLeft,
                                      minWidth: 0,
                                      maxWidth: double.infinity,
                                      minHeight: 0,
                                      maxHeight: double.infinity,
                                      child: _buildNode(node),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ] else
              Positioned.fill(child: TimelineView(state: state)),
            Positioned(left: 14, top: 14, child: _boardChip()),

            if (!isTimeline && !state.linkMode && state.selectedNodeId != null)
              Positioned(
                left: 220,
                right: 80,
                top: 14,
                child: Center(
                  child: Breadcrumbs(state: state, onCenterNode: _centerOnNode),
                ),
              ),

            if (!isTimeline)
              Positioned(
                right: 16,
                bottom: 16 + bottomPad,
                child: MiniMap(
                  state: state,
                  camera: _camera,
                ),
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
                      DockButton(
                        icon: Icons.add_rounded,
                        tip: _tipWithHotkey('Добавить', 'add_node'),
                        onTap: _pickTypeAndAdd,
                      ),
                      DockButton(
                        icon: Icons.search_rounded,
                        tip: _tipWithHotkey('Поиск', 'search'),
                        onTap: _showSearch,
                      ),
                      DockButton(
                        icon: Icons.link_rounded,
                        tip: _tipWithHotkey('Связать', 'link'),
                        active: state.linkMode,
                        onTap: () => state.toggleLinkMode(),
                      ),
                      _dockDivider(),
                      _syncBtn(),
                      DockButton(
                        icon: Icons.center_focus_strong_rounded,
                        tip: _tipWithHotkey('Показать всё', 'fit'),
                        onTap: _fitToContent,
                      ),
                      DockButton(
                        icon: Icons.auto_awesome_mosaic_rounded,
                        tip: 'Автосортировка',
                        onTap: _showLayoutMenu,
                      ),
                      DockButton(
                        icon: Icons.view_timeline_rounded,
                        tip: _tipWithHotkey('Таймлайн', 'toggle_view'),
                        active: isTimeline,
                        onTap: _toggleView,
                      ),
                      _dockDivider(),
                      DockButton(
                        icon: Icons.tune_rounded,
                        tip: 'Настройки синка',
                        onTap: () => showSyncSettings(context, state),
                      ),
                      DockButton(
                        icon: Icons.settings_outlined,
                        tip: 'Настройки',
                        onTap: () => showSettingsSheet(context, state, _fitAfterFrame),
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
                        horizontal: 14, vertical: 7),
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
                        Icon(Icons.link_rounded,
                            size: 16, color: Color(0xFFB0B7C3)),
                        SizedBox(width: 8),
                        Text('Выбери две карточки',
                            style: TextStyle(
                              color: Color(0xFFE5E7EB),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            )),
                      ],
                    ),
                  ),
                ),
              ),
            if (_showIntro)
              Positioned.fill(child: IntroOverlay(onTap: _startSplash)),
          ],
        ),
      ),
    );
  }
}