import 'dart:io';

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

bool isValidIPv4(String s) {
  final parts = s.split('.');
  if (parts.length != 4) return false;
  for (final p in parts) {
    if (p.isEmpty) return false;
    final n = int.tryParse(p);
    if (n == null || n < 0 || n > 255) return false;
  }
  return true;
}