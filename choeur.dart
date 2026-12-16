import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:notevoix/eleve.dart';
import 'package:notevoix/export_fichiers.dart';
import 'package:notevoix/import_son.dart';
import 'package:notevoix/main.dart';
import 'package:notevoix/moteur.dart';
import 'package:notevoix/partitions.dart';

// ---------------------------------------------------------------- menu

class ChoralePage extends StatelessWidget {
  const ChoralePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chorale')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Apprendre ma voix',
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, color: prune),
          ),
          const SizedBox(height: 4),
          const Text(
            'Choisis ta voix, fredonne ou importe ta ligne, et vois ta portée. Les notes hors de ta voix sont en rouge.',
            style: TextStyle(color: Color(0xFF6B5878)),
          ),
          const SizedBox(height: 12),
          for (final t in typesVoix)
            MenuCard(
              color: orange,
              icon: Icons.person,
              title: t.nom,
              subtitle: 'Étendue : ${t.plage}',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => ElevePage(voix: t)),
              ),
            ),
          const SizedBox(height: 10),
          const Text(
            'Partition du chœur',
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, color: prune),
          ),
          const SizedBox(height: 12),
          MenuCard(
            color: prune,
            icon: Icons.groups,
            title: 'Partition à quatre voix',
            subtitle: 'Soprano, alto, ténor, basse : une portée par voix',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const ChoeurPage()),
            ),
          ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------- portée d'une voix

class PorteeVue extends StatelessWidget {
  final List<Note> notes;
  final int decalage;
  final int mesure;
  final TypeVoix? voix;

  const PorteeVue({
    super.key,
    required this.notes,
    required this.decalage,
    required this.mesure,
    this.voix,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final w = box.maxWidth - 8;
      final m = miseEnPage(notes, w, mesure);
      return Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0x333B1F4A)),
        ),
        child: CustomPaint(
          size: Size(w, m.hauteur),
          painter: PorteePainter(notes, decalage, mesure, voix: voix),
        ),
      );
    });
  }
}

// ------------------------------------------------------ chœur à 4 voix

class _VoixChoeur {
  final TypeVoix type;
  Analyse? analyse;
  List<Note> notes = [];
  _VoixChoeur(this.type);
}

class ChoeurPage extends StatefulWidget {
  const ChoeurPage({super.key});

  @override
  State<ChoeurPage> createState() => _ChoeurPageState();
}

class _ChoeurPageState extends State<ChoeurPage> {
  final _micro = Micro();
  final _player = AudioPlayer();
  final _voix = [for (final t in typesVoix) _VoixChoeur(t)];
  int? _enCours;
  bool _joue = false;
  String _statut =
      'Pour chaque voix, appuie sur le micro (fredonne) ou sur Importer.';
  double _bpm = 90;
  int _mesure = 4;
  String _titre = 'Chœur NoteVoix';

