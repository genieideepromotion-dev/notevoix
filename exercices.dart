import 'dart:isolate';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:notevoix/main.dart';
import 'package:notevoix/moteur.dart';

class Resultat {
  final String nom;
  final double? cents;
  Resultat(this.nom, this.cents);
}

const _vert = Color(0xFF2E7D32);

class ExercicesPage extends StatefulWidget {
  const ExercicesPage({super.key});

  @override
  State<ExercicesPage> createState() => _ExercicesPageState();
}

class _ExercicesPageState extends State<ExercicesPage> {
  final _micro = Micro();
  final _player = AudioPlayer();
  int _cible = 60;
  bool _occupe = false;
  bool _refuse = false;
  String _message = 'Choisis un exercice.';
  List<Resultat> _res = [];

  @override
  void dispose() {
    _micro.liberer();
    _player.dispose();
    super.dispose();
  }

  Future<void> _guide(int m) async {
    await _player.stop();
    await _player.play(BytesSource(noteWav(m, 1.4)));
    await Future.delayed(const Duration(milliseconds: 1700));
  }

  Future<double?> _chanter(int cible, int ms) async {
    final ok = await _micro.demarrer((_) {});
    if (!ok) {
      _refuse = true;
      return null;
    }
    await Future.delayed(Duration(milliseconds: ms));
    final pcm = await _micro.arreter();
    final hz = await Isolate.run(() => hauteurMediane(pcm, Micro.sr.toDouble()));
    if (hz == null) return null;
    return centsEntre(hz, cible);
  }

  String _nom(int m) => '${nomNote(m)}${m ~/ 12 - 1}';

  Future<void> _uneNote() async {
    if (_occupe) return;
    setState(() {
      _occupe = true;
      _refuse = false;
      _res = [];
      _message = 'Écoute la note…';
    });
    await _guide(_cible);
    if (!mounted) return;
    setState(() => _message = 'À toi ! Chante la note…');
    final c = await _chanter(_cible, 3000);
    if (!mounted) return;
    setState(() {
      _res = [Resultat(_nom(_cible), c)];
      _occupe = false;
      _message = _refuse
          ? 'Le micro est refusé. Autorise-le dans les réglages du téléphone.'
          : _conseil(c);
    });
  }

  Future<void> _gamme() async {
    if (_occupe) return;
    setState(() {
      _occupe = true;
      _refuse = false;
      _res = [];
      _message = 'Gamme de Do : écoute chaque note, puis chante-la.';
    });
    const notes = [60, 62, 64, 65, 67, 69, 71, 72];
    for (final m in notes) {
      if (!mounted) return;
      setState(() => _message = 'Écoute : ${nomNote(m)}…');
      await _guide(m);
      if (!mounted) return;
      setState(() => _message = 'À toi : chante ${nomNote(m)} !');
      final c = await _chanter(m, 2500);
      if (!mounted) return;
      if (_refuse) break;
      setState(() => _res = [..._res, Resultat(nomNote(m), c)]);
    }
    if (!mounted) return;
    final juste =
        _res.where((r) => r.cents != null && r.cents!.abs() <= 30).length;
    setState(() {
      _occupe = false;
      _message = _refuse
          ? 'Le micro est refusé. Autorise-le dans les réglages du téléphone.'
          : _res.isEmpty
              ? 'Exercice interrompu.'
              : 'Score : ${(100 * juste / _res.length).round()} % de notes justes.';
    });
  }

  String _conseil(double? c) {
    if (c == null) return 'Je n’ai pas entendu ta voix. Chante plus fort, plus près du micro.';
    if (c > 30) return 'Trop haut : baisse un peu la voix.';
    if (c < -30) return 'Trop bas : monte un peu la voix.';
    return 'Juste, bravo !';
  }

  Color _couleur(double? c) {
    if (c == null) return Colors.grey;
    return c.abs() <= 30 ? _vert : rouge;
  }

  IconData _icone(double? c) {
    if (c == null) return Icons.mic_off;
    if (c > 30) return Icons.arrow_upward;
    if (c < -30) return Icons.arrow_downward;
    return Icons.check_circle;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Exercices de voix')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Chanter une note',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  const Text(
                      'La voix guide joue la note, puis tu la chantes pendant 3 secondes.'),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Text('Note : '),
                      DropdownButton<int>(
                        value: _cible,
                        items: [for (var m = 57; m <= 72; m++) m]
                            .map((m) => DropdownMenuItem(
                                value: m, child: Text(_nom(m))))
                            .toList(),
                        onChanged: _occupe
                            ? null
                            : (v) => setState(() => _cible = v ?? 60),
                      ),
                      const Spacer(),
                      FilledButton(
                        onPressed: _occupe ? null : _uneNote,
                        child: const Text('Commencer'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Gamme de Do',
                      style:
                          TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  const Text(
                      'Do, ré, mi, fa, sol, la, si, do : écoute chaque note, puis chante-la.'),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: _occupe ? null : _gamme,
                      child: const Text('Commencer la gamme'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(_message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.w600, color: prune)),
          const SizedBox(height: 8),
          for (final r in _res)
            ListTile(
              dense: true,
              leading: Icon(_icone(r.cents), color: _couleur(r.cents)),
              title: Text(r.nom,
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              subtitle: Text(_conseil(r.cents)),
              trailing: r.cents == null
                  ? null
                  : Text('${r.cents!.round()} cents',
                      style: TextStyle(color: _couleur(r.cents))),
            ),
          const SizedBox(height: 10),
          const Text(
            'Chante à ta hauteur naturelle : la note est reconnue quelle que soit l’octave. Une voix juste est à moins de 30 centièmes de ton.',
            style: TextStyle(fontSize: 13, color: Color(0xFF6B5878)),
          ),
        ],
      ),
    );
  }
}
