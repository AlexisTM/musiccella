import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'app.dart';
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

/// What ships with the app without being a Dart package, for the licenses page.
void addBundledLicenses() => LicenseRegistry.addLicense(() async* {
  Future<LicenseEntry> entry(String name, String asset) async =>
      LicenseEntryWithLineBreaks([name], await rootBundle.loadString(asset));
  yield await entry('FreePats Grand Piano (YDP)', 'assets/sounds/LICENSE-piano.txt');
  yield await entry('TinySoundFont', 'assets/licenses/tinysoundfont.txt');
  yield await entry('miniaudio', 'assets/licenses/miniaudio.txt');
  yield await entry('stb_vorbis', 'assets/licenses/stb_vorbis.txt');
  yield await entry('Bravura', 'assets/licenses/bravura.txt');
});
