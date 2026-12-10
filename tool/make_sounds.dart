// Writes the game's sounds into assets/audio/: every one synthesised here,
// so the template carries no audio file nobody can make again.
//
//   dart run tool/make_sounds.dart
//
// 16-bit PCM WAV, which every platform's audio decodes. The sounds placed
// in 3-D are mono (a point has one channel); the music and the wind are
// stereo. A loop ends exactly where it starts — its filters, echoes and
// tails carry round from the end to the beginning — so it repeats without
// a click. The same code always makes the same files.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

const _rate = 44100;
const _lowRate = 22050; // the music and the wind: soft sounds, half the size

void main() {
  Directory('assets/audio').createSync(recursive: true);
  for (var i = 0; i < 4; i++) {
    _write('footstep_${i + 1}', [_footstep(i)], peak: 0.5);
  }
  _write('jump', [_jump()], peak: 0.55);
  _write('land', [_land()], peak: 0.8);
  _write('coin', [_coin()], peak: 0.7);
  _write('checkpoint', [_checkpoint()], peak: 0.7);
  _write('respawn', [_respawn()], peak: 0.65);
  _write('impact', [_impact()], peak: 0.8);
  _write('orb_hum', [_orbHum()], peak: 0.6, loop: true);
  _write('lift_motor', [_liftMotor()], peak: 0.6, loop: true);
  _write('coin_sparkle', [_coinSparkle()], peak: 0.5, loop: true);
  _write('wind', _wind(), rate: _lowRate, peak: 0.5, loop: true);
  _write('music', _music(), rate: _lowRate, peak: 0.7, loop: true);
}

// ── The sounds ─────────────────────────────────────────────────────────────

/// A step on grass and earth: a soft thump, then a crunch, heel then toe.
Float64List _footstep(int variant) {
  final r = math.Random(10 + variant);
  final out = _buffer(0.2);
  final thump = 70.0 + r.nextDouble() * 25;
  final centre = 600.0 + r.nextDouble() * 500;
  for (var i = 0; i < out.length; i++) {
    final t = i / _rate;
    // The heel's weight: a low sine that drops as it dies.
    out[i] = math.sin(2 * math.pi * thump * t * (1 - t * 1.5)) *
        math.exp(-t / 0.035) *
        0.8;
  }
  final crunch = _svf(_noise(out.length, r), centre, 1.6, _BandPass());
  final toe = (0.035 + r.nextDouble() * 0.02) * _rate;
  for (var i = 0; i < out.length; i++) {
    final t = i / _rate;
    final heel = _ar(t, 0.002, 0.03);
    final ts = (i - toe) / _rate;
    final toeEnv = ts < 0 ? 0.0 : _ar(ts, 0.002, 0.045) * 0.7;
    out[i] += crunch[i] * (heel + toeEnv) * 1.4;
  }
  return out;
}

/// A short breath of air going up, with a light rising tone.
Float64List _jump() {
  final r = math.Random(20);
  final out = _buffer(0.28);
  final air = _noise(out.length, r);
  final band = _BandPass();
  var phase = 0.0;
  for (var i = 0; i < out.length; i++) {
    final t = i / _rate;
    final sweep = 350 + 1600 * (t / 0.28);
    final env = _ar(t, 0.03, 0.12);
    out[i] = band.next(air[i], sweep, 1.2) * env * 1.2;
    phase += (230 + 260 * t / 0.28) / _rate;
    out[i] += math.sin(2 * math.pi * phase) * env * 0.18;
  }
  return out;
}

/// Feet coming down: a deep thud and a scatter of earth.
Float64List _land() {
  final r = math.Random(30);
  final out = _buffer(0.4);
  final dust = _onePoleLow(_noise(out.length, r), 900);
  for (var i = 0; i < out.length; i++) {
    final t = i / _rate;
    out[i] = math.sin(2 * math.pi * 58 * t * (1 - t)) * math.exp(-t / 0.08) +
        dust[i] * _ar(t, 0.003, 0.09) * 1.3;
  }
  return out;
}

/// The coin: two bright bell notes, B5 then E6.
Float64List _coin() {
  final out = _buffer(0.7);
  _bell(out, 987.77, 0, 0.09, 0.6);
  _bell(out, 1318.51, 0.075, 0.5, 0.9);
  return out;
}

