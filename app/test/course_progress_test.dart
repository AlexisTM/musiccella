import 'package:flutter_test/flutter_test.dart';
import 'package:musiccella/curriculum/course.dart';
import 'package:musiccella/curriculum/progress.dart';

final _course = Course(
  't',
  'Test',
  const [Lane('a', 'A'), Lane('b', 'B'), Lane('c', 'C')],
  const [
    Stage({
      'a': ['a1', 'a2'],
      'b': ['b1'],
    }, checkup: 'cu1'),
    Stage({
      'a': ['a3'],
      'b': ['b2'],
      'c': ['c1', 'c2'],
    }, checkup: 'cu2'),
    Stage({
      'c': ['c3'],
    }),
  ],
);

final _steps = {
  for (final id in [..._course.lessonIds, ..._course.checkupIds]) id: 2,
};

Map<String, int> _all(String id, int stars) => {'$id#0': stars, '$id#1': stars};

CourseProgress _progress(Map<String, int> stars) => CourseProgress.of(_course, stars, _steps);

void main() {
  test('lays out lessons column by column with check-ups in their own column', () {
    expect(_course.lessonIds, ['a1', 'b1', 'a2', 'a3', 'b2', 'c1', 'c2', 'c3']);
    expect(_course.node('cu1')!.column, 2);
    expect(_course.node('c2')!.column, 4);
    expect(_course.node('cu2')!.column, 5);
    expect(_course.columns, 7);
  });

  test('the first lesson of every lane that starts the path is open', () {
    final p = _progress(const {});
    expect(p['a1'].state, NodeState.current);
    expect(p['b1'].state, NodeState.current);
    expect(p['a2'].state, NodeState.locked);
    expect(p['a2'].waitsFor, 'a1');
    expect(p['a2'].shortcut, 'cu1');
    expect(p['c1'].state, NodeState.locked);
    expect(p['c1'].gate, 'cu1');
    expect(p['cu1'].state, NodeState.open);
    expect(p['cu2'].state, NodeState.open);
    expect(p.next, 'a1');
  });

  test('the next lesson unlocks after one star on every step', () {
    expect(_progress(const {'a1#0': 3})['a2'].state, NodeState.locked);
    final p = _progress(_all('a1', 1));
    expect(p['a1'].state, NodeState.done);
    expect(p['a1'].stars, 1);
    expect(p['a2'].state, NodeState.current);
    expect(p.next, 'b1');
  });

  test('a passed check-up tests out earlier lessons in every lane and unlocks the next ones', () {
    final p = _progress({..._all('a1', 3), 'cu1#0': 2, 'cu1#1': 3});
    expect(p.passedCheckups, {'cu1'});
    expect(p['cu1'].state, NodeState.done);
    expect(p['a1'].state, NodeState.done, reason: 'earned stars stay');
    expect(p['a2'].state, NodeState.testedOut);
    expect(p['b1'].state, NodeState.testedOut);
    expect(p['a3'].state, NodeState.current);
    expect(p['b2'].state, NodeState.current);
    expect(p['c1'].state, NodeState.current);
    expect(p['c2'].state, NodeState.locked);
    expect(p['c2'].shortcut, 'cu2');
  });

  test('a failed check-up changes nothing', () {
    final p = _progress({'cu1#0': 3, 'cu1#1': 1});
    final fresh = _progress(const {});
    expect(p.passedCheckups, isEmpty);
    expect(p['cu1'].state, NodeState.open);
    expect(p['cu1'].stars, 1);
    for (final id in _course.lessonIds) {
      expect(p[id].state, fresh[id].state, reason: id);
    }
  });

  test('finishing every lesson before a check-up opens a lane that starts after it', () {
    final p = _progress({..._all('a1', 1), ..._all('a2', 2), ..._all('b1', 1)});
    expect(p['c1'].state, NodeState.current);
    expect(p.passedCheckups, isEmpty);
  });

  test('a later check-up also covers the check-ups before it', () {
    final p = _progress(_all('cu2', 2));
    expect(p['cu1'].state, NodeState.testedOut);
    expect(p['c2'].state, NodeState.testedOut);
    expect(p['c3'].state, NodeState.current);
    expect(p.next, 'c3');
  });
}
