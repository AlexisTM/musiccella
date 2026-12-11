import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'npno.dart';
import 'sf2.dart';

enum SoundSourceKind { sf2, sf3, npno }

/// An imported instrument sound. [path] always points to a SoundFont the
/// synth can load: the original SF2/SF3, or the SF2 a `.npno` was converted to.
class SoundSource {
  const SoundSource({
    required this.id,
    required this.name,
    required this.kind,
    required this.path,
    this.presets = const [],
  });

  final String id;
  final String name;
  final SoundSourceKind kind;
  final String path;
  final List<Sf2Preset> presets;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'kind': kind.name,
    'path': path,
    'presets': [for (final p in presets) p.toJson()],
  };

  factory SoundSource.fromJson(Map<String, Object?> j) => SoundSource(
    id: j['id']! as String,
    name: j['name']! as String,
    kind: SoundSourceKind.values.byName(j['kind']! as String),
    path: j['path']! as String,
    presets: [
      for (final p in (j['presets'] as List<Object?>? ?? const []))
        Sf2Preset.fromJson((p! as Map).cast<String, Object?>()),
    ],
  );

  @override
  String toString() => 'SoundSource($id, $name, ${kind.name}, $path)';
}

/// Why a file could not be imported as a sound source.
sealed class SoundSourceException implements Exception {
  SoundSourceException(this.message);
  final String message;
  @override
  String toString() => '$runtimeType: $message';
}

class UnknownSoundFormatException extends SoundSourceException {
  UnknownSoundFormatException(super.message);
}

class InvalidSoundFontException extends SoundSourceException {
  InvalidSoundFontException(super.message);
}

class InvalidNpnoException extends SoundSourceException {
  InvalidNpnoException(super.message);
}

abstract final class SoundSourceImporter {
  /// The format of [bytes], or null when it is none of SF2, SF3, npno.
  static SoundSourceKind? detect(Uint8List bytes) {
    if (Sf2Reader.isSoundFont(bytes)) {
      try {
        return Sf2Reader.read(bytes).compressed ? SoundSourceKind.sf3 : SoundSourceKind.sf2;
      } on Sf2FormatException {
        return SoundSourceKind.sf2;
      }
    }
    if (NpnoLibrary.canRead(bytes)) return SoundSourceKind.npno;
    return null;
  }

  /// Validates [bytes] and stores a playable SoundFont in [into], all in a
  /// worker isolate. SF3 stays compressed (TinySoundFont decodes its Vorbis
  /// samples at load); a `.npno` is decoded and written as SF2.
  static Future<SoundSource> import(Uint8List bytes, String name, Directory into, {int maxVelocityLayers = 4}) async {
    final dir = into.path;
    return Isolate.run(() => _import(bytes, name, dir, maxVelocityLayers));
  }

  static Future<SoundSource> _import(Uint8List bytes, String name, String dir, int maxVelocityLayers) async {
    final kind = detect(bytes);
    if (kind == null) {
      throw UnknownSoundFormatException('$name is not a SoundFont (SF2/SF3) or a Nord Piano Library (.npno)');
    }
    final id = _hash(bytes);
    await Directory(dir).create(recursive: true);
    Uint8List stored;
    if (kind == SoundSourceKind.npno) {
      try {
        stored = NpnoLibrary.parse(bytes).toSf2(maxVelocityLayers: maxVelocityLayers);
      } on NpnoFormatException catch (e) {
        throw InvalidNpnoException(e.message);
      }
    } else {
      stored = bytes;
    }
    final Sf2Info info;
    try {
      info = Sf2Reader.read(stored);
    } on Sf2FormatException catch (e) {
      throw InvalidSoundFontException('$name: ${e.message}');
    }
    if (info.presets.isEmpty) throw InvalidSoundFontException('$name has no presets');
    final ext = kind == SoundSourceKind.sf3 ? 'sf3' : 'sf2';
    final file = File('$dir${Platform.pathSeparator}$id.$ext');
    await file.writeAsBytes(stored, flush: true);
    final base = name.contains('.') ? name.substring(0, name.lastIndexOf('.')) : name;
    return SoundSource(
      id: id,
      name: info.name.isNotEmpty ? info.name : base,
      kind: kind,
      path: file.path,
      presets: info.presets,
    );
  }

  static String _hash(Uint8List bytes) {
    var h = 0xcbf29ce484222325;
    const prime = 0x100000001b3;
    for (final b in bytes) {
      h ^= b;
      h = (h * prime) & 0xFFFFFFFFFFFFFFFF;
    }
    return h.toUnsigned(64).toRadixString(16).padLeft(16, '0');
  }
}