/// A checkpoint: a rising C major arpeggio, ringing on.
Float64List _checkpoint() {
  final out = _buffer(1.5);
  const notes = [523.25, 659.25, 783.99, 1046.5];
  for (var n = 0; n < notes.length; n++) {
    _bell(out, notes[n], n * 0.09, 0.9, 0.55 + n * 0.1);
  }
  return out;
}

/// Coming back: a swell that rises and shimmers, then is gone.
Float64List _respawn() {
  final r = math.Random(60);
  final out = _buffer(0.9);
  final air = _noise(out.length, r);
  final band = _BandPass();
  var phase = 0.0;
  for (var i = 0; i < out.length; i++) {
    final t = i / _rate;
    final env = math.pow(math.sin(math.pi * math.min(1.0, t / 0.9)), 1.6).toDouble();
    phase += (320 + 700 * t / 0.9) / _rate;
    final shimmer = 0.6 + 0.4 * math.sin(2 * math.pi * 14 * t);
    out[i] = (math.sin(2 * math.pi * phase) * 0.5 +
            math.sin(2 * math.pi * phase * 2.01) * 0.2) *
        env *
        shimmer;
    out[i] += band.next(air[i], 1200 + 2400 * t / 0.9, 2.5) * env * 0.5;
  }
  return out;
}

/// Something solid bumping into something: a short wooden knock.
Float64List _impact() {
  final r = math.Random(70);
  final out = _buffer(0.25);
  final knock = _svf(_noise(out.length, r), 520, 3, _BandPass());
  for (var i = 0; i < out.length; i++) {
    final t = i / _rate;
    out[i] = math.sin(2 * math.pi * 115 * t) * math.exp(-t / 0.04) * 0.9 +
        math.sin(2 * math.pi * 287 * t) * math.exp(-t / 0.025) * 0.35 +
        knock[i] * _ar(t, 0.001, 0.03) * 1.5;
  }
  return out;
}

/// The orb's hum: a soft, slowly breathing chord. Every partial makes a
/// whole number of cycles in the loop's two seconds, so it loops as it is.
Float64List _orbHum() {
  const seconds = 2.0;
  final out = _buffer(seconds);
  // (Hz, level): 220.5 against 220 beats once every two seconds.
  const partials = [(110.0, 0.5), (165.0, 0.25), (220.0, 0.3), (220.5, 0.3), (330.0, 0.12), (880.0, 0.05)];
  for (var i = 0; i < out.length; i++) {
    final t = i / _rate;
    var v = 0.0;
    for (final (hz, level) in partials) {
      v += math.sin(2 * math.pi * hz * t) * level;
    }
    // Breathing twice a loop.
    out[i] = v * (0.8 + 0.2 * math.sin(2 * math.pi * t / (seconds / 2)));
  }
  return out;
}

/// The lift's motor: an electric drone with a whine and a mechanical rumble.
Float64List _liftMotor() {
  const seconds = 2.0;
  final r = math.Random(90);
  final out = _buffer(seconds);
  // A band-limited sawtooth at 60 Hz: harmonics falling as 1/n.
  for (var i = 0; i < out.length; i++) {
    final t = i / _rate;
    var saw = 0.0;
    for (var n = 1; n <= 24; n++) {
      saw += math.sin(2 * math.pi * 60 * n * t) / n;
    }
    out[i] = saw * 0.35;
  }
  final drone = _loopLow(out, 700);
  // The whine wavers a little: its vibrato averages out over the loop, so
  // the phase is whole cycles at the end.
  var phase = 0.0;
  final rumble = _loopLow(_noise(out.length, r), 180);
  for (var i = 0; i < out.length; i++) {
    final t = i / _rate;
    final hz = 480 + 6 * math.sin(2 * math.pi * 2 * t);
    drone[i] += math.sin(2 * math.pi * phase) * 0.12 + rumble[i] * 1.6;
    phase += hz / _rate;
  }
  return drone;
}

/// The coin's sparkle: a few high glints, scattered over a loop that wraps.
Float64List _coinSparkle() {
  const seconds = 2.0;
  final r = math.Random(100);
  final out = _buffer(seconds);
  for (var g = 0; g < 7; g++) {
    final at = r.nextDouble() * seconds;
    final hz = 2400 + r.nextDouble() * 2200;
    final level = 0.4 + r.nextDouble() * 0.6;
    final start = (at * _rate).round();
    final length = (0.25 * _rate).round();
    for (var i = 0; i < length; i++) {
      final t = i / _rate;
      final v = math.sin(2 * math.pi * hz * t) * _ar(t, 0.002, 0.06) * level;
      out[(start + i) % out.length] += v; // a tail past the end wraps round
    }
  }
  return out;
}

