import 'dart:async';

import 'package:flutter/material.dart';

/// One labelled run of items in a [FastScroller], starting at item [start].
class ScrollSection {
  const ScrollSection(this.label, this.start);
  final String label;
  final int start;
}

/// A draggable thumb on the right edge of a scrolling list that jumps through [sections].
///
/// While scrolling or dragging, the section labels appear along the track, spaced by how many
/// items each holds, and a bubble names the section under the thumb.
class FastScroller extends StatefulWidget {
  const FastScroller({
    super.key,
    required this.controller,
    required this.sections,
    required this.itemCount,
    required this.child,
  });

  final ScrollController controller;
  final List<ScrollSection> sections;
  final int itemCount;
  final Widget child;

  /// Room the list should leave on its right for the thumb.
  static const gutter = 28.0;

  @override
  State<FastScroller> createState() => _FastScrollerState();
}

class _FastScrollerState extends State<FastScroller> {
  static const _pad = 12.0;
  static const _labelGap = 22.0;
  static const _dotGap = 7.0;
  static const _thumbHeight = 40.0;

  final _metrics = ValueNotifier<ScrollMetrics?>(null);
  final _active = ValueNotifier(false);
  var _dragging = false;
  Timer? _hide;

  @override
  void dispose() {
    _hide?.cancel();
    _metrics.dispose();
    _active.dispose();
    super.dispose();
  }

  void _wake() {
    _active.value = true;
    _hide?.cancel();
    if (!_dragging) _hide = Timer(const Duration(milliseconds: 1200), () => _active.value = false);
  }

  bool _onScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    _metrics.value = n.metrics;
    if (n is ScrollUpdateNotification) _wake();
    return false;
  }

  bool _onMetrics(ScrollMetricsNotification n) {
    if (n.depth == 0) _metrics.value = n.metrics;
    return false;
  }

  double _fraction(ScrollMetrics m) => m.maxScrollExtent <= 0 ? 0 : (m.pixels / m.maxScrollExtent).clamp(0.0, 1.0);

  void _jump(double dy, double height) {
    final c = widget.controller;
    if (!c.hasClients) return;
    final max = c.position.maxScrollExtent;
    final f = ((dy - _pad) / (height - 2 * _pad)).clamp(0.0, 1.0);
    c.jumpTo(f * max);
  }

  // Items are about the same height, so the item at the top sits at pixels / (max + viewport) of the list.
  double _itemsPerPixel(ScrollMetrics m) => widget.itemCount / (m.maxScrollExtent + m.viewportDimension);

  double _fractionOf(int index, ScrollMetrics m) => (index / _itemsPerPixel(m) / m.maxScrollExtent).clamp(0.0, 1.0);

  ScrollSection? _sectionAt(double fraction, ScrollMetrics m) {
    final s = widget.sections;
    if (s.isEmpty) return null;
    final index = (fraction * m.maxScrollExtent * _itemsPerPixel(m)).floor();
    var lo = 0, hi = s.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      s[mid].start <= index ? lo = mid : hi = mid - 1;
    }
    return s[lo];
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        NotificationListener<ScrollMetricsNotification>(
          onNotification: _onMetrics,
          child: NotificationListener<ScrollNotification>(onNotification: _onScroll, child: widget.child),
        ),
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) => ListenableBuilder(
              listenable: Listenable.merge([_metrics, _active]),
              builder: (context, _) {
                final m = _metrics.value;
                if (m == null || m.maxScrollExtent <= 0 || widget.itemCount < 2) return const SizedBox.shrink();
                return _track(context, box.maxHeight, m);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _track(BuildContext context, double height, ScrollMetrics m) {
    final fraction = _fraction(m);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final active = _active.value;
    final span = height - 2 * _pad;
    final thumbY = _pad + fraction * span;
    final current = _sectionAt(fraction, m);

    final marks = <Widget>[];
    if (active) {
      final sections = widget.sections;
      final ys = [for (final s in sections) _pad + _fractionOf(s.start, m) * span];
      int size(int i) => (i + 1 < sections.length ? sections[i + 1].start : widget.itemCount) - sections[i].start;
      // Bigger sections claim room first, so a crowded stretch keeps its busiest label.
      final labelled = <int>[];
      for (final i in List.generate(sections.length, (i) => i)..sort((a, b) => size(b) - size(a))) {
        if (labelled.every((j) => (ys[i] - ys[j]).abs() >= _labelGap)) labelled.add(i);
      }
      var lastDot = double.negativeInfinity;
      for (var i = 0; i < sections.length; i++) {
        final y = ys[i];
        if (labelled.contains(i)) {
          marks.add(
            Positioned(
              right: FastScroller.gutter - 4,
              top: y - 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(sections[i].label, style: theme.textTheme.labelMedium),
              ),
            ),
          );
        } else if (y - lastDot >= _dotGap && labelled.every((j) => (y - ys[j]).abs() >= 12)) {
          lastDot = y;
          marks.add(
            Positioned(
              right: FastScroller.gutter + 4,
              top: y - 2,
              child: Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(color: scheme.outline, shape: BoxShape.circle),
              ),
            ),
          );
        }
      }
    }

    final thumb = Positioned(
      right: 6,
      top: (thumbY - _thumbHeight / 2).clamp(0.0, height - _thumbHeight),
      child: Container(
        width: active ? 8 : 5,
        height: _thumbHeight,
        decoration: BoxDecoration(
          color: active ? scheme.primary : scheme.outline.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    );

    return Stack(
      children: [
        // Always present, so the gutter below keeps its slot and an ongoing drag survives the labels appearing.
        Positioned.fill(
          child: IgnorePointer(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                ...marks,
                if (active && current != null)
                  Positioned(
                    right: 64,
                    top: (thumbY - 18).clamp(0.0, height - 36),
                    child: Material(
                      key: const Key('fastScrollerBubble'),
                      elevation: 3,
                      color: scheme.surface,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          border: Border(bottom: BorderSide(color: scheme.primary, width: 2)),
                        ),
                        child: Text(
                          current.label,
                          style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        // Only the gutter takes drags, so swiping the list itself still scrolls it.
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: FastScroller.gutter,
          child: GestureDetector(
            key: const Key('fastScroller'),
            behavior: HitTestBehavior.opaque,
            onVerticalDragStart: (d) {
              _dragging = true;
              _wake();
              _jump(d.localPosition.dy, height);
            },
            onVerticalDragUpdate: (d) => _jump(d.localPosition.dy, height),
            onVerticalDragEnd: (_) {
              _dragging = false;
              _wake();
            },
            onVerticalDragCancel: () {
              _dragging = false;
              _wake();
            },
            onTapDown: (d) => _jump(d.localPosition.dy, height),
            child: Stack(clipBehavior: Clip.none, children: [thumb]),
          ),
        ),
      ],
    );
  }
}
