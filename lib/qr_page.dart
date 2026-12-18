import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'core.dart';

class QrPage extends StatefulWidget {
  final BoardState state;
  const QrPage({super.key, required this.state});

  @override
  State<QrPage> createState() => _QrPageState();
}

class _QrPageState extends State<QrPage> {
  List<String> _ips = [];
  String? _selected;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadIps();
  }

  Future<void> _loadIps() async {
    final ips = await widget.state.getLocalIps();
    if (!mounted) return;
    setState(() {
      _ips = ips;
      _selected = ips.isNotEmpty ? ips.first : null;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final address = _selected == null ? '' : 'http://$_selected:8765';
    final payload =
        'board://sync?url=$address&token=${widget.state.localToken}';

    return Scaffold(
      appBar: AppBar(title: const Text('Подключение телефона')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_ips.length > 1) ...[
                      const Text(
                        'Выбери адрес ПК в локальной сети:',
                        style: TextStyle(color: Colors.white70),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.center,
                        children: _ips
                            .map((ip) => ChoiceChip(
                                  label: Text(ip),
                                  selected: _selected == ip,
                                  onSelected: (_) =>
                                      setState(() => _selected = ip),
                                ))
                            .toList(),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (_selected == null)
                      const Text(
                        'Не удалось найти IPv4-адрес',
                        style: TextStyle(color: Colors.redAccent),
                      )
                    else ...[
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: QrImageView(
                          data: payload,
                          size: 280,
                          backgroundColor: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 24),
                      SelectableText(
                        'Адрес: $address',
                        style: const TextStyle(fontSize: 14),
                      ),
                      const SizedBox(height: 8),
                      SelectableText(
                        'Токен: ${widget.state.localToken}',
                        style: const TextStyle(fontSize: 12),
                      ),
                      const SizedBox(height: 24),
                      const Text(
                        'Отсканируй QR в приложении на телефоне в настройках синхронизации',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}