/// Wind over open ground, in stereo: gusts that come and go, a little
/// different on each side.
List<Float64List> _wind() {
  const seconds = 6.0;
  final channels = <Float64List>[];
  for (var c = 0; c < 2; c++) {
    final r = math.Random(110 + c);
    final noise = _noise((seconds * _lowRate).round(), r);
    final band = _BandPass();
    final out = Float64List(noise.length);
    // Twice round the loop, keeping the second: the filter carries over
    // the seam.
    for (var pass = 0; pass < 2; pass++) {
      for (var i = 0; i < noise.length; i++) {
        final t = i / _lowRate;
        final lfo = math.sin(2 * math.pi * (t / seconds * 2) + c * 1.7);
        final centre = 380 + 220 * lfo + 60 * math.sin(2 * math.pi * t / seconds * 5);
        final v = band.next(noise[i], centre, 0.9, rate: _lowRate);
        final gust = 0.55 + 0.45 * math.sin(2 * math.pi * t / seconds * 3 + c);
        out[i] = v * gust;
      }
    }
    channels.add(out);
  }
  return channels;
}

/// Sixteen seconds of calm music for exploring: pad, bass, a plucked
/// arpeggio and a shaker, at 120 beats a minute — Cmaj7, Am7, Fmaj7, G6,
/// two bars each — with an echo and a room that carry over the loop.
List<Float64List> _music() {
  const seconds = 16.0;
  const beat = 0.5;
  final n = (seconds * _lowRate).round();
  final left = Float64List(n), right = Float64List(n);
  final r = math.Random(120);

  // MIDI notes.
  const chords = [
    [48, 52, 55, 59], // Cmaj7
    [45, 48, 52, 55], // Am7
    [41, 45, 48, 52], // Fmaj7
    [43, 47, 50, 52], // G6
  ];
  double hz(int note) => 440 * math.pow(2, (note - 69) / 12).toDouble();

  void add(Float64List into, int at, Float64List sound, double gain) {
    for (var i = 0; i < sound.length; i++) {
      into[(at + i) % n] += sound[i] * gain;
    }
  }

  for (var c = 0; c < chords.length; c++) {
    final start = (c * 4 * seconds / 16 * _lowRate).round(); // 4 s a chord
    final chord = chords[c];
    // Pad: the chord an octave up, soft and slightly detuned left from right.
    for (final note in chord) {
      add(left, start, _pad(hz(note + 12) * 0.997, 4.6), 0.11);
      add(right, start, _pad(hz(note + 12) * 1.003, 4.6), 0.11);
    }
    // Bass on beats one and three.
    for (var b = 0; b < 8; b += 2) {
      final at = start + (b * beat * _lowRate).round();
      final bass = _pluck(hz(chord[0] - 12), 0.9, bright: 0.2);
      add(left, at, bass, 0.5);
      add(right, at, bass, 0.5);
    }
    // Arpeggio: eighth notes up the chord and back, left of centre then right.
    const pattern = [0, 1, 2, 3, 2, 1, 2, 3];
    for (var e = 0; e < 16; e++) {
      final at = start + (e * beat / 2 * _lowRate).round();
      final note = chord[pattern[e % pattern.length]] + 24;
      final pluck = _pluck(hz(note), 0.6, bright: 0.6);
      final side = e.isEven ? 0.35 : 0.65;
      add(left, at, pluck, 0.16 * (1 - side) * 2);
      add(right, at, pluck, 0.16 * side * 2);
    }
  }
  // Shaker on the off-beats.
  for (var b = 0; b < 32; b++) {
    final at = ((b + 0.5) * beat * _lowRate).round();
    final shake = _shaker(r);
    add(left, at, shake, 0.05);
    add(right, at, shake, 0.04);
  }
  // A dotted-eighth echo, crossing sides, carried round the loop.
  final delay = (beat * 0.75 * _lowRate).round();
  for (var pass = 0; pass < 2; pass++) {
    for (var i = 0; i < n; i++) {
      final j = (i - delay) % n;
      final l = left[i], rr = right[i];
      left[i] = l + right[j < 0 ? j + n : j] * 0.22;
      right[i] = rr + left[j < 0 ? j + n : j] * 0.22;
    }
  }
  return [_room(left, 0), _room(right, 1)];
}

