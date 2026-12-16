import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:notevoix/eleve.dart';
import 'package:notevoix/moteur.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

// ------------------------------------------------------------------ MIDI

List<int> _vlq(int valeur) {
  var v = valeur;
  final b = <int>[v & 0x7F];
  v >>= 7;
  while (v > 0) {
    b.insert(0, (v & 0x7F) | 0x80);
    v >>= 7;
  }
  return b;
}

Uint8List fabriquerMidi(List<Note> notes, double bpm, int mesure) {
  const ppq = 480;
  final t = <int>[];
  final mu = (60000000 / bpm).round();
  t.addAll([0x00, 0xFF, 0x51, 0x03, (mu >> 16) & 0xFF, (mu >> 8) & 0xFF, mu & 0xFF]);
  t.addAll([0x00, 0xFF, 0x58, 0x04, mesure, 0x02, 0x18, 0x08]);
  t.addAll([0x00, 0xC0, 52]);
  var attente = 0;
  for (final n in notes) {
    final d = (n.beats * ppq).round();
    if (n.midi < 0) {
      attente += d;
      continue;
    }
    final m = n.midi.clamp(0, 127).toInt();
    t.addAll(_vlq(attente));
    t.addAll([0x90, m, 90]);
    t.addAll(_vlq(d));
    t.addAll([0x80, m, 0]);
    attente = 0;
  }
  t.addAll(_vlq(attente));
  t.addAll([0xFF, 0x2F, 0x00]);
  final n = t.length;
  return Uint8List.fromList([
    0x4D, 0x54, 0x68, 0x64, 0, 0, 0, 6, 0, 0, 0, 1, ppq >> 8, ppq & 0xFF,
    0x4D, 0x54, 0x72, 0x6B,
    (n >> 24) & 0xFF, (n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF,
    ...t,
  ]);
}

// ------------------------------------------------------------------- PDF

Future<ui.Image> _dessiner(
    List<Note> notes, int decalage, int mesure, double w, double ratio) async {
  final m = miseEnPage(notes, w, mesure);
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  c.scale(ratio);
  c.drawRect(Rect.fromLTWH(0, 0, w, m.hauteur), Paint()..color = Colors.white);
  PorteePainter(notes, decalage, mesure).paint(c, Size(w, m.hauteur));
  final pic = rec.endRecording();
  return pic.toImage((w * ratio).round(), (m.hauteur * ratio).round());
}

Future<Uint8List> _tranche(ui.Image im, int y0, int y1) async {
  final rec = ui.PictureRecorder();
  final c = Canvas(rec);
  final largeur = im.width.toDouble();
  final haut = (y1 - y0).toDouble();
  c.drawImageRect(im, Rect.fromLTWH(0, y0.toDouble(), largeur, haut),
      Rect.fromLTWH(0, 0, largeur, haut), Paint());
  final out = await rec.endRecording().toImage(im.width, y1 - y0);
  final bd = await out.toByteData(format: ui.ImageByteFormat.png);
  return bd!.buffer.asUint8List();
}

Future<Uint8List> fabriquerPdf(
    String titre, List<Note> notes, int decalage, int mesure) async {
  const w = 520.0;
  const ratio = 3.0;
  final im = await _dessiner(notes, decalage, mesure, w, ratio);
  final images = <pw.MemoryImage>[];
  final pas = (116 * ratio).round() * 5;
  for (var y = 0; y < im.height; y += pas) {
    final y1 = math.min(im.height, y + pas);
    images.add(pw.MemoryImage(await _tranche(im, y, y1)));
  }
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (c) => [
        pw.Text(titre,
            style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
        pw.Text('NoteVoix', style: const pw.TextStyle(fontSize: 11)),
        pw.SizedBox(height: 14),
        for (final i in images)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 6),
            child: pw.Image(i, width: w),
          ),
      ],
    ),
  );
  return doc.save();
}

// -------------------------------------------------------------- partage

String _nomFichier(String titre) {
  final s = titre.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
  return s.isEmpty ? 'partition' : s;
}

Future<void> _partager(Uint8List data, String nom, String mime) async {
  final d = await getTemporaryDirectory();
  final f = File('${d.path}/$nom');
  await f.writeAsBytes(data);
  await Share.shareXFiles([XFile(f.path, mimeType: mime)],
      text: 'Partition NoteVoix');
}

Future<void> partagerMidi(
    String titre, List<Note> notes, double bpm, int mesure) {
  return _partager(fabriquerMidi(notes, bpm, mesure),
      '${_nomFichier(titre)}.mid', 'audio/midi');
}

