import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:notevoix/export_fichiers.dart';
import 'package:notevoix/import_son.dart';
import 'package:notevoix/main.dart';
import 'package:notevoix/moteur.dart';
import 'package:notevoix/partitions.dart';

enum Lecture { aucune, partition, voix }

class ElevePage extends StatefulWidget {
  final TypeVoix? voix;
  const ElevePage({super.key, this.voix});

  @override
  State<ElevePage> createState() => _ElevePageState();
}

class _ElevePageState extends State<ElevePage> {
  final _micro = Micro();
  final _player = AudioPlayer();
  bool _enreg = false;
  int _sec = 0;
  Timer? _timer;
  double _live = -1;
  String _statut = 'Appuie sur le micro et fredonne une mélodie.';
  Float32List? _voix;
  double _srVoix = 44100;
  String _titre = 'Partition NoteVoix';
  Analyse? _analyse;
  List<Note> _notes = [];
  double _bpm = 90;
  int _decalage = 0;
  int _mesure = 4;
  Lecture _lecture = Lecture.aucune;

  @override
  void initState() {
    super.initState();
    _decalage = widget.voix?.decalage ?? 0;
    _player.onPlayerComplete.listen((_) {
      if (mounted) {
        setState(() {
          _lecture = Lecture.aucune;
          _statut = 'Lecture terminée.';
        });
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _micro.liberer();
    _player.dispose();
    super.dispose();
  }

  Future<void> _arreterLecture() async {
    await _player.stop();
    if (mounted) setState(() => _lecture = Lecture.aucune);
  }

  Future<void> _basculer() async {
    if (_enreg) {
      await _finirEnregistrement();
      return;
    }
    await _arreterLecture();
    final ok = await _micro.demarrer((hz) {
      if (mounted) setState(() => _live = hz);
    });
    if (!ok) {
      setState(() => _statut =
          'Le micro est refusé. Autorise-le dans les réglages du téléphone.');
      return;
    }
    setState(() {
      _enreg = true;
      _sec = 0;
      _statut = 'Fredonne ta mélodie, puis appuie de nouveau pour arrêter.';
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _sec++);
      if (_sec >= 120) _finirEnregistrement();
    });
  }

  Future<void> _finirEnregistrement() async {
    _timer?.cancel();
    final pcm = await _micro.arreter();
    setState(() {
      _enreg = false;
      _live = -1;
      _statut = 'Analyse en cours…';
    });
    _voix = pcm;
    _srVoix = Micro.sr.toDouble();
    await _analyserEtMontrer(pcm, _srVoix);
  }

  Future<void> _analyserEtMontrer(Float32List pcm, double sr) async {
    Analyse a;
    try {
      a = await analyserAsync(pcm, sr);
    } catch (e) {
      if (mounted) setState(() => _statut = 'L’analyse a échoué : $e');
      return;
    }
    if (!mounted) return;
    _analyse = a;
    final notes = quantifier(a, _bpm);
    setState(() {
      _notes = notes;
      final nb = notes.where((n) => n.midi >= 0).length;
      final v = widget.voix;
      final hors = v == null
          ? 0
          : notes
              .where((n) => n.midi >= 0 && (n.midi < v.min || n.midi > v.max))
              .length;
      _statut = nb == 0
          ? 'Je n’ai pas entendu de notes. Chante plus près du micro, dans un endroit calme.'
          : '$nb notes trouvées${hors > 0 ? ', dont $hors hors de ta voix' : ''}. Appuie sur Écouter pour les réentendre.';
    });
  }

  Future<void> _importer() async {
    if (_enreg) return;
    await _arreterLecture();
    setState(() => _statut = 'Choisis un fichier son ou une vidéo…');
    try {
      final s = await importerSon();
      if (s == null) {
        if (mounted) setState(() => _statut = 'Aucun fichier choisi.');
        return;
      }
      if (mounted) setState(() => _statut = 'Analyse en cours…');
      _voix = s.pcm;
      _srVoix = s.sr;
      await _analyserEtMontrer(s.pcm, s.sr);
    } catch (e) {
      if (mounted) {
        setState(() => _statut =
            'Ce fichier n’a pas pu être lu : $e');
      }
    }
  }

  Future<void> _jouerPartition() async {
    if (_lecture == Lecture.partition) {
      await _arreterLecture();
      return;
    }
    if (_notes.isEmpty) {
      setState(() => _statut = 'Fredonne d’abord une mélodie.');
      return;
    }
    await _arreterLecture();
    setState(() {
      _lecture = Lecture.partition;
      _statut = 'Préparation du son…';
    });
    final notes = _notes;
    final bpm = _bpm;
    Uint8List wav;
    try {
      wav = await melodieWavAsync(notes, bpm);
    } catch (e) {
      if (mounted) {
        setState(() {
          _lecture = Lecture.aucune;
          _statut = 'Le son n’a pas pu être préparé : $e';
        });
      }
      return;
    }
    if (!mounted || _lecture != Lecture.partition) return;
    await _player.play(BytesSource(wav));
    if (mounted) setState(() => _statut = 'Lecture de la partition…');
  }

  Future<void> _jouerVoix() async {
    if (_lecture == Lecture.voix) {
      await _arreterLecture();
      return;
    }
    final v = _voix;
    if (v == null) {
      setState(() => _statut = 'Rien à réécouter pour l’instant.');
      return;
    }
    await _arreterLecture();
    setState(() {
      _lecture = Lecture.voix;
      _statut = 'Lecture de ta voix…';
    });
    await _player.play(BytesSource(versWav(v, _srVoix.round())));
  }

  Future<void> _effacer() async {
    await _arreterLecture();
    setState(() {
      _notes = [];
      _analyse = null;
      _voix = null;
      _statut = 'Appuie sur le micro et fredonne une mélodie.';
    });
  }

  Future<void> _enregistrer() async {
    if (_notes.isEmpty) {
      setState(() => _statut = 'Il n’y a pas encore de partition à enregistrer.');
      return;
    }
    final ctrl = TextEditingController(text: Partition.titreAuto());
    final titre = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Nom de la partition'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(c, ctrl.text.trim()),
              child: const Text('Enregistrer')),
        ],
      ),
    );
    if (titre == null || titre.isEmpty) return;
    await Stockage.ajouter(Partition(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      titre: titre,
      bpm: _bpm,
      mesure: _mesure,
      decalage: _decalage,
      notes: _notes,
    ));
    if (mounted) {
      setState(() {
        _titre = titre;
        _statut = 'Partition « $titre » enregistrée.';
      });
    }
  }

  Future<void> _exporter() async {
    if (_notes.isEmpty) {
      setState(() => _statut = 'Il n’y a pas encore de partition à exporter.');
      return;
    }
    final choix = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.picture_as_pdf),
              title: const Text('Partition en PDF'),
              onTap: () => Navigator.pop(c, 'pdf'),
            ),
            ListTile(
              leading: const Icon(Icons.piano),
              title: const Text('Fichier MIDI'),
              onTap: () => Navigator.pop(c, 'midi'),
            ),
          ],
        ),
      ),
    );
    if (choix == null) return;
    setState(() => _statut = 'Préparation du fichier…');
    try {
      if (choix == 'pdf') {
        await partagerPdf(_titre, _notes, _decalage, _mesure);
      } else {
        await partagerMidi(_titre, _notes, _bpm, _mesure);
      }
      if (mounted) {
        setState(() => _statut = 'Fichier prêt : partage-le ou enregistre-le.');
      }
    } catch (e) {
      if (mounted) setState(() => _statut = 'L’export n’a pas pu se faire.');
    }
  }

  Future<void> _ouvrirPartitions() async {
    await _arreterLecture();
    if (!mounted) return;
    final p = await Navigator.of(context).push<Partition>(
      MaterialPageRoute(builder: (_) => const PartitionsPage()),
    );
    if (p == null || !mounted) return;
    setState(() {
      _notes = p.notes;
      _bpm = p.bpm;
      _mesure = p.mesure;
      _decalage = p.decalage;
      _titre = p.titre;
      _analyse = null;
      _voix = null;
      _statut = 'Partition « ${p.titre} » ouverte.';
    });
  }

  void _retempo() {
    final a = _analyse;
    if (a != null) setState(() => _notes = quantifier(a, _bpm));
  }

  @override
  Widget build(BuildContext context) {
    final live = _live < 0
        ? '…'
        : '${nomNote(midiDepuisHz(_live))} (${_live.round()} Hz)';
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.voix == null
            ? 'Élève / Musicien'
            : 'Ma voix : ${widget.voix!.nom}'),
        actions: [
          IconButton(
            tooltip: 'Mes partitions',
            icon: const Icon(Icons.library_music),
            onPressed: _ouvrirPartitions,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Center(
            child: GestureDetector(
              onTap: _basculer,
              child: Container(
                width: 92,
                height: 92,
                decoration: BoxDecoration(
                  color: rouge,
                  shape: BoxShape.circle,
                  border: Border.all(color: gold, width: _enreg ? 10 : 6),
                ),
                child: Icon(_enreg ? Icons.stop : Icons.mic,
                    size: 42, color: creme),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              _enreg ? 'Je t’écoute… $_sec s' : 'Appuie pour fredonner',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          if (_enreg)
            Center(
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Note entendue : $live',
                    style: const TextStyle(
                        color: orange,
                        fontSize: 18,
                        fontWeight: FontWeight.w700)),
              ),
            ),
          const SizedBox(height: 10),
          if (widget.voix != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                'Étendue ${widget.voix!.nom} : ${widget.voix!.plage}. Les notes hors de ta voix sont en rouge.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: prune),
              ),
            ),
          Text(_statut,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF6B5878))),
          const SizedBox(height: 14),
          Text('Tempo : ${_bpm.round()} par minute'),
          Slider(
            value: _bpm,
            min: 60,
            max: 140,
            divisions: 40,
            activeColor: orange,
            onChanged: (v) => setState(() => _bpm = v),
            onChangeEnd: (_) => _retempo(),
          ),
          Row(
            children: [
              const Text('Voix : '),
              const SizedBox(width: 8),
              Expanded(
                child: SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Aiguë')),
                    ButtonSegment(value: 12, label: Text('Grave')),
                  ],
                  selected: {_decalage},
                  onSelectionChanged: (s) =>
                      setState(() => _decalage = s.first),
                ),
              ),
            ],
          ),
          Row(
            children: [
              const Text('Mesure : '),
              const SizedBox(width: 8),
              DropdownButton<int>(
                value: _mesure,
                items: [4, 3, 2]
                    .map((m) =>
                        DropdownMenuItem(value: m, child: Text('$m/4')))
                    .toList(),
                onChanged: (v) => setState(() => _mesure = v ?? 4),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _partition(),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: _jouerPartition,
                icon: Icon(_lecture == Lecture.partition
                    ? Icons.stop
                    : Icons.play_arrow),
                label: Text(_lecture == Lecture.partition
                    ? 'Arrêter'
                    : 'Écouter la partition'),
              ),
              OutlinedButton.icon(
                onPressed: _jouerVoix,
                icon: Icon(
                    _lecture == Lecture.voix ? Icons.stop : Icons.hearing),
                label: Text(_lecture == Lecture.voix
                    ? 'Arrêter ma voix'
                    : 'Réécouter ma voix'),
              ),
              OutlinedButton.icon(
                onPressed: _importer,
                icon: const Icon(Icons.upload_file),
                label: const Text('Importer un son ou une vidéo'),
              ),
              OutlinedButton.icon(
                onPressed: _enregistrer,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Enregistrer'),
              ),
              OutlinedButton.icon(
                onPressed: _exporter,
                icon: const Icon(Icons.ios_share),
                label: const Text('Exporter PDF / MIDI'),
              ),
              OutlinedButton.icon(
                onPressed: _effacer,
                icon: const Icon(Icons.delete_outline),
                label: const Text('Effacer'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Le résultat est meilleur avec une seule voix claire, dans un endroit calme.',
            style: TextStyle(fontSize: 13, color: Color(0xFF6B5878)),
          ),
        ],
      ),
    );
  }

  Widget _partition() {
    if (_notes.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x333B1F4A)),
        ),
        child: const Text(
          'Ta partition apparaîtra ici.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Color(0xFF6B5878)),
        ),
      );
    }
    return LayoutBuilder(builder: (context, box) {
      final m = miseEnPage(_notes, box.maxWidth - 8, _mesure);
      return Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0x333B1F4A)),
        ),
        child: CustomPaint(
          size: Size(box.maxWidth - 8, m.hauteur),
          painter: PorteePainter(_notes, _decalage, _mesure, voix: widget.voix),
        ),
      );
    });
  }
}

