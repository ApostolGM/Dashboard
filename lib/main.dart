import 'dart:convert';
import 'dart:io';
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
    return MaterialApp(
      title: 'Доска',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const BoardScreen(),
    );
  }
}

class BoardScreen extends StatefulWidget {
  const BoardScreen({super.key});
  @override
  State<BoardScreen> createState() => _BoardScreenState();
}

class _BoardScreenState extends State<BoardScreen> {
  final BoardState state = BoardState();
  final TransformationController _tc = TransformationController();

  @override
  void initState() {
    super.initState();
    state.addListener(_onState);
    state.load();
    _tc.addListener(_onTc);
  }

  void _onState() => setState(() {});
  void _onTc() {
    final m = _tc.value;
    final s = m.getMaxScaleOnAxis();
    final t = m.getTranslation();
    state.scale = s;
    state.pan = Offset(t.x, t.y);
  }

  @override
  void dispose() {
    state.removeListener(_onState);
    _tc.removeListener(_onTc);
    _tc.dispose();
    super.dispose();
  }

  Future<void> _sync() async {
    if (state.syncUrl.isEmpty || state.syncToken.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Настрой адрес и токен в настройках')),
      );
      return;
    }
    final msg = await state.syncNow(
      (u, t) async {
        final r = await http.get(Uri.parse('$u/board'),
            headers: {'X-Auth-Token': t});
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
        return jsonDecode(r.body) as Map<String, dynamic>;
      },
      (u, t, data) async {
        final r = await http.put(Uri.parse('$u/board'),
            headers: {'X-Auth-Token': t, 'Content-Type': 'application/json'},
            body: jsonEncode(data));
        if (r.statusCode != 200) throw Exception('HTTP ${r.statusCode}');
      },
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _pickTypeAndAdd() async {
    final types = state.theme.types;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: types.map((t) => ListTile(
            leading: Icon(Icons.circle, color: t.color),
            title: Text(t.label),
            onTap: () => Navigator.pop(ctx, t.key),
          )).toList(),
        ),
      ),
    );
    if (chosen == null) return;
    final size = MediaQuery.of(context).size;
    final cx = (size.width / 2 - state.pan.dx) / state.scale;
    final cy = (size.height / 2 - state.pan.dy) / state.scale;
    state.addNode(chosen, cx - 60 + (DateTime.now().microsecond % 60),
        cy - 20 + (DateTime.now().microsecond % 40));
  }

  Future<void> _editNode(BoardNode n) async {
    final ctrl = TextEditingController(text: n.text);
    final res = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Текст'),
        content: TextField(controller: ctrl, autofocus: true, maxLines: null),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('OK')),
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
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      backgroundColor: const Color(0xFF1e1e1e),
      body: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              transformationController: _tc,
              minScale: 0.3,
              maxScale: 3.0,
              boundaryMargin: const EdgeInsets.all(2000),
              child: SizedBox(
                width: 4000,
                height: 4000,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: CustomPaint(painter: EdgesPainter(state: state)),
                    ),
                    ...state.activeNodes.map(_buildNode),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            left: 0, right: 0, bottom: 16,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xE61e1e1e),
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
                    _iconBtn(Icons.cloud_download, 'Sync', _sync),
                    _iconBtn(Icons.tune, 'Настройки синка',
                        () => _showSyncSettings(context)),
                    _iconBtn(Icons.settings, 'Настройки',
                        () => _showSettings(context)),
                  ],
                ),
              ),
            ),
          ),
          if (state.linkMode)
            const Positioned(
              top: 12, left: 0, right: 0,
              child: Center(
                child: Text('Выбери две карточки',
                    style: TextStyle(color: Colors.cyan)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _iconBtn(IconData icon, String tip, VoidCallback onTap, {bool active = false}) {
    return Tooltip(
      message: tip,
      child: IconButton(
        icon: Icon(icon, color: active ? Colors.cyan : Colors.white),
        onPressed: onTap,
      ),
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
        onPanEnd: (_) => state.save(),
        onTap: state.linkMode ? () => state.selectForLink(n.id) : null,
        onDoubleTap: state.linkMode ? null : () => _editNode(n),
        onLongPress: state.linkMode ? null : () => _confirmDelete(n),
        child: _NodeCard(node: n, def: def, selected: selected, state: state),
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
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Нет')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Да')),
        ],
      ),
    );
    if (ok == true) state.deleteNode(n.id);
  }

  Future<void> _downloadAndInstallUpdate(String url, String token) async {
    try {
      final base = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
      final full = Uri.parse('$base/update.apk');
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Скачиваю update.apk...')),
      );
      final r = await http.get(full, headers: {'X-Auth-Token': token});
      if (r.statusCode != 200) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Не удалось скачать: HTTP ${r.statusCode} (нет update.apk на ПК?)')),
          );
        }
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Установщик: ${result.message}')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка обновления: $e')),
        );
      }
    }
  }

  Future<void> _showSyncSettings(BuildContext context) async {
    final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
        Theme.of(context).platform == TargetPlatform.linux ||
        Theme.of(context).platform == TargetPlatform.macOS;

    final urlCtrl = TextEditingController(text: state.syncUrl);
    final tokenCtrl = TextEditingController(text: state.syncToken);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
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
                    final ip = await state.getLocalIp();
                    if (!mounted) return;
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => QrPage(
                          state: state,
                          address: 'http://$ip:8765',
                        ),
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
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Положи APK сюда как update.apk: ${dir.path}')),
                      );
                    }
                  },
                ),
                const SizedBox(height: 12),
              ],
              if (!isDesktop) ...[
                ElevatedButton.icon(
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Сканировать QR с ПК'),
                  onPressed: () async {
                    Navigator.pop(ctx);
                    final result = await Navigator.push<String>(
                      context,
                      MaterialPageRoute(builder: (_) => const QrScanPage()),
                    );
                    if (result != null) {
                      _applyQr(result);
                    }
                  },
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  icon: const Icon(Icons.system_update),
                  label: const Text('Обновить приложение (APK)'),
                  onPressed: () async {
                    final u = urlCtrl.text.trim().isEmpty ? state.syncUrl : urlCtrl.text.trim();
                    final t = tokenCtrl.text.trim().isEmpty ? state.syncToken : tokenCtrl.text.trim();
                    Navigator.pop(ctx);
                    if (u.isEmpty || t.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Сначала укажи адрес и токен ПК')),
                      );
                      return;
                    }
                    await _downloadAndInstallUpdate(u, t);
                  },
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'Адрес сервера',
                  hintText: 'http://192.168.1.42:8765',
                ),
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
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          TextButton(
            onPressed: () {
              state.setSync(urlCtrl.text, tokenCtrl.text);
              Navigator.pop(ctx);
            },
            child: const Text('Сохранить'),
          ),
        ],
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
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Адрес и токен применены')));
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ошибка QR: $e')));
      }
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
              const Text('Тема',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              ...allThemes.map((t) => RadioListTile<String>(
                value: t.id,
                groupValue: state.theme.id,
                title: Text(t.name),
                onChanged: (v) {
                  state.setTheme(t);
                  Navigator.pop(ctx);
                },
              )),
              const Divider(height: 32),
              ListTile(
                leading: const Icon(Icons.copy),
                title: const Text('Экспорт JSON в буфер'),
                onTap: () async {
                  final data = {
                    'nodes': state.nodes.map((n) => n.toJson()).toList(),
                    'edges': state.edges.map((e) => e.toJson()).toList(),
                  };
                  await Clipboard.setData(
                      ClipboardData(text: jsonEncode(data)));
                  if (mounted) {
                    ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('Скопировано')));
                  }
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: const Icon(Icons.paste),
                title: const Text('Импорт JSON из буфера'),
                onTap: () async {
                  final data = await Clipboard.getData(Clipboard.kTextPlain);
                  if (data?.text == null) return;
                  try {
                    final parsed = jsonDecode(data!.text!) as Map<String, dynamic>;
                    state.applyJson(parsed);
                    await state.save();
                    state.refresh();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Импортировано')));
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context)
                          .showSnackBar(SnackBar(content: Text('Ошибка: $e')));
                    }
                  }
                  Navigator.pop(ctx);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_forever, color: Colors.red),
                title: const Text('Очистить всё'),
                onTap: () async {
                  final ok = await showDialog<bool>(
                    context: ctx,
                    builder: (c) => AlertDialog(
                      title: const Text('Удалить всё?'),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('Нет')),
                        TextButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Да')),
                      ],
                    ),
                  );
                  if (ok == true) {
                    state.nodes.clear();
                    state.edges.clear();
                    await state.save();
                    state.refresh();
                    if (mounted) Navigator.pop(ctx);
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
    required this.node, required this.def, required this.selected, required this.state,
  });
  @override
  State<_NodeCard> createState() => _NodeCardState();
}

