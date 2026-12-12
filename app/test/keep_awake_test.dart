import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/platform/keep_awake.dart';

void main() {
  late List<bool> calls;
  setUp(() {
    calls = [];
    final was = KeepAwake.toggle;
    KeepAwake.toggle = (on) async => calls.add(on);
    addTearDown(() => KeepAwake.toggle = was);
  });

  testWidgets('nested holders take the lock once and release it with the last', (tester) async {
    await tester.pumpWidget(const KeepAwake(child: KeepAwake(child: SizedBox())));
    expect(calls, [true]);
    expect(KeepAwake.holders, 2);
    await tester.pumpWidget(const KeepAwake(child: SizedBox()));
    expect(calls, [true]);
    await tester.pumpWidget(const SizedBox());
    expect(calls, [true, false]);
    expect(KeepAwake.holders, 0);
  });

  testWidgets('a platform without the plugin does not break the screen', (tester) async {
    KeepAwake.toggle = (on) => throw UnsupportedError('no plugin');
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: KeepAwake(child: Text('x')),
      ),
    );
    expect(find.text('x'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(KeepAwake.holders, 0);
  });
}
