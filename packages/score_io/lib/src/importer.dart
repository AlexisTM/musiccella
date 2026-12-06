import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:score_model/score_model.dart';

import 'abc_importer.dart';
import 'midi_importer.dart';
import 'musescore_importer.dart';
import 'musicxml_importer.dart';

abstract interface class ScoreImporter {
  bool canRead(Uint8List bytes, String name);
  Score read(Uint8List bytes, {String? name});
}

class ImportException implements Exception {
  ImportException(this.message);
  final String message;

  @override
  String toString() => 'ImportException: $message';
}

/// Picks the importer for a file and turns every failure into an [ImportException].
class ImportRegistry {
  ImportRegistry([List<ScoreImporter>? importers])
    : importers = importers ?? [MidiImporter(), MusicXmlImporter(), MuseScoreImporter(), AbcImporter()];

  final List<ScoreImporter> importers;

  Score read(Uint8List bytes, String name) {
    ScoreImporter? chosen;
    for (final i in importers) {
      if (i.canRead(bytes, name)) {
        chosen = i;
        break;
      }
    }
    if (chosen == null) throw ImportException('Unsupported file: $name');
    try {
      return chosen.read(bytes, name: name);
    } on ImportException {
      rethrow;
    } catch (e) {
      throw ImportException('Could not read $name: $e');
    }
  }
}

String extensionOf(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

String baseName(String name) {
  final slash = name.lastIndexOf(RegExp(r'[/\\]'));
  final file = name.substring(slash + 1);
  final dot = file.lastIndexOf('.');
  return dot <= 0 ? file : file.substring(0, dot);
}

bool isZip(Uint8List b) => b.length >= 4 && b[0] == 0x50 && b[1] == 0x4b && b[2] == 3 && b[3] == 4;

/// Decodes text files written as UTF-8 (with or without BOM) or UTF-16.
String decodeText(Uint8List b) {
  if (b.length >= 2 && b[0] == 0xff && b[1] == 0xfe) return _utf16(b, 2, little: true);
  if (b.length >= 2 && b[0] == 0xfe && b[1] == 0xff) return _utf16(b, 2, little: false);
  if (b.length >= 4 && b[0] != 0 && b[1] == 0 && b[2] != 0 && b[3] == 0) {
    return _utf16(b, 0, little: true);
  }
  if (b.length >= 4 && b[0] == 0 && b[1] != 0 && b[2] == 0 && b[3] != 0) {
    return _utf16(b, 0, little: false);
  }
  var start = 0;
  if (b.length >= 3 && b[0] == 0xef && b[1] == 0xbb && b[2] == 0xbf) start = 3;
  return utf8.decode(b.sublist(start), allowMalformed: true);
}

String _utf16(Uint8List b, int start, {required bool little}) {
  final units = <int>[];
  for (var i = start; i + 1 < b.length; i += 2) {
    units.add(little ? b[i] | (b[i + 1] << 8) : (b[i] << 8) | b[i + 1]);
  }
  return String.fromCharCodes(units);
}

/// Leading text of a file for sniffing, without decoding everything.
String headText(Uint8List b, [int max = 4096]) => decodeText(b.length > max ? Uint8List.sublistView(b, 0, max) : b);

Archive? openZip(Uint8List b) {
  if (!isZip(b)) return null;
  try {
    return ZipDecoder().decodeBytes(b);
  } catch (_) {
    return null;
  }
}

ArchiveFile? findFile(Archive a, String path) {
  for (final f in a.files) {
    if (f.isFile && f.name == path) return f;
  }
  return null;
}

/// Root file paths listed in a META-INF/container.xml.
List<String> containerRootFiles(Archive a) {
  final c = findFile(a, 'META-INF/container.xml');
  if (c == null) return const [];
  final text = decodeText(c.content);
  return [for (final m in RegExp(r'''full-path\s*=\s*["']([^"']+)["']''').allMatches(text)) m[1]!];
}
