import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:notevoix/moteur.dart';

class SonImporte {
  final Float32List pcm;
  final double sr;
  SonImporte(this.pcm, this.sr);
}

/// Choisit un fichier son (MP3...) ou une vidéo, et en lit le son.
/// Retourne null si aucun fichier n'est choisi.
Future<SonImporte?> importerSon() async {
  final res = await FilePicker.platform.pickFiles(type: FileType.any);
  if (res == null || res.files.single.path == null) return null;
  const canal = MethodChannel('notevoix/decodeur');
  final m = await canal.invokeMethod<Map>('decoder', {
    'chemin': res.files.single.path,
    'maxSec': 120,
  });
  if (m == null) return null;
  final pcm = m['pcm'] as Uint8List;
  final sr = (m['sr'] as int).toDouble();
  return SonImporte(pcm16VersFloat(pcm), sr);
}
