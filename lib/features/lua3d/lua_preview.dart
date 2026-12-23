import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'lua_renderer.dart';
import 'lua_scene.dart';
import 'lua_types.dart';

class Lua3DPreview extends StatefulWidget {
  final LuaScene scene;
  final double yaw, pitch, distance, light;
  final LuaVector3 target;
  final void Function({double? yaw, double? pitch, double? distance, double? light}) onChanged;

  const Lua3DPreview({
    super.key,
    required this.scene,
    required this.yaw,
    required this.pitch,
    required this.distance,
    required this.light,
    required this.target,
    required this.onChanged,
  });

  @override
  State<Lua3DPreview> createState() => _Lua3DPreviewState();
}

class _Lua3DPreviewState extends State<Lua3DPreview> {
  double _lastScale = 1.0;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: GestureDetector(
            onScaleStart: (_) => _lastScale = 1.0,
            onScaleUpdate: (d) {
              if (d.scale != _lastScale) {
                final delta = d.scale / _lastScale;
                _lastScale = d.scale;
                widget.onChanged(distance: (widget.distance / delta).clamp(2.0, 400.0));
              }
              widget.onChanged(
                yaw: widget.yaw - d.focalPointDelta.dx * 0.008,
                pitch: (widget.pitch + d.focalPointDelta.dy * 0.008).clamp(-1.4, 1.4),
              );
            },
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF1A1D22),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF2D3139)),
              ),
              clipBehavior: Clip.antiAlias,
              child: CustomPaint(
                painter: Lua3DPainter(
                  scene: widget.scene,
                  yaw: widget.yaw,
                  pitch: widget.pitch,
                  distance: widget.distance,
                  lightIntensity: widget.light,
                  target: widget.target,
                ),
                size: Size.infinite,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _slider('Yaw', widget.yaw, -math.pi, math.pi, (v) => widget.onChanged(yaw: v)),
            _slider('Pitch', widget.pitch, -1.4, 1.4, (v) => widget.onChanged(pitch: v)),
            _slider('Zoom', widget.distance, 2, 200, (v) => widget.onChanged(distance: v)),
            _slider('Light', widget.light, 0.2, 1.8, (v) => widget.onChanged(light: v)),
          ],
        ),
      ],
    );
  }

  Widget _slider(String label, double value, double min, double max, ValueChanged<double> onChanged) {
    return SizedBox(
      height: 28,
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF8B93A1))),
          ),
          Expanded(
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}