Future<void> partagerPdf(
    String titre, List<Note> notes, int decalage, int mesure) async {
  final data = await fabriquerPdf(titre, notes, decalage, mesure);
  await _partager(data, '${_nomFichier(titre)}.pdf', 'application/pdf');
}


// ------------------------------------------------------------- chœur

class PorteeVoix {
  final String nom;
  final List<Note> notes;
  final int decalage;
  PorteeVoix(this.nom, this.notes, this.decalage);
}

Future<List<pw.MemoryImage>> _imagesPortee(
    List<Note> notes, int decalage, int mesure, double w) async {
  const ratio = 3.0;
  final im = await _dessiner(notes, decalage, mesure, w, ratio);
  final images = <pw.MemoryImage>[];
  final pas = (116 * ratio).round() * 4;
  for (var y = 0; y < im.height; y += pas) {
    final y1 = math.min(im.height, y + pas);
    images.add(pw.MemoryImage(await _tranche(im, y, y1)));
  }
  return images;
}

Future<Uint8List> fabriquerPdfChoeur(
    String titre, List<PorteeVoix> voix, int mesure) async {
  const w = 520.0;
  final contenu = <pw.Widget>[
    pw.Text(titre,
        style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
    pw.Text('NoteVoix', style: const pw.TextStyle(fontSize: 11)),
    pw.SizedBox(height: 14),
  ];
  for (final v in voix) {
    if (v.notes.isEmpty) continue;
    contenu.add(pw.Text(v.nom,
        style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)));
    for (final i in await _imagesPortee(v.notes, v.decalage, mesure, w)) {
      contenu.add(pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 6),
        child: pw.Image(i, width: w),
      ));
    }
    contenu.add(pw.SizedBox(height: 10));
  }
  final doc = pw.Document();
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(28),
    build: (c) => contenu,
  ));
  return doc.save();
}

List<int> _piste(List<Note> notes, int canal, {double? bpm, int? mesure}) {
  const ppq = 480;
  final t = <int>[];
  if (bpm != null && mesure != null) {
    final mu = (60000000 / bpm).round();
    t.addAll([0x00, 0xFF, 0x51, 0x03, (mu >> 16) & 0xFF, (mu >> 8) & 0xFF, mu & 0xFF]);
    t.addAll([0x00, 0xFF, 0x58, 0x04, mesure, 0x02, 0x18, 0x08]);
  }
  t.addAll([0x00, 0xC0 | canal, 52]);
  var attente = 0;
  for (final n in notes) {
    final d = (n.beats * ppq).round();
    if (n.midi < 0) {
      attente += d;
      continue;
    }
    final m = n.midi.clamp(0, 127).toInt();
    t.addAll(_vlq(attente));
    t.addAll([0x90 | canal, m, 90]);
    t.addAll(_vlq(d));
    t.addAll([0x80 | canal, m, 0]);
    attente = 0;
  }
  t.addAll(_vlq(attente));
  t.addAll([0xFF, 0x2F, 0x00]);
  final n = t.length;
  return [
    0x4D, 0x54, 0x72, 0x6B,
    (n >> 24) & 0xFF, (n >> 16) & 0xFF, (n >> 8) & 0xFF, n & 0xFF,
    ...t,
  ];
}

Uint8List fabriquerMidiChoeur(List<List<Note>> voix, double bpm, int mesure) {
  final pistes = <int>[];
  var nb = 0;
  for (var i = 0; i < voix.length; i++) {
    if (voix[i].isEmpty) continue;
    pistes.addAll(_piste(voix[i], i,
        bpm: nb == 0 ? bpm : null, mesure: nb == 0 ? mesure : null));
    nb++;
  }
  return Uint8List.fromList([
    0x4D, 0x54, 0x68, 0x64, 0, 0, 0, 6, 0, 1, 0, nb, 480 >> 8, 480 & 0xFF,
    ...pistes,
  ]);
}

Future<void> partagerPdfChoeur(
    String titre, List<PorteeVoix> voix, int mesure) async {
  final data = await fabriquerPdfChoeur(titre, voix, mesure);
  await _partager(data, '${_nomFichier(titre)}.pdf', 'application/pdf');
}

Future<void> partagerMidiChoeur(
    String titre, List<List<Note>> voix, double bpm, int mesure) {
  return _partager(fabriquerMidiChoeur(voix, bpm, mesure),
      '${_nomFichier(titre)}.mid', 'audio/midi');
}
