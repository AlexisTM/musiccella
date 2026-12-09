import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/curriculum/names.dart';

void main() {
  test('skill keys read as plain English', () {
    expect(skillName('rhythm:quarters'), 'Quarter notes');
    expect(skillName('role:lh'), 'Left hand');
    expect(skillName('note:C4'), 'Middle C');
    expect(skillName('note:F#4'), 'Note F♯4');
    expect(skillName('interval:third'), 'Skips (thirds)');
    expect(skillName('chord:Am'), 'A minor chord');
    expect(skillName('chord:G'), 'G major chord');
    expect(skillName('pedal:legato'), 'Legato');
  });

  test('modes and step kinds have names', () {
    expect(modeName('wait'), 'Wait for me');
    expect(stepKindName('ear'), 'Play by ear');
  });
}
