import 'package:test/test.dart';
import 'package:vocab_lint/src/vocab.dart';

void main() {
  test('camelCase and snake_case parts are caught', () {
    expect(findForbidden('final rightHand = 1; // the piano_keyboard').map((f) => f.$3), ['hand', 'piano', 'keyboard']);
  });

  test('words that merely contain a forbidden word pass', () {
    expect(findForbidden('handle handler shorthand keyboardist pianola'), isEmpty);
  });

  test('all-caps runs split on the right boundary', () {
    List<String> words(String s) => findForbidden(s).map((f) => f.$3).toList();
    expect(words('HANDs'), ['hands']);
    expect(words('PIANOS'), ['pianos']);
    expect(words('KEYBOARD'), ['keyboard']);
    expect(words('HTMLParser'), isEmpty);
    expect(words('MIDIkeyboard'), ['keyboard']);
    expect(words('PIANOsolo'), ['piano']);
  });

  test('offsets point at the word', () {
    const text = 'xx Hands';
    final (offset, length, _) = findForbidden(text).single;
    expect(text.substring(offset, offset + length), 'Hands');
  });

  test('only the generic packages are guarded', () {
    expect(isGuarded('/w/packages/score_io/lib/a.dart'), isTrue);
    expect(isGuarded('/w/packages/instrument_kit/lib/a.dart'), isFalse);
    expect(isGuarded('/w/app/lib/a.dart'), isFalse);
  });
}
