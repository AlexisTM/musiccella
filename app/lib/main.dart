import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'curriculum/course.dart';
import 'data/db.dart';
import 'platform/device_info.dart';
import 'state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  addBundledLicenses();
  await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  // Bars come back on an edge swipe and hide again by themselves.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  final device = await DeviceInfo.load();
  // No touch on TV, so focus must always be visible.
  if (device.tv) FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTraditional;
  final storage = await getApplicationSupportDirectory();
  final db = AppDatabase();
  runApp(
    ProviderScope(
      overrides: [
        deviceInfoProvider.overrideWithValue(device),
        databaseProvider.overrideWithValue(db),
        storageDirProvider.overrideWithValue(storage),
      ],
      child: const PianoApp(),
    ),
  );
}

/// What ships outside Dart packages; flauk's tool/licenses.py writes the index from tool/licenses.yaml.
void addBundledLicenses() => LicenseRegistry.addLicense(() async* {
  final index = jsonDecode(await rootBundle.loadString('assets/licenses/index.json'))['licenses'] as Map;
  for (final MapEntry(key: name as String, value: asset as String) in index.entries) {
    yield LicenseEntryWithLineBreaks([name], await rootBundle.loadString(asset));
  }
  // Scores under CC BY or BY-SA, each with its credit; public-domain and CC0 scores need none.
  final credited = (await loadLibraryIndex()).where((e) => !e.unconditional).toList();
  if (credited.isNotEmpty) {
    yield LicenseEntryWithLineBreaks(
      ['Musiccella score library'],
      [
        'These library scores are piano editions of public-domain works, shared under Creative Commons. '
            'The licence applies to the edition.',
        for (final e in credited)
          [
            '${e.title} (${e.composer})',
            e.attribution,
            'Licence: ${e.license} ${e.licenseUrl}',
            if (e.sourceUrl.isNotEmpty) 'Source: ${e.sourceUrl}',
            if (e.changes.isNotEmpty) 'Changes: ${e.changes}',
          ].join('\n'),
      ].join('\n\n'),
    );
  }
});
