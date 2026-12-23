import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../board/board_screen.dart';
import 'splash_sound.dart';

class SplashScreen extends StatefulWidget {
  final bool overlay;
  const SplashScreen({super.key, this.overlay = false});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _navigated = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3500),
    )..addStatusListener((s) {
        if (s == AnimationStatus.completed) _goHome();
      });
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!widget.overlay) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
      if (!mounted || _navigated) return;
      SplashSound.play();
      _ctrl.forward();
    });
  }

  void _goHome() {
    if (_navigated || !mounted) return;
    _navigated = true;
    SplashSound.stop();
    if (widget.overlay) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 220),
          pageBuilder: (_, __, ___) => const BoardScreen(),
          transitionsBuilder: (_, anim, __, child) =>
              FadeTransition(opacity: anim, child: child),
        ),
      );
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0D10),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _goHome,
        child: Center(
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (_, __) => _SplashBody(t: _ctrl.value),
          ),
        ),
      ),
    );
  }
}

class _SplashBody extends StatelessWidget {
  final double t;
  const _SplashBody({required this.t});

  @override
  Widget build(BuildContext context) {
    final enter = Curves.easeOutCubic.transform((t / 0.12).clamp(0.0, 1.0));
    return Opacity(
      opacity: enter,
      child: Transform.scale(
        scale: 0.96 + 0.04 * enter,
        child: SizedBox(
          width: 360,
          height: 396,
          child: CustomPaint(painter: _SplashPainter(t: t)),
        ),
      ),
    );
  }
}

class _SplashPainter extends CustomPainter {
  final double t;
  _SplashPainter({required this.t});

  static const double _designW = 400;

  double _pulse(double phase) =>
      0.5 + 0.5 * math.sin(2 * math.pi * (t * 1.4 + phase));

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / _designW;
    canvas.save();
    canvas.scale(s);
    _paintBackground(canvas);
    _paintParticles(canvas);
    _paintCards(canvas);
    _paintShine(canvas);
    _paintText(canvas);
    _paintBurst(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SplashPainter old) => old.t != t;

  void _paintBackground(Canvas canvas) {
    final rect = const Rect.fromLTWH(0, 0, 400, 440);
    final grad = const RadialGradient(
      center: Alignment(0.0, -0.15),
      radius: 1.1,
      colors: [
        Color(0xFF1B212B),
        Color(0xFF12151A),
        Color(0xFF0A0C10),
      ],
      stops: [0.0, 0.55, 1.0],
    );
    canvas.drawRect(rect, Paint()..shader = grad.createShader(rect));
  }

  void _paintParticles(Canvas canvas) {
    final rng = math.Random(1234);
    const count = 36;
    for (int i = 0; i < count; i++) {
      final x0 = rng.nextDouble() * 400;
      final y0 = rng.nextDouble() * 440;
      final sz = 0.6 + rng.nextDouble() * 1.4;
      final phase = rng.nextDouble();
      final speed = 20 + rng.nextDouble() * 30;
      final y = (y0 - t * speed) % 440;
      final twinkle =
          0.3 + 0.7 * (0.5 + 0.5 * math.sin(2 * math.pi * (t * 1.8 + phase)));
      canvas.drawCircle(
        Offset(x0, y),
        sz,
        Paint()..color = const Color(0xFFB0C8E8).withValues(alpha: 0.5 * twinkle),
      );
    }
  }

  void _paintCards(Canvas canvas) {
    _drawCard(
      canvas,
      index: 0,
      cardX: 68,
      cardY: 60,
      pinX: 74,
      pinY: -6,
      swayPhase: 0.0,
      pinTilt: -25 * math.pi / 180,
      fromDir: const Offset(-260, -80),
      drawContent: _drawNeuralNet,
    );
    _drawCard(
      canvas,
      index: 1,
      cardX: 224,
      cardY: 66,
      pinX: 83,
      pinY: -6,
      swayPhase: 0.5,
      pinTilt: -20 * math.pi / 180,
      fromDir: const Offset(260, -100),
      drawContent: _drawCode,
    );
    _drawCard(
      canvas,
      index: 2,
      cardX: 146,
      cardY: 206,
      pinX: 64,
      pinY: -6,
      swayPhase: 0.25,
      pinTilt: -20 * math.pi / 180,
      fromDir: const Offset(0, 320),
      drawContent: _drawD20,
    );
  }

  Path _cardPath() => Path()
    ..moveTo(0, 0)
    ..lineTo(128, 0)
    ..lineTo(128, 106)
    ..lineTo(104, 128)
    ..lineTo(0, 128)
    ..close();

