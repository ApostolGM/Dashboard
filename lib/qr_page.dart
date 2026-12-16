import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'core.dart';

class QrPage extends StatelessWidget {
  final BoardState state;
  final String address;
  const QrPage({super.key, required this.state, required this.address});

  @override
  Widget build(BuildContext context) {
    final payload = 'board://sync?url=$address&token=${state.localToken}';
    return Scaffold(
      appBar: AppBar(title: const Text('Подключение телефона')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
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
              SelectableText('Адрес: $address',
                  style: const TextStyle(fontSize: 14)),
              const SizedBox(height: 8),
              SelectableText('Токен: ${state.localToken}',
                  style: const TextStyle(fontSize: 12)),
              const SizedBox(height: 24),
              const Text(
                'Отсканируй QR в приложении на телефоне в настройках синхронизации',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );
  }
}