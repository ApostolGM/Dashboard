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
      surface: const Color(0xFF1E1E1E),
      onSurface: const Color(0xFFE0E0E0),
      primary: const Color(0xFF9E9E9E),
    );

    return MaterialApp(
      title: 'Доска',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: scheme,
        scaffoldBackgroundColor: const Color(0xFF1E1E1E),
        dialogTheme: const DialogThemeData(
          backgroundColor: Color(0xFF2A2A2A),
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

  @override
  void initState() {
    super.initState();
    state.addListener(_onState);
    state.load().then((_) {
      if (mounted) _centerOnContent();
    });
    _tc.addListener(_onTc);
  }

  void _onState() => setState(() {});

  void _onTc() {
    final m = _tc.value;
    final s = m.getMaxScaleOnAxis();
    final t = m.getTranslation();
    state.scale = s;
    state.pan = Offset(t.x, t.y);
    setState(() {});
  }

  @override
  void dispose() {
    state.removeListener(_onState);
    _tc.removeListener(_onTc);
    _tc.dispose();
    super.dispose();
  }

  void _centerOnContent() {
    if (_centered) return;
    final nodes = state.activeNodes;
    final size = MediaQuery.of(context).size;

    if (nodes.isEmpty) {
      _tc.value = Matrix4.identity();
      _centered = true;
      return;
    }

    double minX = nodes.first.x, minY = nodes.first.y;
    double maxX = nodes.first.x + 220, maxY = nodes.first.y + 80;

    for (final n in nodes) {
      final s = state.nodeSizes[n.id];
      final w = s?.width ?? 160;
      final h = s?.height ?? 60;
      if (n.x < minX) minX = n.x;
      if (n.y < minY) minY = n.y;
      if (n.x + w > maxX) maxX = n.x + w;
      if (n.y + h > maxY) maxY = n.y + h;
    }

    final contentW = maxX - minX;
    final contentH = maxY - minY;
    const padding = 120.0;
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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _pickTypeAndAdd() async {
    final size = MediaQuery.of(context).size;
    final types = state.theme.types;

    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: types
              .map((t) => ListTile(
                    leading: Icon(t.icon, color: t.color),
                    title: Text(t.label),
                    onTap: () => Navigator.pop(ctx, t.key),
                  ))
              .toList(),
        ),
      ),
    );

    if (chosen == null || !mounted) return;

    final cx = (size.width / 2 - state.pan.dx) / state.scale;
    final cy = (size.height / 2 - state.pan.dy) / state.scale;

    state.addNode(
      chosen,
      cx - 60 + (DateTime.now().microsecond % 60),
      cy - 20 + (DateTime.now().microsecond % 40),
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

  @override
  Widget build(BuildContext context) {
    if (!state.loaded) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: const Color(0xFF1E1E1E),
      body: Stack(
        children: [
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
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: CustomPaint(
                        painter: EdgesPainter(state: state),
                      ),
                    ),
                    ...state.activeNodes.map(_buildNode),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 12,
            top: 12,
            child: _boardChip(),
          ),
          Positioned(
            right: 16,
            bottom: 16,
            child: _MiniMap(state: state, tc: _tc),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 16,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xE61E1E1E),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: const Color(0xFF444444)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _iconBtn(Icons.add, 'Добавить', _pickTypeAndAdd),
                    _iconBtn(
                      Icons.link,
                      'Связать',
                      () => state.toggleLinkMode(),
                      active: state.linkMode,
                    ),
                    _syncBtn(),
                    _iconBtn(Icons.fit_screen, 'Показать всё', _fitToContent),
                    _iconBtn(
                      Icons.tune,
                      'Настройки синка',
                      () => _showSyncSettings(context),
                    ),
                    _iconBtn(
                      Icons.settings,
                      'Настройки',
                      () => _showSettings(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (state.linkMode)
            const Positioned(
              top: 12,
              left: 0,
              right: 0,
              child: Center(
                child: Text(
                  'Выбери две карточки',
                  style: TextStyle(color: Colors.white70),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _boardChip() {
    final name = state.activeBoard?.name ?? 'Доска';
    return Material(
      color: const Color(0xE62A2A2A),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: _showBoardsSheet,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.layers_outlined, size: 16, color: Colors.white70),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.expand_more, size: 16, color: Colors.white54),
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
                            icon: const Icon(Icons.add),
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
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                            ),
                            title: Text(
                              b.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text('$count узлов'),
                            trailing: PopupMenuButton<String>(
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

  Widget _iconBtn(
    IconData icon,
    String tip,
    VoidCallback onTap, {
    bool active = false,
    Color? color,
  }) {
    return Tooltip(
      message: tip,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          border: Border.all(
            color: active ? Colors.white : Colors.transparent,
            width: 1.5,
          ),
          borderRadius: BorderRadius.circular(10),
        ),
        child: IconButton(
          icon: Icon(
            icon,
            color: color ?? (active ? Colors.white : Colors.white70),
          ),
          onPressed: onTap,
        ),
      ),
    );
  }

  Widget _syncBtn() {
    IconData icon;
    Color color;

    switch (_syncStatus) {
      case SyncStatus.idle:
        icon = Icons.cloud_download_outlined;
        color = Colors.white70;
        break;
      case SyncStatus.syncing:
        icon = Icons.cloud_sync;
        color = Colors.white;
        break;
      case SyncStatus.success:
        icon = Icons.cloud_done;
        color = Colors.greenAccent;
        break;
      case SyncStatus.error:
        icon = Icons.cloud_off;
        color = Colors.redAccent;
        break;
    }

    return _iconBtn(
      icon,
      'Синхронизация',
      _sync,
      color: color,
    );
  }

  Widget _buildNode(BoardNode n) {
    final def = state.theme.getType(n.type) ?? state.theme.fallbackType;
    final selected = state.selectedForLink == n.id;

    return Positioned(
      left: n.x,
      top: n.y,
      child: GestureDetector(
        onPanUpdate: state.linkMode
            ? null
            : (d) {
                setState(() {
                  n.x += d.delta.dx;
                  n.y += d.delta.dy;
                  n.updatedAt = DateTime.now().millisecondsSinceEpoch;
                });
              },
        onPanEnd: (_) {
          state.touchBoard();
          state.save();
        },
        onTap: state.linkMode ? () => state.selectForLink(n.id) : null,
        onDoubleTap: state.linkMode ? null : () => _editNode(n),
        onLongPress: state.linkMode ? null : () => _confirmDelete(n),
        child: _NodeCard(
          node: n,
          def: def,
          selected: selected,
          state: state,
        ),
      ),
    );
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

  Future<void> _showSyncSettings(BuildContext context) async {
    final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
        Theme.of(context).platform == TargetPlatform.linux ||
        Theme.of(context).platform == TargetPlatform.macOS;

    final detectedIps = isDesktop ? await state.getLocalIps() : <String>[];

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
                    icon: const Icon(Icons.qr_code),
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
                    icon: const Icon(Icons.folder_open),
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
                    icon: const Icon(Icons.qr_code_scanner),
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
                    icon: const Icon(Icons.system_update),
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

  Future<void> _showSettings(BuildContext context) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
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
                leading: const Icon(Icons.copy),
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
                leading: const Icon(Icons.paste),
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
                  Icons.delete_forever,
                  color: Colors.red,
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
}

class _MiniMap extends StatelessWidget {
  final BoardState state;
  final TransformationController tc;

  const _MiniMap({required this.state, required this.tc});

  @override
  Widget build(BuildContext context) {
    const mapW = 160.0, mapH = 120.0;
    const worldW = 20000.0, worldH = 20000.0;

    final nodes = state.activeNodes;
    if (nodes.isEmpty) return const SizedBox.shrink();

    double minX = nodes.first.x, minY = nodes.first.y;
    double maxX = nodes.first.x, maxY = nodes.first.y;

    for (final n in nodes) {
      if (n.x < minX) minX = n.x;
      if (n.y < minY) minY = n.y;
      if (n.x > maxX) maxX = n.x;
      if (n.y > maxY) maxY = n.y;
    }

    final contentW = (maxX - minX).clamp(1.0, worldW);
    final contentH = (maxY - minY).clamp(1.0, worldH);
    final scale = math.min(mapW / contentW, mapH / contentH) * 0.9;

    final m = tc.value;
    final viewScale = m.getMaxScaleOnAxis();
    final t = m.getTranslation();
    final size = MediaQuery.of(context).size;
    final viewWorldX = -t.x / viewScale;
    final viewWorldY = -t.y / viewScale;
    final viewWorldW = size.width / viewScale;
    final viewWorldH = size.height / viewScale;

    return Container(
      width: mapW,
      height: mapH,
      decoration: BoxDecoration(
        color: const Color(0xCC2A2A2A),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF444444)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: CustomPaint(
          painter: _MiniMapPainter(
            nodes: nodes,
            nodeSizes: state.nodeSizes,
            minX: minX,
            minY: minY,
            scale: scale,
            mapW: mapW,
            mapH: mapH,
            viewWorld: Rect.fromLTWH(
              viewWorldX,
              viewWorldY,
              viewWorldW,
              viewWorldH,
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniMapPainter extends CustomPainter {
  final List<BoardNode> nodes;
  final Map<String, Size> nodeSizes;
  final double minX, minY, scale, mapW, mapH;
  final Rect viewWorld;

  _MiniMapPainter({
    required this.nodes,
    required this.nodeSizes,
    required this.minX,
    required this.minY,
    required this.scale,
    required this.mapW,
    required this.mapH,
    required this.viewWorld,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFF9E9E9E);

    for (final n in nodes) {
      final s = nodeSizes[n.id] ?? const Size(160, 60);
      final x = (n.x - minX) * scale;
      final y = (n.y - minY) * scale;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            x,
            y,
            (s.width * scale).clamp(2, mapW),
            (s.height * scale).clamp(2, mapH),
          ),
          const Radius.circular(2),
        ),
        p,
      );
    }

    final vp = Paint()
      ..color = Colors.white70
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;

    final vx = (viewWorld.left - minX) * scale;
    final vy = (viewWorld.top - minY) * scale;
    final vw = viewWorld.width * scale;
    final vh = viewWorld.height * scale;

    canvas.drawRect(Rect.fromLTWH(vx, vy, vw, vh), vp);
  }

  @override
  bool shouldRepaint(covariant _MiniMapPainter old) => true;
}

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

class _NodeCard extends StatefulWidget {
  final BoardNode node;
  final NodeTypeDef def;
  final bool selected;
  final BoardState state;

  const _NodeCard({
    required this.node,
    required this.def,
    required this.selected,
    required this.state,
  });

  @override
  State<_NodeCard> createState() => _NodeCardState();
}

class _NodeCardState extends State<_NodeCard> {
  bool _hover = false;

  void _reportSize() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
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

    const cardBg = Color(0xFF2A2A2A);
    final borderColor = widget.selected
        ? Colors.white
        : _hover
            ? Colors.white54
            : const Color(0xFF444444);

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 220),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: borderColor,
            width: widget.selected
                ? 2.5
                : _hover
                    ? 1.8
                    : 1.0,
          ),
          boxShadow: const [
            BoxShadow(
              color: Colors.black54,
              blurRadius: 8,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: accent.withValues(alpha: 0.75),
                  width: 1.2,
                ),
              ),
              child: Icon(
                def.icon,
                size: 16,
                color: accent,
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                widget.node.text,
                style: const TextStyle(
                  color: Color(0xFFE0E0E0),
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}