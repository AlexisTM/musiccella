import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/main.dart';
import 'package:musiccella/screens/about_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Musiccella',
      packageName: 'musiccella',
      version: '0.1.0',
      buildNumber: '1',
      buildSignature: '',
    );
  });
  tearDown(() => openLink = (_) async => false);

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: AboutScreen()));
    await tester.pumpAndSettle();
  }

  testWidgets('feedback opens a mail to the team with the version', (tester) async {
    Uri? sent;
    openLink = (u) async {
      sent = u;
      return true;
    };
    await open(tester);
    expect(find.text('Version 0.1.0'), findsOneWidget);
    await tester.tap(find.byKey(const Key('feedback')));
    await tester.pumpAndSettle();
    expect(sent?.path, 'musiccella@aukmind.com');
    expect('$sent', contains('(0.1.0)'));
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('without a mail app the address is shown to copy', (tester) async {
    openLink = (_) async => false;
    await open(tester);
    await tester.tap(find.byKey(const Key('feedback')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AlertDialog, 'musiccella@aukmind.com'), findsOneWidget);
  });

  test('the licenses page lists what ships outside Dart packages', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    addBundledLicenses();
    final names = {await for (final l in LicenseRegistry.licenses) ...l.packages};
    expect(names, containsAll(['FreePats Grand Piano (YDP)', 'TinySoundFont', 'miniaudio', 'stb_vorbis', 'Bravura']));
  });
}
