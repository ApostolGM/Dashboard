import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';

/// Звук запуска (3с): WebAudio-подобный синтез на Dart → WAV → temp → play.
class SplashSound {
  static AudioPlayer? _player;
  static bool _started = false;

  static Future<void> play() async {
    if (_started) return;
    _started = true;
    try {
      final tmp = await getTemporaryDirectory();
      final file = File('${tmp.path}/vibe_splash_3s.wav');
      if (!await file.exists()) {
        final wav = await Isolate.run(_generateWav);
        await file.writeAsBytes(wav, flush: true);
      }
      final player = AudioPlayer();
      _player = player;
      player.onPlayerComplete.listen((_) async {
        try { await player.dispose(); } catch (_) {}
        if (_player == player) _player = null;
        _started = false;
      });
      await player.play(DeviceFileSource(file.path));
    } catch (_) {
      _started = false;
    }
  }

  static Future<void> preload() async {
    try {
      final tmp = await getTemporaryDirectory();
      final file = File('${tmp.path}/vibe_splash_3s.wav');
      if (await file.exists()) return;
      final wav = await Isolate.run(_generateWav);
      await file.writeAsBytes(wav, flush: true);
    } catch (_) {}
  }
  
  static Future<void> stop() async {
    final p = _player;
    _player = null;
    try { await p?.stop(); } catch (_) {}
    try { await p?.dispose(); } catch (_) {}
    _started = false;
  }

  // ===================== SYNTHESIS =====================

  static const int _sr = 44100;
  static const double _dur = 3.4;

  static Uint8List _generateWav() {
    final n = (_sr * _dur).ceil();
    final L = Float32List(n);
    final R = Float32List(n);
    final sendL = Float32List(n);
    final sendR = Float32List(n);

    _impulse(L, R);
    _click(L, R);
    _noiseSweep(L, R);
    _tonalRamp(L, R, sendL, sendR);
    _chord(L, R, sendL, sendR);
    _sparkles(L, R, sendL, sendR);
    _finalLift(L, R);
    _delay(L, R, sendL, sendR);

    for (int i = 0; i < n; i++) {
      L[i] = _softClip(L[i]);
      R[i] = _softClip(R[i]);
    }
    return _encodeWav(L, R);
  }

  static double _expRamp(double f0, double f1, double t, double T) {
    if (T <= 0) return f1;
    final k = (t / T).clamp(0.0, 1.0);
    return f0 * math.pow(f1 / f0, k).toDouble();
  }

  static double _softClip(double x) => x / (1 + x.abs());

  static void _impulse(Float32List L, Float32List R) {
    const t0 = 0.04, dur = 0.38, gain = 0.34;
    final start = (t0 * _sr).toInt();
    final end = ((t0 + dur) * _sr).ceil().clamp(0, L.length);
    double phase = 0;
    for (int i = start; i < end; i++) {
      final t = (i - start) / _sr;
      final f = t < 0.22 ? _expRamp(165, 52, t, 0.22) : 52.0;
      phase += 2 * math.pi * f / _sr;
      final env = t < 0.016
          ? t / 0.016
          : math.pow(0.0001, (t - 0.016) / (dur - 0.016)).toDouble();
      final v = math.sin(phase) * env * gain;
      L[i] += v;
      R[i] += v;
    }
  }

  static void _click(Float32List L, Float32List R) {
    const t0 = 0.04, dur = 0.12, gain = 0.16;
    final start = (t0 * _sr).toInt();
    final end = ((t0 + dur) * _sr).ceil().clamp(0, L.length);
    double phase = 0;
    for (int i = start; i < end; i++) {
      final t = (i - start) / _sr;
      final f = t < 0.05 ? _expRamp(950, 380, t, 0.05) : 380.0;
      phase += 2 * math.pi * f / _sr;
      final env = t < 0.006
          ? t / 0.006
          : math.pow(0.0001, (t - 0.006) / 0.084).toDouble();
      final nrm = (phase / (2 * math.pi)) % 1.0;
      final tri = nrm < 0.25 ? nrm * 4 : nrm < 0.75 ? 2 - nrm * 4 : nrm * 4 - 4;
      final v = tri * env * gain;
      L[i] += v;
      R[i] += v;
    }
  }

