import 'dart:io';
import 'dart:typed_data';

/// One labelled note of a MAPS recording, times in seconds.
class LabelNote {
  const LabelNote(this.onset, this.offset, this.pitch);
  final double onset;
  final double offset;
  final int pitch;
}

/// A MAPS recording (wav plus its txt labels) and the category it is scored in.
class MapsItem {
  MapsItem(this.wav, this.set, this.category);
  final String wav;
  final String set;
  final String category;

  String get name => wav.split(Platform.pathSeparator).last.replaceAll('.wav', '');
  String get labels => wav.replaceAll(RegExp(r'\.wav$'), '.txt');
}

/// Category of a MAPS file name: ISOL subset with pedal, RAND or UCHO with
/// polyphony, or MUS. Null for files the benchmark does not score.
String? mapsCategory(String name, int polyphony) {
  final parts = name.split('_');
  if (parts.length < 3) return null;
  final pedal = RegExp(r'_S1_').hasMatch(name) ? '+pedal' : '';
  switch (parts[1]) {
    case 'ISOL':
      return 'ISOL ${parts[2]}$pedal';
    case 'RAND':
      return 'RAND ${parts[2]}';
    case 'UCHO':
      return 'UCHO P$polyphony';
    default:
      return parts[1].startsWith('MUS') ? 'MUS' : null;
  }
}

List<LabelNote> readLabels(String path) {
  final out = <LabelNote>[];
  for (final line in File(path).readAsLinesSync()) {
    final f = line.trim().split(RegExp(r'\s+'));
    if (f.length < 3) continue;
    final on = double.tryParse(f[0]), off = double.tryParse(f[1]), p = int.tryParse(f[2]);
    if (on == null || off == null || p == null) continue;
    out.add(LabelNote(on, off, p));
  }
  out.sort((a, b) => a.onset.compareTo(b.onset));
  return out;
}

/// Mono float samples of a 16 or 24-bit PCM wav, channels averaged.
({Float32List samples, int sampleRate}) readWavMono(String path) {
  final b = File(path).readAsBytesSync();
  final d = ByteData.sublistView(b);
  if (String.fromCharCodes(b, 0, 4) != 'RIFF' || String.fromCharCodes(b, 8, 12) != 'WAVE') {
    throw FormatException('not a wav: $path');
  }
  var channels = 0, rate = 0, bits = 0;
  var pos = 12;
  while (pos + 8 <= b.length) {
    final id = String.fromCharCodes(b, pos, pos + 4);
    final size = d.getUint32(pos + 4, Endian.little);
    final body = pos + 8;
    if (id == 'fmt ') {
      channels = d.getUint16(body + 2, Endian.little);
      rate = d.getUint32(body + 4, Endian.little);
      bits = d.getUint16(body + 14, Endian.little);
    } else if (id == 'data') {
      final bytes = bits ~/ 8;
      final end = (body + size).clamp(0, b.length);
      final frames = (end - body) ~/ (bytes * channels);
      final out = Float32List(frames);
      for (var i = 0; i < frames; i++) {
        var sum = 0.0;
        for (var c = 0; c < channels; c++) {
          final at = body + (i * channels + c) * bytes;
          sum += bits == 16
              ? d.getInt16(at, Endian.little) / 32768
              : ((b[at] | b[at + 1] << 8 | b[at + 2] << 16) << 8).toSigned(32) / 2147483648;
        }
        out[i] = sum / channels;
      }
      return (samples: out, sampleRate: rate);
    }
    pos = body + size + (size & 1);
  }
  throw FormatException('no data chunk: $path');
}

/// Every scored recording under `root/set`, sorted by name.
List<MapsItem> listMaps(String root, List<String> sets) {
  final out = <MapsItem>[];
  for (final set in sets) {
    final dir = Directory('$root/$set');
    if (!dir.existsSync()) continue;
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.wav')) continue;
      final txt = f.path.replaceAll(RegExp(r'\.wav$'), '.txt');
      if (!File(txt).existsSync()) continue;
      final name = f.path.split(Platform.pathSeparator).last;
      final poly = name.contains('_UCHO_') ? readLabels(txt).length : 0;
      final cat = mapsCategory(name, poly);
      if (cat != null) out.add(MapsItem(f.path, set, cat));
    }
  }
  out.sort((a, b) => a.wav.compareTo(b.wav));
  return out;
}
