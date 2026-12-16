import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:record/record.dart';

const nomsNotes = [
  'Do', 'Do♯', 'Ré', 'Ré♯', 'Mi', 'Fa', 'Fa♯', 'Sol', 'Sol♯', 'La', 'La♯', 'Si'
];
const _pasDiat = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6];
const _diese = [
  false, true, false, true, false, false, true, false, true, false, true, false
];

String nomNote(int m) => nomsNotes[((m % 12) + 12) % 12];
bool estDiese(int m) => _diese[((m % 12) + 12) % 12];
int positionDiat(int m) => (m ~/ 12 - 1) * 7 + _pasDiat[((m % 12) + 12) % 12];
double midiVersHz(num m) => 440 * math.pow(2, (m - 69) / 12).toDouble();
int midiDepuisHz(double hz) => (69 + 12 * math.log(hz / 440) / math.ln2).round();

class TypeVoix {
  final String nom;
  final int min;
  final int max;
  final int decalage;
  const TypeVoix(this.nom, this.min, this.max, this.decalage);
  String get plage =>
      '${nomNote(min)}${min ~/ 12 - 1} à ${nomNote(max)}${max ~/ 12 - 1}';
}

const typesVoix = [
  TypeVoix('Soprano', 60, 81, 0),
  TypeVoix('Alto', 55, 76, 0),
  TypeVoix('Ténor', 48, 69, 12),
  TypeVoix('Basse', 40, 62, 12),
];

/// Écart en centièmes de ton, sans tenir compte de l'octave.
double centsEntre(double hz, int cible) {
  final c = 1200 * math.log(hz / midiVersHz(cible)) / math.ln2;
  return (c + 600) % 1200 - 600;
}

// ---------------------------------------------------------------- notes

class Note {
  final int midi; // -1 = silence
  final double beats;
  Note(this.midi, this.beats);
}

class Segment {
  int midi;
  int n;
  Segment(this.midi, this.n);
}

class Analyse {
  final List<Segment> segments;
  final double fsec;
  Analyse(this.segments, this.fsec);
}

// ------------------------------------------------------- détection (YIN)

Float32List pcm16VersFloat(Uint8List b) {
  final n = b.length ~/ 2;
  final bd = ByteData.sublistView(b);
  final f = Float32List(n);
  for (var i = 0; i < n; i++) {
    f[i] = bd.getInt16(i * 2, Endian.little) / 32768.0;
  }
  return f;
}

Float32List decimer(Float32List x) {
  final n = x.length ~/ 2;
  final y = Float32List(n);
  for (var i = 0; i < n; i++) {
    y[i] = (x[2 * i] + x[2 * i + 1]) / 2;
  }
  return y;
}

/// Hauteur en Hz d'une trame (signal déjà décimé), -1 si pas de voix.
double hauteurTrame(Float32List y, int p, double s2) {
  const w = 512;
  final tmin = (s2 / 800).floor();
  final tmax = (s2 / 80).floor();
  if (p + w + tmax + 1 >= y.length) return -1;
  var e = 0.0;
  for (var j = 0; j < w; j++) {
    e += y[p + j] * y[p + j];
  }
  if (math.sqrt(e / w) < 0.006) return -1;
  final d = List<double>.filled(tmax + 2, 1.0);
  var cum = 0.0;
  for (var t = 1; t <= tmax; t++) {
    var s = 0.0;
    for (var j = 0; j < w; j++) {
      final a = y[p + j] - y[p + j + t];
      s += a * a;
    }
    cum += s;
    d[t] = cum > 0 ? s * t / cum : 1.0;
  }
  for (var t = tmin; t <= tmax; t++) {
    if (d[t] < 0.2) {
      while (t + 1 <= tmax && d[t + 1] < d[t]) {
        t++;
      }
      return s2 / t;
    }
  }
  return -1;
}

/// Hauteur de la fin d'un petit extrait (affichage en direct).
double hauteurDirect(Float32List x, double sr) {
  final y = decimer(x);
  final s2 = sr / 2;
  final tmax = (s2 / 80).floor();
  final p = math.max(0, y.length - 512 - tmax - 2);
  return hauteurTrame(y, p, s2);
}