  void _drawCard(
    Canvas canvas, {
    required int index,
    required double cardX,
    required double cardY,
    required double pinX,
    required double pinY,
    required double swayPhase,
    required double pinTilt,
    required Offset fromDir,
    required void Function(Canvas) drawContent,
  }) {
    final delay = index * 0.15;
    final enterT = ((t - 0.05 - delay) / 0.55).clamp(0.0, 1.0);
    final enter = Curves.easeOutBack.transform(enterT);
    final off = Offset(fromDir.dx * (1 - enter), fromDir.dy * (1 - enter));
    final rotFrom = index == 0 ? -0.45 : index == 1 ? 0.45 : 0.25;
    final rotOffset = rotFrom * (1 - enter);
    final scale = 0.55 + 0.45 * enter;

    final swayT = ((t - delay - 0.4) / 1.0).clamp(0.0, 1.0);
    final sway = math.sin(2 * math.pi * (t * 0.55 + swayPhase)) * 0.025 * swayT;

    final burstT = ((t - 0.85) / 0.15).clamp(0.0, 1.0);
    final burstScale = 1.0 + 0.08 * burstT;
    final burstGlow = 0.15 + 0.35 * burstT;

    canvas.save();
    canvas.translate(cardX + 64 + off.dx, cardY + 64 + off.dy);
    canvas.scale(scale * burstScale);
    canvas.rotate(sway + rotOffset);

    canvas.drawCircle(
      Offset.zero,
      110,
      Paint()
        ..color = const Color(0xFF7AB8FF)
            .withValues(alpha: (0.08 * enter + burstGlow * 0.15).clamp(0.0, 0.5))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 40),
    );

    canvas.translate(-64, -64);

