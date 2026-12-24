import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Camera for an unbounded board world.
///
/// The camera stores the world coordinate at the viewport center and a zoom
/// factor. It deliberately has no finite scene size or rebasing origin.
class BoardCamera extends ChangeNotifier {
  BoardCamera({
    double minScale = 0.1,
    double maxScale = 3.0,
    double initialScale = 1.0,
    Offset initialCenter = Offset.zero,
  })  : minScale = minScale,
        maxScale = maxScale,
        _scale = initialScale.clamp(minScale, maxScale).toDouble(),
        _center = initialCenter;

  final double minScale;
  final double maxScale;

  Offset _center;
  double _scale;
  Size _viewportSize = Size.zero;

  Offset get center => _center;
  double get scale => _scale;
  Size get viewportSize => _viewportSize;
  Offset get viewportCenter => Offset(
        _viewportSize.width / 2,
        _viewportSize.height / 2,
      );

  Rect get visibleWorldRect {
    if (_viewportSize.isEmpty) return Rect.fromCenter(center: _center, width: 1, height: 1);
    return Rect.fromPoints(
      screenToWorld(Offset.zero),
      screenToWorld(Offset(_viewportSize.width, _viewportSize.height)),
    );
  }

  /// Called from layout. It intentionally does not notify listeners.
  bool setViewportSize(Size size) {
    if (size.isEmpty || size == _viewportSize) return false;
    _viewportSize = size;
    return true;
  }

  /// Triggers dependent painters after a viewport resize.
  void refresh() => notifyListeners();

  Offset worldToScreen(Offset world) {
    return viewportCenter + (world - _center) * _scale;
  }

  Offset screenToWorld(Offset screen) {
    if (_scale <= 0) return _center;
    return _center + (screen - viewportCenter) / _scale;
  }

  Rect worldRectToScreen(Rect worldRect) {
    return Rect.fromPoints(
      worldToScreen(worldRect.topLeft),
      worldToScreen(worldRect.bottomRight),
    );
  }

  void panByScreen(Offset delta) {
    if (delta == Offset.zero || _scale <= 0) return;
    _center -= delta / _scale;
    notifyListeners();
  }

  void centerOn(Offset worldPoint) {
    _center = worldPoint;
    notifyListeners();
  }

  /// Zoom while keeping [focalScreenPoint] anchored to the same world point.
  void zoomAt(Offset focalScreenPoint, double factor) {
    if (!factor.isFinite || factor <= 0) return;
    final anchorWorld = screenToWorld(focalScreenPoint);
    _scale = (_scale * factor).clamp(minScale, maxScale).toDouble();
    _center = anchorWorld - (focalScreenPoint - viewportCenter) / _scale;
    notifyListeners();
  }

  /// Apply a scale gesture using the world point captured at gesture start.
  /// Works for both one-finger panning and two-finger pinch zoom.
  void updateGesture({
    required Offset anchorWorld,
    required Offset focalScreenPoint,
    required double initialScale,
    required double gestureScale,
  }) {
    final requestedScale = initialScale * gestureScale;
    if (!requestedScale.isFinite) return;
    _scale = requestedScale.clamp(minScale, maxScale).toDouble();
    _center = anchorWorld - (focalScreenPoint - viewportCenter) / _scale;
    notifyListeners();
  }

  void fitBounds(Rect bounds, {double padding = 120, double maxFitScale = 1.5}) {
    if (_viewportSize.isEmpty) return;
    final availableWidth = math.max(1.0, _viewportSize.width - padding * 2);
    final availableHeight = math.max(1.0, _viewportSize.height - padding * 2);
    final width = math.max(1.0, bounds.width);
    final height = math.max(1.0, bounds.height);
    _center = bounds.center;
    _scale = math
        .min(availableWidth / width, availableHeight / height)
        .clamp(minScale, math.min(maxScale, maxFitScale))
        .toDouble();
    notifyListeners();
  }

  void reset({Offset center = Offset.zero, double scale = 1.0}) {
    _center = center;
    _scale = scale.clamp(minScale, maxScale).toDouble();
    notifyListeners();
  }
}
