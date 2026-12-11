import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every text under [root] that is cut or unreadable: taller or wider than the
/// box it got, ellipsized, off screen, clipped by an ancestor, or scaled below [minScale].
List<String> cutTexts(WidgetTester tester, Finder root, {double minScale = 0.75}) {
  final screen = Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
  final cut = <String>[];
  void visit(RenderObject o) {
    if (o is RenderParagraph) {
      final text = o.text.toPlainText();
      if (_isIcon(text)) return;
      final transform = o.getTransformTo(null);
      final box = MatrixUtils.transformRect(transform, Offset.zero & o.size);
      final scale = transform.getMaxScaleOnAxis();
      if (o.didExceedMaxLines) cut.add('$text: ellipsized');
      if (o.getMaxIntrinsicHeight(o.size.width) > o.size.height + 0.5) cut.add('$text: taller than its box');
      if (!o.softWrap && o.getMaxIntrinsicWidth(double.infinity) > o.size.width + 0.5) {
        cut.add('$text: wider than its box');
      }
      if (scale < minScale) cut.add('$text: scaled to ${scale.toStringAsFixed(2)}');
      // Content inside a scroll view can be scrolled to, so clips only count up to it.
      Rect? visible = screen;
      for (RenderObject child = o, parent = o.parent!; ; child = parent, parent = parent.parent!) {
        if (parent is RenderAbstractViewport) {
          visible = null;
          break;
        }
        final clip = parent.describeApproximatePaintClip(child);
        if (clip != null) visible = visible!.intersect(MatrixUtils.transformRect(parent.getTransformTo(null), clip));
        if (parent.parent == null) break;
      }
      if (visible != null && !_contains(visible, box)) cut.add('$text: clipped or off screen at $box');
    }
    o.visitChildren(visit);
  }

  for (final e in root.evaluate()) {
    visit(e.renderObject!);
  }
  return cut;
}

bool _contains(Rect outer, Rect inner) =>
    inner.left >= outer.left - 0.5 &&
    inner.top >= outer.top - 0.5 &&
    inner.right <= outer.right + 0.5 &&
    inner.bottom <= outer.bottom + 0.5;

/// Icon glyphs sit in the private use areas; they are pictures, not text.
bool _isIcon(String text) => text.isNotEmpty && text.runes.every((r) => (r >= 0xE000 && r <= 0xF8FF) || r >= 0xF0000);