    canvas.drawPath(
      _cardPath().shift(const Offset(4, 6)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
    );

    final bodyGrad = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF343B46), Color(0xFF252A32)],
    );
    canvas.drawPath(
      _cardPath(),
      Paint()..shader = bodyGrad.createShader(const Rect.fromLTWH(0, 0, 128, 128)),
    );
    canvas.drawPath(
      _cardPath(),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFF5A6577),
    );

    final foldPath = Path()
      ..moveTo(104, 128)
      ..lineTo(104, 106)
      ..lineTo(128, 106)
      ..close();
    final foldGrad = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFF3E4652), Color(0xFF1A1E24)],
    );
    canvas.drawPath(
      foldPath,
      Paint()..shader = foldGrad.createShader(const Rect.fromLTWH(104, 106, 24, 22)),
    );
    canvas.drawPath(
      foldPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFF5A6577),
    );

    drawContent(canvas);
    canvas.restore();

    canvas.save();
    canvas.translate(cardX + pinX + off.dx, cardY + pinY + off.dy);
    canvas.scale(scale * burstScale);
    canvas.rotate(pinTilt + rotOffset * 0.3);
    _drawPinAtOrigin(canvas);
    canvas.restore();
  }

  void _drawPinAtOrigin(Canvas canvas) {
    final glow = 0.15 + 0.2 * _pulse(0.3);
    canvas.drawCircle(
      Offset.zero,
      13,
      Paint()
        ..color = const Color(0xFFA3D5FF).withValues(alpha: glow)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-3.5, 4, 7, 12),
        const Radius.circular(2),
      ),
      Paint()..color = const Color(0xFF4A5563),
    );

    final headRect = Rect.fromCenter(center: Offset.zero, width: 26, height: 16);
    final grad = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(0xFFB0C4D8), Color(0xFF5A6778)],
    );
    canvas.drawOval(headRect, Paint()..shader = grad.createShader(headRect));
    canvas.drawOval(
      headRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = const Color(0xFFD0E0F0),
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(-3, -2), width: 10, height: 4.5),
      Paint()..color = Colors.white.withValues(alpha: 0.55),
    );
  }

  void _drawNeuralNet(Canvas canvas) {
    const nodes = <Offset>[
      Offset(30, 34), Offset(30, 64), Offset(30, 94),
      Offset(64, 26), Offset(64, 64), Offset(64, 98),
      Offset(98, 46), Offset(98, 80),
    ];
    const edges = <(int, int, bool)>[
      (0, 3, false), (0, 4, false), (0, 5, true),
      (1, 3, false), (1, 4, true), (1, 5, false),
      (2, 3, true), (2, 4, false), (2, 5, true),
      (3, 6, true), (3, 7, false),
      (4, 6, false), (4, 7, true),
      (5, 6, true), (5, 7, false),
    ];

    for (final e in edges) {
      final p = _pulse(e.$3 ? 0.35 : 0.0);
      final color = Color.lerp(const Color(0xFF9AA5B4), const Color(0xFFDCE4F0), p)!;
      canvas.drawLine(
        nodes[e.$1],
        nodes[e.$2],
        Paint()
          ..color = color.withValues(alpha: 0.45 + 0.55 * p)
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
      final a = nodes[e.$1];
      final b = nodes[e.$2];
      final impulseT = ((t * 1.5 + (e.$3 ? 0.5 : 0.0)) % 1.0);
      final pos = Offset(
        a.dx + (b.dx - a.dx) * impulseT,
        a.dy + (b.dy - a.dy) * impulseT,
      );
      final fade = math.sin(math.pi * impulseT);
      canvas.drawCircle(
        pos,
        2.4,
        Paint()
          ..color = const Color(0xFFEAF2FF).withValues(alpha: 0.85 * fade)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );
    }

    for (int i = 0; i < nodes.length; i++) {
      final p = _pulse(i % 2 == 1 ? 0.35 : 0.0);
      final stroke = Color.lerp(const Color(0xFF9AA5B4), const Color(0xFFFFFFFF), p)!;
      canvas.drawCircle(nodes[i], 7.2, Paint()..color = const Color(0xFF22262E));
      canvas.drawCircle(
        nodes[i],
        7.2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.6
          ..color = stroke,
      );
    }
  }

  void _drawCode(Canvas canvas) {
    final p = _pulse(0.15);
    final strokeColor = Color.lerp(const Color(0xFF9AA5B4), const Color(0xFFFFFFFF), p)!;
    final bracketPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = strokeColor;

    canvas.drawPath(
      Path()
        ..moveTo(44, 44)
        ..lineTo(22, 64)
        ..lineTo(44, 84),
      bracketPaint,
    );
    canvas.drawLine(const Offset(72, 38), const Offset(54, 90), bracketPaint);
    canvas.drawPath(
      Path()
        ..moveTo(84, 44)
        ..lineTo(106, 64)
        ..lineTo(84, 84),
      bracketPaint,
    );

    _drawSparkle(canvas, const Offset(98, 16), 10, 0.0);
    _drawSparkle(canvas, const Offset(113, 36), 5, 0.25);
    _drawSparkle(canvas, const Offset(28, 96), 6, 0.5);
    _drawSparkle(canvas, const Offset(78, 20), 4, 0.75);
  }

  void _drawSparkle(Canvas canvas, Offset c, double r, double phase) {
    final p = _pulse(phase);
    final scale = 0.75 + 0.45 * p;
    final opacity = 0.45 + 0.55 * p;
    final drift = -3.0 * ((t * 0.6 + phase) % 1.0);
    final center = Offset(c.dx, c.dy + drift);
    canvas.drawPath(
      _star4(center.dx, center.dy, r * scale),
      Paint()..color = const Color(0xFFD0E8FF).withValues(alpha: opacity),
    );
  }

  Path _star4(double cx, double cy, double r) {
    final inner = r * 0.28;
    return Path()
      ..moveTo(cx, cy - r)
      ..lineTo(cx + inner, cy - inner)
      ..lineTo(cx + r, cy)
      ..lineTo(cx + inner, cy + inner)
      ..lineTo(cx, cy + r)
      ..lineTo(cx - inner, cy + inner)
      ..lineTo(cx - r, cy)
      ..lineTo(cx - inner, cy - inner)
      ..close();
  }

  void _drawD20(Canvas canvas) {
    final p = _pulse(0.0);
    final outerColor = Color.lerp(const Color(0xFF9AA5B4), const Color(0xFFFFFFFF), p)!;
    final innerColor = const Color(0xFF9AA5B4).withValues(alpha: 0.6 + 0.4 * p);

    canvas.drawOval(
      Rect.fromCenter(center: const Offset(64, 118), width: 60, height: 10),
      Paint()..color = Colors.black.withValues(alpha: 0.4),
    );

    final float = 2.8 * math.sin(2 * math.pi * t * 0.9);
    final spin = 0.18 * math.sin(2 * math.pi * t * 0.7);
    canvas.save();
    canvas.translate(0, float);
    canvas.translate(64, 64);
    canvas.rotate(spin);
    canvas.translate(-64, -64);

    final outerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.4
      ..strokeJoin = StrokeJoin.round
      ..color = outerColor;
    final innerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round
      ..color = innerColor;

    final polyPath = Path()
      ..moveTo(64, 22)
      ..lineTo(102, 44)
      ..lineTo(102, 86)
      ..lineTo(64, 108)
      ..lineTo(26, 86)
      ..lineTo(26, 44)
      ..close();
    canvas.drawPath(
      polyPath,
      Paint()..color = const Color(0xFF1E2632).withValues(alpha: 0.55),
    );
    canvas.drawPath(polyPath, outerPaint);

    canvas.drawPath(
      Path()
        ..moveTo(64, 22)
        ..lineTo(86, 56)
        ..lineTo(42, 56)
        ..close(),
      innerPaint,
    );
    canvas.drawPath(
      Path()
        ..moveTo(42, 56)
        ..lineTo(86, 56)
        ..lineTo(64, 88)
        ..close(),
      innerPaint,
    );

    canvas.drawLine(const Offset(26, 44), const Offset(42, 56), innerPaint);
    canvas.drawLine(const Offset(102, 44), const Offset(86, 56), innerPaint);
    canvas.drawLine(const Offset(26, 86), const Offset(42, 56), innerPaint);
    canvas.drawLine(const Offset(102, 86), const Offset(86, 56), innerPaint);
    canvas.drawLine(const Offset(42, 56), const Offset(64, 108), innerPaint);
    canvas.drawLine(const Offset(86, 56), const Offset(64, 108), innerPaint);
    canvas.drawLine(const Offset(26, 86), const Offset(64, 88), innerPaint);
    canvas.drawLine(const Offset(102, 86), const Offset(64, 88), innerPaint);

    canvas.restore();
  }

  void _paintShine(Canvas canvas) {
    final bandX = -500 + 1100 * t;
    canvas.save();
    canvas.translate(bandX, 220);
    canvas.rotate(-0.35);
    final bandRect = const Rect.fromLTWH(0, -500, 140, 1000);
    final bandGrad = const LinearGradient(
      colors: [
        Colors.transparent,
        Color(0x11FFFFFF),
        Color(0x28FFFFFF),
        Color(0x11FFFFFF),
        Colors.transparent,
      ],
      stops: [0.0, 0.35, 0.5, 0.65, 1.0],
    ).createShader(bandRect);
    canvas.drawRect(bandRect, Paint()..shader = bandGrad);
    canvas.restore();
  }

  void _paintText(Canvas canvas) {
    final textT = ((t - 0.7) / 0.4).clamp(0.0, 1.0);
    final textE = Curves.easeOutCubic.transform(textT);
    if (textE <= 0.0) return;

    final tp = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: 'Vibe Desc',
        style: TextStyle(
          fontSize: 30,
          fontWeight: FontWeight.w500,
          letterSpacing: 2.5,
          foreground: Paint()..shader = _textShader(),
        ),
      ),
    )..layout();

    final textX = (_designW - tp.width) / 2;
    canvas.save();
    canvas.translate(0, 400);
    canvas.translate(0, 20 * (1 - textE));
    canvas.saveLayer(
      Rect.fromLTWH(textX - 10, -10, tp.width + 20, 60),
      Paint()..color = Colors.white.withValues(alpha: textE),
    );
    tp.paint(canvas, Offset(textX, 0));
    canvas.restore();
    canvas.restore();
  }

  Shader _textShader() {
    final slide = (-0.6 + 1.2 * t) * 400.0;
    final rect = Rect.fromLTWH(slide, 0, 400, 40);
    return const LinearGradient(
      colors: [
        Color(0xFF7F8B9C),
        Color(0xFF9AA5B4),
        Color(0xFFEEF4FC),
        Color(0xFF9AA5B4),
        Color(0xFF7F8B9C),
      ],
      stops: [0.0, 0.35, 0.5, 0.65, 1.0],
    ).createShader(rect);
  }

  void _paintBurst(Canvas canvas) {
    final burstT = ((t - 0.82) / 0.18).clamp(0.0, 1.0);
    if (burstT <= 0) return;
    final alpha = (1 - (burstT - 0.5).abs() * 2) * 0.32;
    if (alpha <= 0) return;
    final rect = const Rect.fromLTWH(0, 0, 400, 440);
    canvas.drawRect(
      rect,
      Paint()
        ..color = const Color(0xFFB0D0FF).withValues(alpha: alpha.clamp(0.0, 1.0))
        ..blendMode = BlendMode.plus,
    );
  }
}

/// Затемнение доски + пульс-точка. Тап в любом месте → onTap.
class IntroOverlay extends StatefulWidget {
  final VoidCallback onTap;
  const IntroOverlay({super.key, required this.onTap});

  @override
  State<IntroOverlay> createState() => _IntroOverlayState();
}

class _IntroOverlayState extends State<IntroOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1300),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: Container(
        color: Colors.black.withValues(alpha: 0.78),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedBuilder(
                animation: _pulseCtrl,
                builder: (_, __) {
                  final p = Curves.easeInOut.transform(_pulseCtrl.value);
                  final scale = 0.85 + 0.35 * p;
                  final opacity = 0.55 + 0.45 * p;
                  return Transform.scale(
                    scale: scale,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: const Color(0xFFB0D0FF)
                            .withValues(alpha: opacity),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF7AB8FF)
                                .withValues(alpha: 0.55 * p),
                            blurRadius: 26,
                            spreadRadius: 6,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 22),
              const Text(
                'Нажми, чтобы начать',
                style: TextStyle(
                  color: Color(0xFF8B93A1),
                  fontSize: 13,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}