part of 'paint_art_test.dart';

// Ember Rush: an endless night drive. The 3D models come from Blender
// (tool/blender/rush_models.py); this paints the results panel and makes
// the synthwave loop and the sounds.

const _rush = 'rush';

Future<void> _paintRush() async {
  await _png(_rush, 'panel.png', 840, 520, (c) {
    const r = Rect.fromLTWH(24, 24, 792, 472);
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(34));
    c.drawRRect(rr, _glow(const Color(0x88F472B6), 20));
    c.drawRRect(rr, _linear(r, const [Color(0xF2160A2A), Color(0xF20A0614)]));
    c.drawRRect(rr, _stroke(const Color(0xFF22D3EE), 2.5));
    c.drawLine(const Offset(120, 120), const Offset(720, 120), _stroke(const Color(0x66F472B6), 2));
  });

  _writeWav(_rush, 'rush.wav', _rushTheme());
  final crashLp = _LowPass();
  _writeWav(_rush, 'crash.wav', _effect(1.4, (t) {
    final thud = math.sin(2 * math.pi * (50 + 90 * math.exp(-t * 18)) * t) * math.exp(-t * 6);
    final noise = crashLp.process(_noise(), 2600 * math.exp(-t * 3) + 200) * math.exp(-t * 3.5) * 1.6;
    final clank = (math.sin(2 * math.pi * 820 * t) + math.sin(2 * math.pi * 1290 * t)) * math.exp(-t * 9) * 0.25;
    return thud + noise + clank;
  }, peak: 0.85));
  final boostLp = _LowPass();
  _writeWav(_rush, 'boost.wav', _effect(0.9, (t) {
    final cutoff = 400 + 5000 * (t / 0.9);
    final env = t < 0.1 ? t / 0.1 : math.exp(-(t - 0.1) * 2.5);
    return (boostLp.process(_noise(), cutoff) * 1.2 + math.sin(2 * math.pi * (120 + 380 * t) * t) * 0.35) * env;
  }, peak: 0.6));
  final whooshLp = _LowPass();
  _writeWav(_rush, 'whoosh.wav', _effect(0.45, (t) {
    final env = math.sin(math.pi * t / 0.45);
    return whooshLp.process(_noise(), 900 + 2600 * env) * env * env * 1.3;
  }, peak: 0.45));
  _writeWav(_rush, 'pickup.wav', _effect(0.6, (t) {
    var v = 0.0;
    for (final (k, f) in [(0, 880.0), (1, 1108.7), (2, 1318.5), (3, 1760.0)]) {
      final s = t - k * 0.05;
      if (s > 0) v += math.sin(2 * math.pi * f * s) * math.exp(-s * 7);
    }
    return v * 0.3;
  }, peak: 0.5));
  _writeWav(_rush, 'beep.wav', _effect(0.2, (t) => math.sin(2 * math.pi * 880 * t) * (t < 0.15 ? 1 : (0.2 - t) / 0.05) * 0.5, peak: 0.45));
  _writeWav(_rush, 'go.wav', _effect(0.6, (t) => (math.sin(2 * math.pi * 1320 * t) + 0.4 * math.sin(2 * math.pi * 1980 * t)) * math.exp(-t * 3) * 0.4, peak: 0.5));
}

/// A driving synthwave loop in A minor, 118 bpm: pulsing bass, an arpeggio
/// through a delay, a lead from bar 8, four-on-the-floor drums.
List<double> _rushTheme() {
  const bpm = 118.0;
  const beat = 60 / bpm;
  const bars = 16;
  final out = List<double>.filled((bars * 4 * beat * _rate).round(), 0);
  final echo = List<double>.filled(out.length, 0);
  const chords = [[45, 48, 52], [41, 45, 48], [48, 52, 55], [43, 47, 50]]; // Am F C G
  const lead = [76, 74, 72, 71, 72, 74, 76, 79, 81, 79, 76, 74, 72, 74, 71, -1];
  for (var bar = 0; bar < bars; bar++) {
    final chord = chords[bar % 4];
    final t0 = bar * 4 * beat;
    for (final n in chord) {
      _synthNote(out, t0, 4 * beat, _hz(n + 12), voices: 3, detune: 0.014, bright: 1800, dark: 600, gain: 0.04, a: 0.3, d: 0.4, s: 0.8, r: 0.4);
    }
    for (var k = 0; k < 8; k++) {
      _synthNote(out, t0 + k * beat / 2, beat / 2 - 0.03, _hz(chord[0] - 12), voices: 2, detune: 0.006, bright: 1400, dark: 220, gain: 0.24, a: 0.002, d: 0.09, s: 0.45, r: 0.03);
    }
    final arp = [chord[0] + 24, chord[1] + 24, chord[2] + 24, chord[1] + 24];
    for (var k = 0; k < 16; k++) {
      _synthNote(echo, t0 + k * beat / 4, beat / 5, _hz(arp[k % 4]), voices: 2, detune: 0.004, bright: 4200, dark: 900, gain: 0.035, a: 0.002, d: 0.08, s: 0.2, r: 0.05);
    }
    if (bar >= 8) {
      for (var k = 0; k < 2; k++) {
        final n = lead[((bar - 8) * 2 + k) % lead.length];
        if (n >= 0) _synthNote(echo, t0 + k * 2 * beat, 2 * beat - 0.05, _hz(n), voices: 3, detune: 0.01, bright: 3200, dark: 1200, gain: 0.06, a: 0.02, d: 0.3, s: 0.6, r: 0.2);
      }
    }
    for (var k = 0; k < 4; k++) {
      _kick(out, t0 + k * beat, gain: 0.7);
      if (k == 1 || k == 3) _snare(out, t0 + k * beat, gain: 0.32);
      _hat(out, t0 + k * beat + beat / 2, gain: 0.08);
      _hat(out, t0 + k * beat + beat / 4, gain: 0.04, decay: 90);
      _hat(out, t0 + k * beat + 3 * beat / 4, gain: 0.04, decay: 90);
    }
  }
  _delay(echo, beat * 0.75, 0.38, 0.55);
  for (var i = 0; i < out.length; i++) {
    out[i] += echo[i];
  }
  return _master(out);
}
