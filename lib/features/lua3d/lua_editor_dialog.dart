import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/board_state.dart';
import '../../core/models.dart';
import 'lua_evaluator.dart';
import 'lua_preview.dart';
import 'lua_scene.dart';
import 'lua_types.dart';

Future<void> showLuaEditorDialog(BuildContext context, BoardState state, BoardNode node) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _LuaEditorDialog(state: state, node: node),
  );
}

class _LuaEditorDialog extends StatefulWidget {
  final BoardState state;
  final BoardNode node;
  const _LuaEditorDialog({required this.state, required this.node});
  @override
  State<_LuaEditorDialog> createState() => _LuaEditorDialogState();
}

class _LuaEditorDialogState extends State<_LuaEditorDialog> {
  late TextEditingController _ctrl;
  int _tab = 0;
  LuaScene? _scene;
  String? _error;
  List<String> _log = [];
  Timer? _debounce;
  bool _dirty = false;

  double _yaw = 0.6, _pitch = 0.35, _distance = 25.0, _light = 1.0;
  LuaVector3 _target = const LuaVector3(0, 0, 0);
  LuaScene? _lastScene;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.node.scriptCode ?? _sample);
    _ctrl.addListener(_onCodeChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _runNow();
    });
  }

  @override
  void dispose() {
    final code = _ctrl.text;
    _debounce?.cancel();
    _ctrl.removeListener(_onCodeChanged);
    _ctrl.dispose();
    if (_dirty) {
      final cur = widget.state.getNode(widget.node.id)?.scriptCode;
      if (cur != code) {
        widget.state.setScript(widget.node.id, code, 'lua');
      }
    }
    super.dispose();
  }
  void _onCodeChanged() {
    _dirty = true;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), _runNow);
  }

  void _runNow() {
    if (!mounted) return;
    final code = _ctrl.text;
    final result = executeLua(code);
    setState(() {
      if (result.ok) {
        _scene = LuaScene.fromWorkspace(result.workspace);
        _error = null;
      } else {
        _scene = null;
        _error = result.error;
      }
      _log = result.log;
    });
    if (!_dirty) return;
    final cur = widget.state.getNode(widget.node.id)?.scriptCode;
    if (cur != code) {
      widget.state.setScript(widget.node.id, code, 'lua');
    }
  }

  void _maybeFrame(LuaScene scene) {
    if (identical(scene, _lastScene)) return;
    _lastScene = scene;
    if (scene.isEmpty) return;
    double minX = double.infinity, minY = double.infinity, minZ = double.infinity;
    double maxX = -double.infinity, maxY = -double.infinity, maxZ = -double.infinity;
    for (final p in scene.primitives) {
      final c = p.position;
      final r = p.boundingRadius;
      if (c.x - r < minX) minX = c.x - r;
      if (c.y - r < minY) minY = c.y - r;
      if (c.z - r < minZ) minZ = c.z - r;
      if (c.x + r > maxX) maxX = c.x + r;
      if (c.y + r > maxY) maxY = c.y + r;
      if (c.z + r > maxZ) maxZ = c.z + r;
    }
    _target = LuaVector3((minX + maxX) / 2, (minY + maxY) / 2, (minZ + maxZ) / 2);
    final diag = math.sqrt(
      (maxX - minX) * (maxX - minX) +
      (maxY - minY) * (maxY - minY) +
      (maxZ - minZ) * (maxZ - minZ),
    );
    _distance = diag < 1 ? 12 : diag * 1.5;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: const Color(0xFF1E2127),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200, maxHeight: 800),
        child: Column(
          children: [
            _header(),
            Expanded(child: _tab == 0 ? _codeTab() : _previewTab()),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          const Icon(Icons.code_rounded, size: 20, color: Color(0xFF9CA3AF)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Lua · ${widget.node.text}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14, fontWeight: FontWeight.w600, color: Color(0xFFE6E8EC),
              ),
            ),
          ),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, icon: Icon(Icons.code_rounded, size: 16), label: Text('Код')),
              ButtonSegment(value: 1, icon: Icon(Icons.view_in_ar_rounded, size: 16), label: Text('3D')),
            ],
            selected: {_tab},
            onSelectionChanged: (s) => setState(() => _tab = s.first),
          ),
          const SizedBox(width: 8),
          IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  Widget _codeTab() {
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: _ctrl,
              maxLines: null,
              expands: true,
              style: const TextStyle(
                fontFamily: 'monospace', fontSize: 13, height: 1.45, color: Color(0xFFE6E8EC),
              ),
              cursorColor: const Color(0xFFE5E7EB),
              decoration: const InputDecoration(
                border: InputBorder.none,
                hintText: '-- Lua код\nlocal p = Instance.new("Part")\np.Parent = workspace',
                hintStyle: TextStyle(color: Color(0xFF4B5563)),
              ),
            ),
          ),
        ),
        _statusBar(),
      ],
    );
  }

  Widget _previewTab() {
    if (_error != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: SelectableText(
            'Ошибка:\n$_error',
            style: const TextStyle(
              color: Color(0xFFEF8A8A), fontFamily: 'monospace', fontSize: 13,
            ),
          ),
        ),
      );
    }
    final scene = _scene;
    if (scene == null || scene.isEmpty) {
      return const Center(
        child: Text('Сцена пуста', style: TextStyle(color: Color(0xFF8B93A1))),
      );
    }
    _maybeFrame(scene);
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Lua3DPreview(
        scene: scene,
        yaw: _yaw, pitch: _pitch, distance: _distance, light: _light,
        target: _target,
        onChanged: ({yaw, pitch, distance, light}) {
          setState(() {
            if (yaw != null) _yaw = yaw;
            if (pitch != null) _pitch = pitch;
            if (distance != null) _distance = distance;
            if (light != null) _light = light;
          });
        },
      ),
    );
  }

  Widget _statusBar() {
    final scene = _scene;
    final String text;
    if (_error != null) {
      text = _error!;
    } else if (scene != null) {
      text = 'OK · ${scene.count} объектов · ${_log.length} строк лога';
    } else {
      text = '—';
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: const BoxDecoration(
        color: Color(0xFF17191E),
        border: Border(top: BorderSide(color: Color(0xFF2D3139))),
      ),
      child: Row(
        children: [
          Icon(
            _error != null ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
            size: 14,
            color: _error != null ? const Color(0xFFEF8A8A) : const Color(0xFF7DD3A0),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontFamily: 'monospace',
                color: _error != null ? const Color(0xFFEF8A8A) : const Color(0xFFB0B7C3),
              ),
            ),
          ),
          TextButton(onPressed: _runNow, child: const Text('Запустить')),
        ],
      ),
    );
  }
}

const _sample = '''
local p = Instance.new("Part")
p.Size = Vector3.new(4, 1, 4)
p.Color = Color3.fromRGB(180, 120, 80)
p.Position = Vector3.new(0, 0.5, 0)
p.Parent = workspace

local ball = Instance.new("Part")
ball.Shape = Enum.PartType.Ball
ball.Size = Vector3.new(2, 2, 2)
ball.Color = Color3.fromRGB(200, 80, 80)
ball.Position = Vector3.new(0, 2.5, 0)
ball.Parent = workspace
''';