import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'lua_evaluator.dart';
import 'lua_renderer.dart';
import 'lua_scene.dart';

class LuaPreviewCache {
  static Future<Directory> _dir() async {
    final tmp = await getTemporaryDirectory();
    final dir = Directory('${tmp.path}${Platform.pathSeparator}lua_previews');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  static Future<File> fileFor(String nodeId) async {
    final dir = await _dir();
    return File('${dir.path}${Platform.pathSeparator}$nodeId.png');
  }

  static Future<String?> existingPath(String nodeId) async {
    final f = await fileFor(nodeId);
    return await f.exists() ? f.path : null;
  }

  static Future<String?> renderFromSource(String source, String nodeId) async {
    final r = executeLua(source);
    if (!r.ok) return null;
    final scene = LuaScene.fromWorkspace(r.workspace);
    if (scene.isEmpty) return null;
    return renderScene(scene, nodeId);
  }

  static Future<String?> renderScene(
    LuaScene scene,
    String nodeId, {
    int width = 480,
    int height = 300,
  }) async {
    if (scene.isEmpty) return null;
    final frame = computeSceneFrame(scene);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final size = Size(width.toDouble(), height.toDouble());

    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF1A1D22));

    Lua3DPainter(
      scene: scene,
      yaw: 0.7,
      pitch: 0.45,
      distance: frame.distance,
      lightIntensity: 1.0,
      target: frame.target,
    ).paint(canvas, size);

    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) return null;

    final file = await fileFor(nodeId);
    await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
    return file.path;
  }

  static Future<void> delete(String nodeId) async {
    final f = await fileFor(nodeId);
    if (await f.exists()) await f.delete();
  }
}