import 'course.dart';

/// A check-up is passed when every one of its steps has at least this many stars.
const checkupPassStars = 2;

enum NodeState { locked, open, current, done, testedOut }

class NodeProgress {
  const NodeProgress(
    this.state, {
    this.stars = 0,
    this.stepsDone = 0,
    this.steps = 0,
    this.waitsFor,
    this.gate,
    this.shortcut,
  });

  final NodeState state;

  /// Lowest best star count over the steps, so 1 means every step has a star.
  final int stars;
  final int stepsDone;
  final int steps;

  /// Locked: the lesson before it in its lane, which must be finished first.
  final String? waitsFor;

  /// Locked: the check-up its lane starts after; pass it or finish every lesson before it.
  final String? gate;

  /// Locked: the check-up whose pass would open it.
  final String? shortcut;

  bool get locked => state == NodeState.locked;
}

/// Where the learner stands on the path, derived from step stars only.
///
/// A lesson is done with a star on every step. Passing a check-up tests out
/// every lesson before it in every lane. Inside a lane a lesson opens once the
/// lesson before it is done or tested out, check-up or not; the first lesson of
/// a lane that starts after a check-up opens when that check-up is passed or
/// every lesson before it is done or tested out. Check-ups are always open.
class CourseProgress {
  CourseProgress._(this.nodes, this.passedCheckups, this.next);

  factory CourseProgress.of(Course course, Map<String, int> stars, Map<String, int> stepCounts) {
    int lowest(String id) {
      final n = stepCounts[id] ?? 0;
      if (n == 0) return 0;
      var m = 3;
      for (var i = 0; i < n; i++) {
        final s = stars['$id#$i'] ?? 0;
        if (s < m) m = s;
      }
      return m;
    }

    int starred(String id) {
      var k = 0;
      for (var i = 0; i < (stepCounts[id] ?? 0); i++) {
        if ((stars['$id#$i'] ?? 0) > 0) k++;
      }
      return k;
    }

    final stages = course.stages;
    final passed = {
      for (final s in stages)
        if (s.checkup case final id? when lowest(id) >= checkupPassStars) id,
    };
    var covered = -1;
    for (final (i, s) in stages.indexed) {
      if (passed.contains(s.checkup)) covered = i;
    }
    bool complete(PathNode n) => n.stage <= covered || lowest(n.id) >= 1;

    final lessons = [
      for (final n in course.nodes)
        if (!n.isCheckup) n,
    ];
    final allBefore = List.filled(stages.length, true);
    for (var k = 0; k < stages.length; k++) {
      final prior = k == 0 || allBefore[k - 1];
      allBefore[k] = prior && lessons.where((n) => n.stage == k).every(complete);
    }
    bool gateOpen(int k) => k == 0 || covered >= k - 1 || allBefore[k - 1];
    String? checkupFrom(int stage) {
      for (var i = stage < 0 ? 0 : stage; i < stages.length; i++) {
        if (stages[i].checkup case final id?) return id;
      }
      return null;
    }

    final nodes = <String, NodeProgress>{};
    PathNode? nextNode;
    for (var lane = 0; lane < course.lanes.length; lane++) {
      PathNode? prev;
      var currentSeen = false;
      for (final n in course.laneNodes(lane)) {
        final p = prev;
        final linked = p != null && p.stage >= n.stage - 1 ? p : null;
        final unlocked = linked != null ? complete(linked) : gateOpen(n.stage);
        final s = lowest(n.id);
        var state = s >= 1
            ? NodeState.done
            : n.stage <= covered
            ? NodeState.testedOut
            : unlocked
            ? NodeState.open
            : NodeState.locked;
        if (state == NodeState.open && !currentSeen) {
          state = NodeState.current;
          currentSeen = true;
          if (nextNode == null || n.column < nextNode.column) nextNode = n;
        }
        nodes[n.id] = NodeProgress(
          state,
          stars: s,
          stepsDone: starred(n.id),
          steps: stepCounts[n.id] ?? 0,
          waitsFor: state == NodeState.locked ? linked?.id : null,
          gate: state == NodeState.locked && linked == null ? stages[n.stage - 1].checkup : null,
          shortcut: state == NodeState.locked ? checkupFrom(linked?.stage ?? n.stage - 1) : null,
        );
        prev = n;
      }
    }
    for (final n in course.nodes.where((n) => n.isCheckup)) {
      final state = passed.contains(n.id)
          ? NodeState.done
          : n.stage < covered
          ? NodeState.testedOut
          : NodeState.open;
      nodes[n.id] = NodeProgress(state, stars: lowest(n.id), stepsDone: starred(n.id), steps: stepCounts[n.id] ?? 0);
    }
    return CourseProgress._(nodes, passed, nextNode?.id);
  }

  final Map<String, NodeProgress> nodes;

  /// Check-ups passed on their own steps; earlier ones they cover are tested out.
  final Set<String> passedCheckups;

  /// The leftmost lesson to play next, where the path starts and focus lands.
  final String? next;

  NodeProgress operator [](String id) => nodes[id] ?? const NodeProgress(NodeState.locked);

  /// Share of lesson steps with a star; tested-out lessons count as done.
  double get completion {
    var done = 0, total = 0;
    for (final n in nodes.values) {
      total += n.steps;
      done += n.state == NodeState.done || n.state == NodeState.testedOut ? n.steps : n.stepsDone;
    }
    return total == 0 ? 0 : done / total;
  }

  bool get started => nodes.values.any((n) => n.stepsDone > 0);
  bool passed(String checkupId) => passedCheckups.contains(checkupId);
}