// ── Instruments ────────────────────────────────────────────────────────────

/// A bell-like tone into [out]: partials falling away, struck at [at] s.
void _bell(Float64List out, double hz, double at, double decay, double level) {
  final start = (at * _rate).round();
  const partials = [(1.0, 1.0), (2.0, 0.35), (3.01, 0.15), (4.2, 0.06)];
  for (var i = start; i < out.length; i++) {
    final t = (i - start) / _rate;
    var v = 0.0;
    for (final (ratio, weight) in partials) {
      v += math.sin(2 * math.pi * hz * ratio * t) * weight * math.exp(-t * ratio / decay);
    }
    out[i] += v * level * math.min(1.0, t / 0.002);
  }
}

/// A plucked string: harmonics that die faster the higher they are.
Float64List _pluck(double hz, double seconds, {double bright = 0.5}) {
  final out = Float64List((seconds * _lowRate).round());
  for (var i = 0; i < out.length; i++) {
    final t = i / _lowRate;
    var v = 0.0;
    for (var h = 1; h <= 6; h++) {
      if (hz * h > _lowRate / 2.2) break;
      v += math.sin(2 * math.pi * hz * h * t) *
          math.pow(bright, h - 1) *
          math.exp(-t * (2.5 + h * 1.5));
    }
    out[i] = v * math.min(1.0, t / 0.004);
  }
  return out;
}

/// A soft pad: a few detuned triangles, slow in and slow out.
Float64List _pad(double hz, double seconds) {
  final out = Float64List((seconds * _lowRate).round());
  for (var i = 0; i < out.length; i++) {
    final t = i / _lowRate;
    var v = 0.0;
    for (final detune in const [0.996, 1.0, 1.004]) {
      final p = (hz * detune * t) % 1.0;
      v += 1 - 4 * (p - 0.5).abs(); // triangle
    }
    final env = math.min(1.0, t / 1.2) * math.min(1.0, (seconds - t) / 1.2);
    out[i] = v / 3 * env;
  }
  return _onePoleLow(out, 1800, rate: _lowRate);
}

/// A shaker: a hiss of high noise, quick in and out.
Float64List _shaker(math.Random r) {
  final out = Float64List((0.09 * _lowRate).round());
  var last = 0.0;
  for (var i = 0; i < out.length; i++) {
    final t = i / _lowRate;
    final white = r.nextDouble() * 2 - 1;
    final high = white - last; // a crude high-pass
    last = white;
    out[i] = high * _ar(t, 0.01, 0.03);
  }
  return out;
}

/// A small room: Schroeder's four combs and two all-passes, run twice round
/// the loop so the reverb's tail at the end sounds at the start.
Float64List _room(Float64List dry, int side) {
  final n = dry.length;
  final combs = [1116, 1188, 1277, 1356].map((d) => (d * _lowRate / 44100).round() + side * 11).toList();
  final wet = Float64List(n);
  for (final d in combs) {
    final line = Float64List(d);
    var at = 0, low = 0.0;
    for (var pass = 0; pass < 2; pass++) {
      for (var i = 0; i < n; i++) {
        final y = line[at];
        low = y * 0.8 + low * 0.2; // damping
        line[at] = dry[i] + low * 0.78;
        at = (at + 1) % d;
        if (pass == 1) wet[i] += y * 0.25;
      }
    }
  }
  var out = wet;
  for (final d in [556, 441]) {
    final size = (d * _lowRate / 44100).round();
    final line = Float64List(size);
    final next = Float64List(n);
    var at = 0;
    for (var pass = 0; pass < 2; pass++) {
      for (var i = 0; i < n; i++) {
        final buffered = line[at];
        final y = -out[i] + buffered;
        line[at] = out[i] + buffered * 0.5;
        at = (at + 1) % size;
        next[i] = y;
      }
    }
    out = next;
  }
  final mixed = Float64List(n);
  for (var i = 0; i < n; i++) {
    mixed[i] = dry[i] * 0.8 + out[i] * 0.3;
  }
  return mixed;
}

// ── Building blocks ────────────────────────────────────────────────────────