class _NodeCardState extends State<_NodeCard> {
  void _reportSize() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = context.findRenderObject() as RenderBox?;
      if (box != null) {
        final newSize = box.size;
        final cur = widget.state.nodeSizes[widget.node.id];
        if (cur == null || (cur.width - newSize.width).abs() > 0.5 ||
            (cur.height - newSize.height).abs() > 0.5) {
          widget.state.nodeSizes[widget.node.id] = newSize;
          widget.state.refresh();
        }
      }
    });
  }

  @override
  void initState() { super.initState(); _reportSize(); }

  @override
  void didUpdateWidget(covariant _NodeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reportSize();
  }

  @override
  Widget build(BuildContext context) {
    final def = widget.def;
    final bg = Color.lerp(def.color, Colors.black, 0.7)!;
    return Container(
      constraints: const BoxConstraints(maxWidth: 220),
      padding: def.isCircle
          ? const EdgeInsets.symmetric(horizontal: 22, vertical: 22)
          : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: def.isCircle ? null : BorderRadius.circular(14),
        shape: def.isCircle ? BoxShape.circle : BoxShape.rectangle,
        border: Border.all(
          color: widget.selected ? Colors.cyan : def.color,
          width: widget.selected ? 3 : 2,
        ),
        boxShadow: const [
          BoxShadow(color: Colors.black54, blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: Text(
        widget.node.text,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: def.color,
          fontWeight: FontWeight.bold,
          fontSize: def.isCircle ? 18 : 14,
        ),
      ),
    );
  }
}