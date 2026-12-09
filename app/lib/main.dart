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
