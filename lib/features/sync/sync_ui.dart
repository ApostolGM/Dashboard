import 'dart:io';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import '../../core/board_state.dart';
import '../../core/ip_utils.dart';
import 'qr_page.dart';

Future<void> showSyncSettings(BuildContext context, BoardState state) async {
  final isDesktop = Theme.of(context).platform == TargetPlatform.windows ||
      Theme.of(context).platform == TargetPlatform.linux ||
      Theme.of(context).platform == TargetPlatform.macOS;

  final detectedIps = isDesktop ? await state.getLocalIps() : <String>[];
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
                    if (!context.mounted) return;
                    Navigator.push(context, MaterialPageRoute(builder: (_) => QrPage(state: state)));
                  },
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  icon: const Icon(Icons.folder_open_rounded),
                  label: const Text('Открыть папку для update.apk'),
                  onPressed: () async {
                    final dir = await state.getDataDir();
                    if (Platform.isWindows) await Process.start('explorer', [dir.path]);
                    if (ctx.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Положи APK сюда как update.apk: ${dir.path}')));
                    }
                  },
                ),
                const SizedBox(height: 12),
                if (detectedIps.isNotEmpty) ...[
                  const Align(alignment: Alignment.centerLeft, child: Text('IPv4 этого ПК:', style: TextStyle(color: Colors.white70, fontSize: 12))),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6, runSpacing: 6,
                    children: detectedIps.map((ip) => ActionChip(
                      label: Text(ip),
                      onPressed: () { ipCtrl.text = ip; setDlg(() => ipError = null); },
                    )).toList(),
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
                    final result = await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const QrScanPage()));
                    if (!context.mounted) return;
                    if (result != null) applyQr(context, state, result);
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
                    if (!isValidIPv4(ip) || t.isEmpty) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Сначала укажи корректный IP и токен ПК')));
                      }
                      return;
                    }
                    await _downloadAndInstallUpdate(context, 'http://$ip:8765', t);
                  },
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                controller: ipCtrl,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: 'IPv4 сервера', hintText: '192.168.1.42', errorText: ipError),
                onChanged: (v) {
                  if (ipError != null) {
                    setDlg(() => ipError = isValidIPv4(v.trim()) ? null : 'Неверный IPv4');
                  }
                },
              ),
              const SizedBox(height: 8),
              TextField(controller: tokenCtrl, decoration: const InputDecoration(labelText: 'Токен')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          TextButton(
            onPressed: () {
              final ip = ipCtrl.text.trim();
              if (!isValidIPv4(ip)) { setDlg(() => ipError = 'Неверный IPv4'); return; }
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

void applyQr(BuildContext context, BoardState state, String payload) {
  try {
    final uri = Uri.parse(payload);
    final url = uri.queryParameters['url'];
    final token = uri.queryParameters['token'];
    if (url != null && token != null) {
      state.setSync(url, token);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Адрес и токен применены')));
    }
  } catch (e) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка QR: $e')));
  }
}

Future<void> _downloadAndInstallUpdate(BuildContext context, String url, String token) async {
  try {
    final base = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
    final full = Uri.parse('$base/update.apk');
    final r = await http.get(full, headers: {'X-Auth-Token': token});
    if (r.statusCode != 200) {
      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Не удалось скачать: HTTP ${r.statusCode}')));
      return;
    }
    final tmp = await getTemporaryDirectory();
    final file = File('${tmp.path}/update.apk');
    await file.writeAsBytes(r.bodyBytes, flush: true);
    final result = await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
    if (context.mounted && result.type != ResultType.done) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Установщик: ${result.message}')));
    }
  } catch (e) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка обновления: $e')));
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
          if (raw != null) { _handled = true; Navigator.pop(context, raw); }
        },
      ),
    );
  }
}