  static void _noiseSweep(Float32List L, Float32List R) {
    const t0 = 0.14, dur = 1.7, gainPeak = 0.14;
    final start = (t0 * _sr).toInt();
    final end = ((t0 + dur) * _sr).ceil().clamp(0, L.length);
    final rng = math.Random(42);

    double x1 = 0, x2 = 0, y1 = 0, y2 = 0;
    double b0 = 0, b2 = 0, a1 = 0, a2 = 0;
    int sinceUpdate = 0;

    for (int i = start; i < end; i++) {
      final t = (i - start) / _sr;
      final f = t < 1.22
          ? _expRamp(280, 3600, t, 1.22)
          : _expRamp(3600, 1800, t - 1.22, 0.48);

      if (sinceUpdate <= 0) {
        final w0 = 2 * math.pi * f / _sr;
        final alpha = math.sin(w0) / (2 * 1.8);
        final cosw0 = math.cos(w0);
        final a0 = 1 + alpha;
        b0 = alpha / a0;
        b2 = -alpha / a0;
        a1 = -2 * cosw0 / a0;
        a2 = (1 - alpha) / a0;
        sinceUpdate = 32;
      }
      sinceUpdate--;

      final xin = rng.nextDouble() * 2 - 1;
      final yout = b0 * xin + b2 * x2 - a1 * y1 - a2 * y2;
      x2 = x1; x1 = xin; y2 = y1; y1 = yout;

      final env = t < 0.76
          ? t / 0.76
          : math.pow(0.0001, (t - 0.76) / (dur - 0.76)).toDouble();

      final v = yout * env * gainPeak;
      L[i] += v;
      R[i] += v;
    }
  }

  static void _tonalRamp(Float32List L, Float32List R, Float32List sendL, Float32List sendR) {
    _tonalOsc(L, R, sendL, sendR, freq: 146.83, saw: true, gain: 0.08);
    _tonalOsc(L, R, sendL, sendR, freq: 220.0, saw: false, gain: 0.11);
  }

  static void _tonalOsc(
    Float32List L, Float32List R, Float32List sendL, Float32List sendR, {
    required double freq, required bool saw, required double gain,
  }) {
    const t0 = 0.16, dur = 1.36;
    final start = (t0 * _sr).toInt();
    final end = ((t0 + dur) * _sr).ceil().clamp(0, L.length);
    double phase = 0, lp = 0;

    for (int i = start; i < end; i++) {
      final t = (i - start) / _sr;
      final f = _expRamp(freq * 0.5, freq * 2.0, t, 1.24);
      phase += 2 * math.pi * f / _sr;
      final nrm = (phase / (2 * math.pi)) % 1.0;
      final double w;
      if (saw) {
        w = 2 * nrm - 1;
      } else {
        w = nrm < 0.25 ? nrm * 4 : nrm < 0.75 ? 2 - nrm * 4 : nrm * 4 - 4;
      }
      final cutoff = t < 1.12 ? _expRamp(300, 2600, t, 1.12) : 2600.0;
      final lpCoef = 1 - math.exp(-2 * math.pi * cutoff / _sr);
      lp += lpCoef * (w - lp);
      final env = t < 0.84
          ? t / 0.84
          : math.pow(0.0001, (t - 0.84) / (dur - 0.84)).toDouble();
      final v = lp * env * gain;
      L[i] += v;
      R[i] += v;
      sendL[i] += v * 0.3;
      sendR[i] += v * 0.3;
    }
  }

  static void _chord(Float32List L, Float32List R, Float32List sendL, Float32List sendR) {
    const notes = [146.83, 220.0, 293.66, 369.99, 440.0, 554.37, 659.25];
    for (int i = 0; i < notes.length; i++) {
      final start = 1.00 + i * 0.044;
      final vol = i == 0 ? 0.11 : (i < 3 ? 0.085 : 0.07);
      final pan = ((i / (notes.length - 1)) * 1.4) - 0.7;
      _chordNote(L, R, sendL, sendR, freq: notes[i], start: start, vol: vol, pan: pan);
    }
  }

  static void _chordNote(
    Float32List L, Float32List R, Float32List sendL, Float32List sendR, {
    required double freq, required double start, required double vol, required double pan,
  }) {
    const dur = 1.84;
    final s0 = (start * _sr).toInt();
    final s1 = ((start + dur) * _sr).ceil().clamp(0, L.length);
    final panL = math.cos((pan + 1) * math.pi / 4);
    final panR = math.sin((pan + 1) * math.pi / 4);
    double p1 = 0, p2 = 0, lp = 0;

    for (int i = s0; i < s1; i++) {
      final t = (i - s0) / _sr;
      p1 += 2 * math.pi * freq / _sr;
      p2 += 2 * math.pi * freq * 1.004 / _sr;
      final n1 = (p1 / (2 * math.pi)) % 1.0;
      final tri = n1 < 0.25 ? n1 * 4 : n1 < 0.75 ? 2 - n1 * 4 : n1 * 4 - 4;
      final saw = 2 * ((p2 / (2 * math.pi)) % 1.0) - 1;
      final cutoff = _expRamp(3200, 900, t, 1.70);
      final lpCoef = 1 - math.exp(-2 * math.pi * cutoff / _sr);
      lp += lpCoef * ((tri + saw * 0.5) - lp);
      final env = t < 0.056
          ? t / 0.056
          : math.pow(0.0001, (t - 0.056) / (dur - 0.056)).toDouble();
      final v = lp * env * vol * 0.5;
      L[i] += v * panL;
      R[i] += v * panR;
      sendL[i] += v * panL * 0.35;
      sendR[i] += v * panR * 0.35;
    }
  }

