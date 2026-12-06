import 'dart:io';

import 'package:test/test.dart';

void main() {
  test('package text stays instrument neutral', () {
    final banned = RegExp(
      'pi'
      'ano|ha'
      'nd|key'
      'board',
      caseSensitive: false,
    );
    final offenders = <String>[];
    for (final dir in ['lib', 'test']) {
      for (final f in Directory(dir).listSync(recursive: true).whereType<File>()) {
        final text = String.fromCharCodes(f.readAsBytesSync());
        for (final m in banned.allMatches(text)) {
          offenders.add('${f.path}: ${text.substring(m.start, m.end)}');
        }
      }
    }
    for (final f in ['pubspec.yaml', 'analysis_options.yaml']) {
      if (banned.hasMatch(File(f).readAsStringSync())) offenders.add(f);
    }
    expect(offenders, isEmpty);
  });
}