Analyse analyser(Float32List x, double sr) {
  final y = decimer(x);
  final s2 = sr / 2;
  final tmax = (s2 / 80).floor();
  const h = 512;
  final out = <int>[];
  for (var p = 0; p + 512 + tmax + 1 < y.length; p += h) {
    final hz = hauteurTrame(y, p, s2);
    out.add(hz < 0 ? -1 : midiDepuisHz(hz));
  }
  final fsec = h / s2;
  for (var i = 1; i < out.length - 1; i++) {
    if (out[i - 1] == out[i + 1] && out[i] != out[i - 1]) out[i] = out[i - 1];
  }
  final r = <Segment>[];
  for (final v in out) {
    if (r.isNotEmpty && r.last.midi == v) {
      r.last.n++;
    } else {
      r.add(Segment(v, 1));
    }
  }
  for (final q in r) {
    if (q.midi >= 0 && q.n < 3) q.midi = -1;
  }
  final r2 = <Segment>[];
  for (final q in r) {
    if (r2.isNotEmpty && r2.last.midi == q.midi) {
      r2.last.n += q.n;
    } else {
      r2.add(Segment(q.midi, q.n));
    }
  }
  final r3 = <Segment>[];
  for (final q in r2) {
    if (q.midi < 0 && q.n < 5 && r3.isNotEmpty) {
      r3.last.n += q.n;
    } else {
      r3.add(q);
    }
  }
  while (r3.isNotEmpty && r3.first.midi < 0) {
    r3.removeAt(0);
  }
  while (r3.isNotEmpty && r3.last.midi < 0) {
    r3.removeLast();
  }
  return Analyse(r3, fsec);
}

List<Note> quantifier(Analyse a, double bpm) {
  const q = [0.5, 1.0, 2.0, 3.0, 4.0];
  return a.segments.map((s) {
    final b = s.n * a.fsec * bpm / 60;
    var k = q[0];
    for (final c in q) {
      if ((c - b).abs() < (k - b).abs()) k = c;
    }
    return Note(s.midi, k);
  }).toList();
}

/// Hauteur médiane (Hz) de ce qui est chanté, null si rien d'entendu.
double? hauteurMediane(Float32List x, double sr) {
  final y = decimer(x);
  final s2 = sr / 2;
  final tmax = (s2 / 80).floor();
  final v = <double>[];
  for (var p = 0; p + 512 + tmax + 1 < y.length; p += 512) {
    final hz = hauteurTrame(y, p, s2);
    if (hz > 0) v.add(hz);
  }
  if (v.length < 4) return null;
  v.sort();
  return v[v.length ~/ 2];
}

// ------------------------------------------------------------- micro

class Micro {
  static const sr = 44100;
  final AudioRecorder _rec = AudioRecorder();
  final BytesBuilder _buf = BytesBuilder(copy: true);
  StreamSubscription<Uint8List>? _sub;
  Uint8List _fin = Uint8List(0);

  Future<bool> demarrer(void Function(double hz) surHauteur) async {
    if (!await _rec.hasPermission()) return false;
    _buf.clear();
    _fin = Uint8List(0);
    final flux = await _rec.startStream(const RecordConfig(
      encoder: AudioEncoder.pcm16bits,
      sampleRate: sr,
      numChannels: 1,
    ));
    _sub = flux.listen((d) {
      _buf.add(d);
      final tout = Uint8List(_fin.length + d.length)
        ..setAll(0, _fin)
        ..setAll(_fin.length, d);
      _fin = tout.length > 8192
          ? Uint8List.fromList(tout.sublist(tout.length - 8192))
          : tout;
      surHauteur(hauteurDirect(pcm16VersFloat(_fin), sr.toDouble()));
    });
    return true;
  }

  Future<Float32List> arreter() async {
    await _sub?.cancel();
    _sub = null;
    await _rec.stop();
    return pcm16VersFloat(_buf.toBytes());
  }

  void liberer() {
    _sub?.cancel();
    _rec.dispose();
  }
}

// ----------------------------------------------------- voix « aaah »

const sr22 = 22050;