  static void _sparkles(Float32List L, Float32List R, Float32List sendL, Float32List sendR) {
    const list = [
      [1.28, 1174.66, -0.5, 0.085],
      [1.52, 1479.98, 0.45, 0.08],
      [1.76, 1760.0, -0.25, 0.075],
      [2.00, 2217.46, 0.55, 0.065],
      [2.20, 2637.02, -0.15, 0.055],
    ];
    for (final s in list) {
      _sparkle(L, R, sendL, sendR,
        start: s[0], freq: s[1], pan: s[2], vol: s[3]);
    }
  }

  static void _sparkle(
    Float32List L, Float32List R, Float32List sendL, Float32List sendR, {
    required double start, required double freq, required double pan, required double vol,
  }) {
    const dur = 0.72;
    final s0 = (start * _sr).toInt();
    final s1 = ((start + dur) * _sr).ceil().clamp(0, L.length);
    final panL = math.cos((pan + 1) * math.pi / 4);
    final panR = math.sin((pan + 1) * math.pi / 4);
    double cp = 0, mp = 0;

    for (int i = s0; i < s1; i++) {
      final t = (i - s0) / _sr;
      final modDepth = t < 0.18 ? _expRamp(freq * 1.1, 15.0, t, 0.18) : 15.0;
      mp += 2 * math.pi * freq * 2 / _sr;
      final mod = math.sin(mp) * modDepth;
      cp += 2 * math.pi * (freq + mod) / _sr;
      final c = math.sin(cp);
      final env = t < 0.01
          ? t / 0.01
          : math.pow(0.0001, (t - 0.01) / (dur - 0.01)).toDouble();
      final v = c * env * vol;
      L[i] += v * panL;
      R[i] += v * panR;
      sendL[i] += v * panL * 0.3;
      sendR[i] += v * panR * 0.3;
    }
  }

  static void _finalLift(Float32List L, Float32List R) {
    const start = 1.88, dur = 1.12, gain = 0.14;
    final s0 = (start * _sr).toInt();
    final s1 = ((start + dur) * _sr).ceil().clamp(0, L.length);
    double phase = 0;
    for (int i = s0; i < s1; i++) {
      final t = (i - s0) / _sr;
      final f = t < 0.28 ? _expRamp(146.83, 293.66, t, 0.28) : 293.66;
      phase += 2 * math.pi * f / _sr;
      final env = t < 0.16
          ? t / 0.16
          : math.pow(0.0001, (t - 0.16) / (dur - 0.16)).toDouble();
      final v = math.sin(phase) * env * gain;
      L[i] += v;
      R[i] += v;
    }
  }

  static void _delay(Float32List L, Float32List R, Float32List sendL, Float32List sendR) {
    final ds = (0.22 * _sr).toInt();
    final n = L.length;
    final bufL = Float32List(n);
    final bufR = Float32List(n);
    const feedback = 0.22, wet = 0.2;
    final lpCoef = 1 - math.exp(-2 * math.pi * 3200 / _sr);
    double lpL = 0, lpR = 0;

    for (int i = 0; i < n; i++) {
      final dl = i >= ds ? bufL[i - ds] : 0.0;
      final dr = i >= ds ? bufR[i - ds] : 0.0;
      lpL += lpCoef * (dl - lpL);
      lpR += lpCoef * (dr - lpR);
      bufL[i] = sendL[i] + lpL * feedback;
      bufR[i] = sendR[i] + lpR * feedback;
      L[i] += lpL * wet;
      R[i] += lpR * wet;
    }
  }

  static Uint8List _encodeWav(Float32List L, Float32List R) {
    final n = L.length;
    final dataSize = n * 4;
    final buf = ByteData(44 + dataSize);

    void u8(int o, int v) => buf.setUint8(o, v);
    void u32(int o, int v) => buf.setUint32(o, v, Endian.little);
    void u16(int o, int v) => buf.setUint16(o, v, Endian.little);

    u8(0, 0x52); u8(1, 0x49); u8(2, 0x46); u8(3, 0x46);
    u32(4, 36 + dataSize);
    u8(8, 0x57); u8(9, 0x41); u8(10, 0x56); u8(11, 0x45);
    u8(12, 0x66); u8(13, 0x6D); u8(14, 0x74); u8(15, 0x20);
    u32(16, 16);
    u16(20, 1);
    u16(22, 2);
    u32(24, _sr);
    u32(28, _sr * 4);
    u16(32, 4);
    u16(34, 16);
    u8(36, 0x64); u8(37, 0x61); u8(38, 0x74); u8(39, 0x61);
    u32(40, dataSize);

    int off = 44;
    for (int i = 0; i < n; i++) {
      final l = (L[i].clamp(-1.0, 1.0) * 32767).toInt();
      final r = (R[i].clamp(-1.0, 1.0) * 32767).toInt();
      buf.setInt16(off, l, Endian.little); off += 2;
      buf.setInt16(off, r, Endian.little); off += 2;
    }
    return buf.buffer.asUint8List();
  }
}