// ---------------------------------------------------------- partition

class _Placee {
  final Note n;
  final double cx;
  final double sy;
  final double? barreX;
  _Placee(this.n, this.cx, this.sy, this.barreX);
}

class _Mise {
  final List<_Placee> items;
  final List<double> systemes;
  final double hauteur;
  _Mise(this.items, this.systemes, this.hauteur);
}

_Mise miseEnPage(List<Note> notes, double w, int mesure) {
  final items = <_Placee>[];
  final sys = <double>[0];
  var sy = 0.0;
  var x = 52.0;
  var acc = 0.0;
  for (final n in notes) {
    final adv = 20 + 12 * n.beats;
    if (x + adv > w - 8) {
      sy += 116;
      x = 52;
      sys.add(sy);
    }
    final cx = x + 10;
    x += adv;
    acc += n.beats;
    double? barre;
    if (acc >= mesure - 0.01) {
      barre = x - 3;
      acc = acc % mesure;
      x += 4;
    }
    items.add(_Placee(n, cx, sy, barre));
  }
  return _Mise(items, sys, sy + 112);
}

class PorteePainter extends CustomPainter {
  final List<Note> notes;
  final int decalage;
  final int mesure;
  final TypeVoix? voix;
  PorteePainter(this.notes, this.decalage, this.mesure, {this.voix});

