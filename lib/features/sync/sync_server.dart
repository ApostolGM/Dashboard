import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

class LocalSyncServer {
  HttpServer? _server;
  final String token;
  final Directory boardsDir;
  final Directory backupDir;
  bool get isRunning => _server != null;

  LocalSyncServer({
    required this.token,
    required this.boardsDir,
    required this.backupDir,
  });

  Future<void> start({int port = 8765}) async {
    if (_server != null) return;
    _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server!.listen(_handle);
    debugPrint('Sync server started on port $port');
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  File? _findUpdateApk() {
    final dataDir = boardsDir.parent.path;
    final exeDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = <File>[
      File('$dataDir${Platform.pathSeparator}update.apk'),
      File('$exeDir${Platform.pathSeparator}update.apk'),
      File('$exeDir${Platform.pathSeparator}app-release.apk'),
    ];
    for (final f in candidates) {
      if (f.existsSync()) return f;
    }
    return null;
  }

  String _safeId(String id) =>
      id.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');

  Future<void> _backupAll() async {
    try {
      await backupDir.create(recursive: true);
      final files = <String, dynamic>{};
      if (await boardsDir.exists()) {
        await for (final ent in boardsDir.list()) {
          if (ent is File && ent.path.endsWith('.json')) {
            try {
              files[ent.uri.pathSegments.last] =
                  jsonDecode(await ent.readAsString());
            } catch (_) {}
          }
        }
      }
      final date = DateTime.now().toIso8601String().substring(0, 10);
      final bf = File('${backupDir.path}/boards.$date.json');
      await bf.writeAsString(jsonEncode({'boards': files}));
    } catch (e) {
      debugPrint('backup error: $e');
    }
  }

  Future<void> _handle(HttpRequest req) async {
    req.response.headers.set('Access-Control-Allow-Origin', '*');
    req.response.headers.set('Access-Control-Allow-Methods', 'GET, PUT, OPTIONS');
    req.response.headers.set(
        'Access-Control-Allow-Headers', 'Content-Type, X-Auth-Token');

    if (req.method == 'OPTIONS') {
      req.response.statusCode = 200;
      await req.response.close();
      return;
    }

    if (req.headers.value('X-Auth-Token') != token) {
      req.response.statusCode = 401;
      req.response.write('Unauthorized');
      await req.response.close();
      return;
    }

    // ===== Отдача APK для обновления =====
    if (req.method == 'GET' && req.uri.path == '/update.apk') {
      final apk = _findUpdateApk();
      if (apk == null) {
        req.response.statusCode = 404;
        req.response.write('Нет файла update.apk');
        await req.response.close();
        return;
      }
      final len = await apk.length();
      req.response.headers.contentType =
          ContentType('application', 'vnd.android.package-archive');
      req.response.headers.contentLength = len;
      req.response.headers.set('Content-Disposition',
          'attachment; filename="update.apk"');
      await req.response.addStream(apk.openRead());
      await req.response.close();
      return;
    }

    if (req.uri.path != '/boards') {
      req.response.statusCode = 404;
      await req.response.close();
      return;
    }

    // ===== GET /boards =====
    if (req.method == 'GET') {
      try {
        final list = <Map<String, dynamic>>[];
        if (await boardsDir.exists()) {
          await for (final ent in boardsDir.list()) {
            if (ent is! File || !ent.path.endsWith('.json')) continue;
            try {
              final data = jsonDecode(await ent.readAsString());
              if (data is Map<String, dynamic>) list.add(data);
            } catch (_) {}
          }
        }
        req.response.headers.contentType = ContentType.json;
        req.response.write(jsonEncode({'boards': list}));
      } catch (e) {
        req.response.statusCode = 500;
        req.response.write('$e');
      }
      await req.response.close();
      return;
    }

    // ===== PUT /boards =====
    if (req.method == 'PUT') {
      try {
        final body = await utf8.decoder.bind(req).join();
        final parsed = jsonDecode(body) as Map<String, dynamic>;
        final list = (parsed['boards'] ?? []) as List;

        await _backupAll();
        await boardsDir.create(recursive: true);

        for (final item in list) {
          final m = item as Map<String, dynamic>;
          final id = _safeId((m['id'] ?? '').toString());
          if (id.isEmpty) continue;
          final f = File('${boardsDir.path}/$id.json');
          await f.writeAsString(jsonEncode(m));
        }

        req.response.headers.contentType = ContentType.json;
        req.response.write('{"ok":true}');
      } catch (e) {
        req.response.statusCode = 400;
        req.response.write('$e');
      }
      await req.response.close();
      return;
    }

    req.response.statusCode = 405;
    await req.response.close();
  }
}