  @override
  void initState() {
    super.initState();
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _joue = false);
    });
  }

  @override
  void dispose() {
    _micro.liberer();
    _player.dispose();
    super.dispose();
  }

  Future<void> _arreterSon() async {
    await _player.stop();
    if (mounted) setState(() => _joue = false);
  }

  Future<void> _basculer(int i) async {
    final v = _voix[i];
    if (_enCours == i) {
      final pcm = await _micro.arreter();
      setState(() {
        _enCours = null;
        _statut = 'Analyse de ${v.type.nom}…';
      });
      await _appliquer(i, pcm, Micro.sr.toDouble());
      return;
    }
    if (_enCours != null) return;
    await _arreterSon();
    final ok = await _micro.demarrer((_) {});
    if (!ok) {
      setState(() => _statut =
          'Le micro est refusé. Autorise-le dans les réglages du téléphone.');
      return;
    }
    setState(() {
      _enCours = i;
      _statut = 'Fredonne la ligne de ${v.type.nom}, puis appuie sur stop.';
    });
  }

  Future<void> _importer(int i) async {
    if (_enCours != null) return;
    await _arreterSon();
    try {
      final s = await importerSon();
      if (s == null) return;
      if (mounted) setState(() => _statut = 'Analyse de ${_voix[i].type.nom}…');
      await _appliquer(i, s.pcm, s.sr);
    } catch (e) {
      if (mounted) {
        setState(() => _statut =
            'Ce fichier n’a pas pu être lu : $e');
      }
    }
  }

  Future<void> _appliquer(int i, Float32List pcm, double sr) async {
    Analyse a;
    try {
      a = await analyserAsync(pcm, sr);
    } catch (e) {
      if (mounted) setState(() => _statut = 'L’analyse a échoué : $e');
      return;
    }
    if (!mounted) return;
    final v = _voix[i];
    v.analyse = a;
    setState(() {
      v.notes = quantifier(a, _bpm);
      final nb = v.notes.where((n) => n.midi >= 0).length;
      final hors = v.notes
          .where((n) => n.midi >= 0 && (n.midi < v.type.min || n.midi > v.type.max))
          .length;
      _statut = nb == 0
          ? 'Je n’ai pas entendu de notes pour ${v.type.nom}.'
          : '${v.type.nom} : $nb notes${hors > 0 ? ', dont $hors hors de la voix (en rouge)' : ''}.';
    });
  }

  void _retempo() {
    setState(() {
      for (final v in _voix) {
        final a = v.analyse;
        if (a != null) v.notes = quantifier(a, _bpm);
      }
    });
  }

  Future<void> _ecouter({int? seule}) async {
    if (_joue) {
      await _arreterSon();
      return;
    }
    final listes = <List<Note>>[];
    for (var i = 0; i < _voix.length; i++) {
      if ((seule == null || seule == i) && _voix[i].notes.isNotEmpty) {
        listes.add(_voix[i].notes);
      }
    }
    if (listes.isEmpty) {
      setState(() => _statut = 'Ajoute d’abord au moins une voix.');
      return;
    }
    setState(() {
      _joue = true;
      _statut = 'Préparation du son…';
    });
    final bpm = _bpm;
    final wav = await melangeWavAsync(listes, bpm);
    if (!mounted || !_joue) return;
    await _player.play(BytesSource(wav));
    if (mounted) setState(() => _statut = 'Lecture…');
  }

  bool get _vide => _voix.every((v) => v.notes.isEmpty);

  Future<void> _enregistrer() async {
    if (_vide) {
      setState(() => _statut = 'Il n’y a pas encore de voix à enregistrer.');
      return;
    }
    final ctrl = TextEditingController(text: Partition.titreAuto());
    final titre = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Nom du chœur'),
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
    final base = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < _voix.length; i++) {
      final v = _voix[i];
      if (v.notes.isEmpty) continue;
      await Stockage.ajouter(Partition(
        id: '${base + i}',
        titre: '$titre – ${v.type.nom}',
        bpm: _bpm,
        mesure: _mesure,
        decalage: v.type.decalage,
        notes: v.notes,
      ));
    }
    if (mounted) {
      setState(() {
        _titre = titre;
        _statut = 'Chœur « $titre » enregistré (une partition par voix).';
      });
    }
  }

  Future<void> _exporter() async {
    if (_vide) {
      setState(() => _statut = 'Il n’y a pas encore de voix à exporter.');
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
              title: const Text('Partition du chœur en PDF'),
              onTap: () => Navigator.pop(c, 'pdf'),
            ),
            ListTile(
              leading: const Icon(Icons.piano),
              title: const Text('Fichier MIDI (une piste par voix)'),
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
        await partagerPdfChoeur(
          _titre,
          [for (final v in _voix) PorteeVoix(v.type.nom, v.notes, v.type.decalage)],
          _mesure,
        );
      } else {
        await partagerMidiChoeur(
          _titre,
          [for (final v in _voix) v.notes],
          _bpm,
          _mesure,
        );
      }
      if (mounted) {
        setState(() => _statut = 'Fichier prêt : partage-le ou enregistre-le.');
      }
    } catch (e) {
      if (mounted) setState(() => _statut = 'L’export n’a pas pu se faire.');
    }
  }

  Widget _carteVoix(int i) {
    final v = _voix[i];
    final enreg = _enCours == i;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(v.type.nom,
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w700)),
                      Text('Étendue : ${v.type.plage}',
                          style: const TextStyle(
                              fontSize: 13, color: Color(0xFF6B5878))),
                    ],
                  ),
                ),
                IconButton.filled(
                  tooltip: enreg ? 'Arrêter' : 'Fredonner',
                  style: IconButton.styleFrom(
                      backgroundColor: enreg ? rouge : orange),
                  onPressed: () => _basculer(i),
                  icon: Icon(enreg ? Icons.stop : Icons.mic),
                ),
                IconButton(
                  tooltip: 'Importer un son ou une vidéo',
                  onPressed: () => _importer(i),
                  icon: const Icon(Icons.upload_file),
                ),
                IconButton(
                  tooltip: 'Écouter cette voix',
                  onPressed: v.notes.isEmpty ? null : () => _ecouter(seule: i),
                  icon: const Icon(Icons.play_arrow),
                ),
                IconButton(
                  tooltip: 'Effacer cette voix',
                  onPressed: v.notes.isEmpty
                      ? null
                      : () => setState(() {
                            v.notes = [];
                            v.analyse = null;
                          }),
                  icon: const Icon(Icons.delete_outline),
                ),
              ],
            ),
            if (v.notes.isNotEmpty) ...[
              const SizedBox(height: 8),
              PorteeVue(
                notes: v.notes,
                decalage: v.type.decalage,
                mesure: _mesure,
                voix: v.type,
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Partition du chœur')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(_statut,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFF6B5878))),
          const SizedBox(height: 10),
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
          const SizedBox(height: 6),
          for (var i = 0; i < _voix.length; i++) _carteVoix(i),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: _ecouter,
                icon: Icon(_joue ? Icons.stop : Icons.groups),
                label: Text(_joue ? 'Arrêter' : 'Écouter le chœur'),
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
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            'Chaque voix est enregistrée séparément : fredonne ta ligne sur le même tempo, puis écoute les quatre voix ensemble.',
            style: TextStyle(fontSize: 13, color: Color(0xFF6B5878)),
          ),
        ],
      ),
    );
  }
}