  void _texte(Canvas c, String t, Offset o, double taille, Color col,
      {bool centre = false, bool gras = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(
          fontSize: taille,
          color: col,
          fontWeight: gras ? FontWeight.w700 : FontWeight.w400,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, centre ? Offset(o.dx - tp.width / 2, o.dy) : o);
  }

  void _cle(Canvas c, double sy) {
    final p = Paint()
      ..color = prune
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    c.drawLine(Offset(22, sy + 16), Offset(22, sy + 70), p);
    c.drawOval(
        Rect.fromCenter(center: Offset(22, sy + 46), width: 18, height: 20), p);
    c.drawArc(Rect.fromLTWH(22, sy + 12, 12, 14), -1.5, 3.0, false, p);
    c.drawArc(Rect.fromLTWH(12, sy + 64, 10, 10), 0, 3.0, false, p);
  }

  void _note(Canvas c, _Placee p) {
    final n = p.n;
    final yb = p.sy + 60;
    final encre = Paint()
      ..color = prune
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    if (n.midi < 0) {
      c.drawRect(
          Rect.fromLTWH(p.cx - 6, p.sy + 44, 12, 4), Paint()..color = prune);
      _texte(c, '–', Offset(p.cx, p.sy + 90), 12, const Color(0xFFB84A12),
          centre: true);
      return;
    }
    final m = n.midi + decalage;
    final ix = positionDiat(m);
    final y = yb - (ix - 30) * 4.0;
    for (var l = 28; l >= ix; l -= 2) {
      final ly = yb - (l - 30) * 4.0;
      c.drawLine(Offset(p.cx - 10, ly), Offset(p.cx + 10, ly), encre);
    }
    for (var l = 40; l <= ix; l += 2) {
      final ly = yb - (l - 30) * 4.0;
      c.drawLine(Offset(p.cx - 10, ly), Offset(p.cx + 10, ly), encre);
    }
    if (estDiese(m)) _texte(c, '♯', Offset(p.cx - 19, y - 10), 15, prune);
    c.save();
    c.translate(p.cx, y);
    c.rotate(-0.35);
    final r = Rect.fromCenter(center: Offset.zero, width: 12, height: 9);
    if (n.beats >= 2) {
      c.drawOval(r, Paint()..color = Colors.white);
      c.drawOval(
          r,
          Paint()
            ..color = prune
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6);
    } else {
      c.drawOval(r, Paint()..color = prune);
    }
    c.restore();
    final haut = ix < 34;
    if (n.beats < 4) {
      final sx = haut ? p.cx + 5.5 : p.cx - 5.5;
      final ye = haut ? y - 28 : y + 28;
      c.drawLine(
          Offset(sx, y),
          Offset(sx, ye),
          Paint()
            ..color = prune
            ..strokeWidth = 1.5);
      if (n.beats == 0.5) {
        final d = haut ? 1.0 : -1.0;
        final path = Path()
          ..moveTo(sx, ye)
          ..quadraticBezierTo(sx + 8, ye + 8 * d, sx + 4, ye + 16 * d);
        c.drawPath(
            path,
            Paint()
              ..color = prune
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.6);
      }
    }
    if (n.beats == 3) {
      c.drawCircle(Offset(p.cx + 12, ((ix - 30) % 2 == 0) ? y - 4 : y), 1.8,
          Paint()..color = prune);
    }
    final hors = voix != null && (n.midi < voix!.min || n.midi > voix!.max);
    _texte(c, nomNote(m), Offset(p.cx, p.sy + 90), 12,
        hors ? rouge : const Color(0xFFB84A12),
        centre: true, gras: true);
  }

  @override
  void paint(Canvas c, Size size) {
    final m = miseEnPage(notes, size.width, mesure);
    final ligne = Paint()
      ..color = prune
      ..strokeWidth = 1;
    for (final sy in m.systemes) {
      for (var k = 0; k < 5; k++) {
        final y = sy + 28 + k * 8;
        c.drawLine(Offset(4, y), Offset(size.width - 4, y), ligne);
      }
      _cle(c, sy);
    }
    for (final p in m.items) {
      _note(c, p);
      final bx = p.barreX;
      if (bx != null) {
        c.drawLine(
            Offset(bx, p.sy + 28),
            Offset(bx, p.sy + 60),
            Paint()
              ..color = prune
              ..strokeWidth = 1.4);
      }
    }
  }

  @override
  bool shouldRepaint(covariant PorteePainter old) => true;
}
