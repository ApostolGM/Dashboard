import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

class LocalSyncServer {
  HttpServer? _server;
  final String token;
  final File boardFile;
  final Directory backupDir;
  bool get isRunning => _server != null;

  LocalSyncServer({
    required this.token,
    required this.boardFile,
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
    final candidates = <File>[
      File('${boardFile.parent.path}${Platform.pathSeparator}update.apk'),
      File('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}update.apk'),
      File('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}app-release.apk'),
    ];
    for (final f in candidates) {
      if (f.existsSync()) return f;
    }
    return null;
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

    if (req.uri.path != '/board') {
      req.response.statusCode = 404;
      await req.response.close();
      return;
    }

    if (req.method == 'GET') {
      try {
        if (await boardFile.exists()) {
          final data = await boardFile.readAsString();
          req.response.headers.contentType = ContentType.json;
          req.response.write(data);
        } else {
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode({'nodes': [], 'edges': []}));
        }
      } catch (e) {
        req.response.statusCode = 500;
        req.response.write('$e');
      }
      await req.response.close();
      return;
    }

    if (req.method == 'PUT') {
      try {
        final body = await utf8.decoder.bind(req).join();
        jsonDecode(body);
        if (await boardFile.exists()) {
          await backupDir.create(recursive: true);
          final date = DateTime.now().toIso8601String().substring(0, 10);
          final backup = File('${backupDir.path}/board.$date.json');
          await backup.writeAsString(await boardFile.readAsString());
        }
        await boardFile.writeAsString(body);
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