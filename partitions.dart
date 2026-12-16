import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:notevoix/main.dart';
import 'package:notevoix/moteur.dart';
import 'package:path_provider/path_provider.dart';

class Partition {
  final String id;
  final String titre;
  final double bpm;
  final int mesure;
  final int decalage;
  final List<Note> notes;

  Partition({
    required this.id,
    required this.titre,
    required this.bpm,
    required this.mesure,
    required this.decalage,
    required this.notes,
  });

  static String titreAuto() {
    final d = DateTime.now();
    String z(int n) => n.toString().padLeft(2, '0');
    return 'Mélodie ${z(d.day)}/${z(d.month)} ${z(d.hour)}h${z(d.minute)}';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'titre': titre,
        'bpm': bpm,
        'mesure': mesure,
        'decalage': decalage,
        'notes': [
          for (final n in notes) [n.midi, n.beats]
        ],
      };

  factory Partition.fromJson(Map<String, dynamic> j) => Partition(
        id: j['id'] as String,
        titre: j['titre'] as String,
        bpm: (j['bpm'] as num).toDouble(),
        mesure: (j['mesure'] as num).toInt(),
        decalage: (j['decalage'] as num).toInt(),
        notes: [
          for (final n in j['notes'] as List)
            Note((n[0] as num).toInt(), (n[1] as num).toDouble())
        ],
      );
}

class Stockage {
  static Future<File> _fichier() async {
    final d = await getApplicationDocumentsDirectory();
    return File('${d.path}/partitions.json');
  }

  static Future<List<Partition>> lire() async {
    try {
      final f = await _fichier();
      if (!await f.exists()) return [];
      final l = jsonDecode(await f.readAsString()) as List;
      return [
        for (final j in l) Partition.fromJson(j as Map<String, dynamic>)
      ];
    } catch (_) {
      return [];
    }
  }

  static Future<void> _ecrire(List<Partition> l) async {
    final f = await _fichier();
    await f.writeAsString(jsonEncode([for (final p in l) p.toJson()]));
  }

  static Future<void> ajouter(Partition p) async {
    final l = await lire();
    l.insert(0, p);
    await _ecrire(l);
  }

  static Future<void> supprimer(String id) async {
    final l = await lire();
    l.removeWhere((p) => p.id == id);
    await _ecrire(l);
  }
}

class PartitionsPage extends StatefulWidget {
  const PartitionsPage({super.key});

  @override
  State<PartitionsPage> createState() => _PartitionsPageState();
}

class _PartitionsPageState extends State<PartitionsPage> {
  List<Partition>? _liste;

  @override
  void initState() {
    super.initState();
    _charger();
  }

  Future<void> _charger() async {
    final l = await Stockage.lire();
    if (mounted) setState(() => _liste = l);
  }

  Future<void> _supprimer(Partition p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Supprimer ?'),
        content: Text('« ${p.titre} » sera supprimée.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Annuler')),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Supprimer')),
        ],
      ),
    );
    if (ok == true) {
      await Stockage.supprimer(p.id);
      await _charger();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _liste;
    return Scaffold(
      appBar: AppBar(title: const Text('Mes partitions')),
      body: l == null
          ? const Center(child: CircularProgressIndicator())
          : l.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Aucune partition enregistrée. Fredonne une mélodie, puis appuie sur Enregistrer.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, color: prune),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: l.length,
                  itemBuilder: (context, i) {
                    final p = l[i];
                    final nb = p.notes.where((n) => n.midi >= 0).length;
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.music_note, color: orange),
                        title: Text(p.titre,
                            style:
                                const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(
                            '$nb notes · ${p.bpm.round()} par minute · ${p.mesure}/4'),
                        onTap: () => Navigator.pop(context, p),
                        trailing: IconButton(
                          tooltip: 'Supprimer',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _supprimer(p),
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