Uint8List versWav(List<double> s, int sr) {
  final n = s.length;
  final b = ByteData(44 + n * 2);
  void txt(int o, String t) {
    for (var i = 0; i < t.length; i++) {
      b.setUint8(o + i, t.codeUnitAt(i));
    }
  }

  txt(0, 'RIFF');
  b.setUint32(4, 36 + n * 2, Endian.little);
  txt(8, 'WAVE');
  txt(12, 'fmt ');
  b.setUint32(16, 16, Endian.little);
  b.setUint16(20, 1, Endian.little);
  b.setUint16(22, 1, Endian.little);
  b.setUint32(24, sr, Endian.little);
  b.setUint32(28, sr * 2, Endian.little);
  b.setUint16(32, 2, Endian.little);
  b.setUint16(34, 16, Endian.little);
  txt(36, 'data');
  b.setUint32(40, n * 2, Endian.little);
  for (var i = 0; i < n; i++) {
    final v = s[i].clamp(-1.0, 1.0) * 32767;
    b.setInt16(44 + i * 2, v.round(), Endian.little);
  }
  return b.buffer.asUint8List();
}

double _enveloppe(double f) {
  double g(double c, double w, double a) =>
      a * math.exp(-math.pow((f - c) / w, 2).toDouble());
  return g(800, 150, 1.0) + g(1200, 200, 0.7) + g(2800, 300, 0.25) + 0.05;
}

List<double> synthNote(double hz, double secondes) {
  final n = (secondes * sr22).round();
  final out = List<double>.filled(n, 0.0);
  final nh = math.max(1, math.min(30, (5000 / hz).floor()));
  final amp = List<double>.generate(nh, (i) => _enveloppe(hz * (i + 1)) / (i + 1));
  final somme = amp.fold<double>(0, (a, b) => a + b);
  final echelle = 0.55 / somme;
  var ph = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / sr22;
    final vib = 1 + 0.008 * math.sin(2 * math.pi * 5.5 * t);
    ph += 2 * math.pi * hz * vib / sr22;
    var v = 0.0;
    for (var h = 1; h <= nh; h++) {
      v += amp[h - 1] * math.sin(h * ph);
    }
    final att = math.min(1.0, t / 0.04);
    final rel = math.min(1.0, (secondes - t) / 0.06);
    out[i] = v * att * rel * echelle;
  }
  return out;
}

Uint8List noteWav(int midi, double secondes) =>
    versWav(synthNote(midiVersHz(midi), secondes), sr22);

List<double> melodieEchantillons(List<Note> notes, double bpm) {
  final tout = <double>[];
  for (final n in notes) {
    final sec = n.beats * 60 / bpm;
    if (n.midi < 0) {
      tout.addAll(List<double>.filled((sec * sr22).round(), 0.0));
    } else {
      tout.addAll(synthNote(midiVersHz(n.midi), sec));
    }
  }
  return tout;
}

Uint8List melodieWav(List<Note> notes, double bpm) {
  final tout = melodieEchantillons(notes, bpm);
  tout.addAll(List<double>.filled(sr22 ~/ 4, 0.0));
  return versWav(tout, sr22);
}

/// Mélange plusieurs voix qui chantent ensemble.
Uint8List melangeWav(List<List<Note>> voix, double bpm) {
  final pistes = [for (final v in voix) melodieEchantillons(v, bpm)];
  var n = 0;
  for (final p in pistes) {
    if (p.length > n) n = p.length;
  }
  final mix = List<double>.filled(n + sr22 ~/ 4, 0.0);
  for (final p in pistes) {
    for (var i = 0; i < p.length; i++) {
      mix[i] += p[i];
    }
  }
  final k = 1.3 / math.max(1, pistes.length);
  for (var i = 0; i < mix.length; i++) {
    mix[i] *= k;
  }
  return versWav(mix, sr22);
}


// ------------------------------------------- calculs en arrière-plan
// Ces fonctions ne sont volontairement pas « async » : la fonction lancée
// dans l'isolat ne doit rien capturer d'autre que ses arguments.

Future<Analyse> analyserAsync(Float32List pcm, double sr) =>
    Isolate.run(() => analyser(pcm, sr));

Future<Uint8List> melodieWavAsync(List<Note> notes, double bpm) =>
    Isolate.run(() => melodieWav(notes, bpm));

Future<Uint8List> melangeWavAsync(List<List<Note>> voix, double bpm) =>
    Isolate.run(() => melangeWav(voix, bpm));

Future<double?> hauteurMedianeAsync(Float32List pcm, double sr) =>
    Isolate.run(() => hauteurMediane(pcm, sr));
