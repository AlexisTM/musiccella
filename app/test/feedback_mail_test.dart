import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/data/feedback_mail.dart';

void main() {
  test('a feedback mail goes to the team, with spaces a mail app reads', () {
    final u = feedbackMail(version: '0.1.0', platform: 'android');
    expect('$u', startsWith('mailto:musiccella@aukmind.com?subject=Musiccella%20feedback%20(0.1.0)&body=What%20would'));
    expect('$u', isNot(contains('+')));
    expect(u.queryParameters['body'], endsWith('Musiccella 0.1.0 · android'));
  });
}