Float64List _buffer(double seconds) => Float64List((seconds * _rate).round());

Float64List _noise(int length, math.Random r) =>
    Float64List.fromList(List.generate(length, (_) => r.nextDouble() * 2 - 1));

/// Attack then exponential release: 0 → 1 over [attack] s, then falling
/// by e every [release] s.
double _ar(double t, double attack, double release) =>
    t < attack ? t / attack : math.exp(-(t - attack) / release);

/// A one-pole low-pass at [hz].
Float64List _onePoleLow(Float64List input, double hz, {int rate = _rate}) {
  final k = 1 - math.exp(-2 * math.pi * hz / rate);
  final out = Float64List(input.length);
  var y = 0.0;
  for (var i = 0; i < input.length; i++) {
    y += k * (input[i] - y);
    out[i] = y;
  }
  return out;
}

/// [_onePoleLow] for a loop: twice round, keeping the second, so the
/// filter is the same at the seam.
Float64List _loopLow(Float64List input, double hz) {
  final k = 1 - math.exp(-2 * math.pi * hz / _rate);
  final out = Float64List(input.length);
  var y = 0.0;
  for (var pass = 0; pass < 2; pass++) {
    for (var i = 0; i < input.length; i++) {
      y += k * (input[i] - y);
      out[i] = y;
    }
  }
  return out;
}

/// [input] through a band-pass at a fixed [hz].
Float64List _svf(Float64List input, double hz, double q, _BandPass band) {
  final out = Float64List(input.length);
  for (var i = 0; i < input.length; i++) {
    out[i] = band.next(input[i], hz, q);
  }
  return out;
}

/// A state-variable band-pass (Chamberlin), retunable sample by sample.
class _BandPass {
  double _low = 0, _band = 0;

  double next(double x, double hz, double q, {int rate = _rate}) {
    final f = 2 * math.sin(math.pi * math.min(hz, rate / 6) / rate);
    _low += f * _band;
    final high = x - _low - _band / q;
    _band += f * high;
    return _band;
  }
}

// ── WAV ────────────────────────────────────────────────────────────────────

/// Writes [channels] (one for mono) as assets/audio/[name].wav, scaled so
/// its loudest sample is [peak]. A sound that is not a [loop] fades in and
/// out over a few milliseconds, so it starts and stops without a click.
void _write(
  String name,
  List<Float64List> channels, {
  int rate = _rate,
  double peak = 0.8,
  bool loop = false,
}) {
  if (!loop) {
    final fadeIn = (0.002 * rate).round(), fadeOut = (0.012 * rate).round();
    for (final c in channels) {
      for (var i = 0; i < fadeIn && i < c.length; i++) {
        c[i] *= i / fadeIn;
      }
      for (var i = 0; i < fadeOut && i < c.length; i++) {
        c[c.length - 1 - i] *= i / fadeOut;
      }
    }
  }
  var max = 1e-9;
  for (final c in channels) {
    for (final v in c) {
      max = math.max(max, v.abs());
    }
  }
  final scale = peak / max;
  final frames = channels.first.length;
  final count = channels.length;
  final data = ByteData(44 + frames * count * 2);
  void text(int at, String s) {
    for (var i = 0; i < s.length; i++) {
      data.setUint8(at + i, s.codeUnitAt(i));
    }
  }

  text(0, 'RIFF');
  data.setUint32(4, 36 + frames * count * 2, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  data
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little) // PCM
    ..setUint16(22, count, Endian.little)
    ..setUint32(24, rate, Endian.little)
    ..setUint32(28, rate * count * 2, Endian.little)
    ..setUint16(32, count * 2, Endian.little)
    ..setUint16(34, 16, Endian.little);
  text(36, 'data');
  data.setUint32(40, frames * count * 2, Endian.little);
  var at = 44;
  for (var i = 0; i < frames; i++) {
    for (final c in channels) {
      final v = (c[i] * scale * 32767).round().clamp(-32768, 32767);
      data.setInt16(at, v, Endian.little);
      at += 2;
    }
  }
  final file = File('assets/audio/$name.wav')..writeAsBytesSync(data.buffer.asUint8List());
  final kind = count == 1 ? 'mono' : 'stereo';
  stdout.writeln('${file.path}: $kind, ${(frames / rate).toStringAsFixed(2)} s, ${file.lengthSync() ~/ 1024} KB');
}
