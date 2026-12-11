import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every text under [root] that is cut: taller than the box it got, ellipsized, or off screen.
List<String> cutTexts(WidgetTester tester, Finder root) {
  final screen = Offset.zero & tester.view.physicalSize / tester.view.devicePixelRatio;
  final cut = <String>[];
  void visit(RenderObject o) {
    if (o is RenderParagraph) {
      final text = o.text.toPlainText();
      final box = MatrixUtils.transformRect(o.getTransformTo(null), Offset.zero & o.size);
      if (o.didExceedMaxLines) cut.add('$text: ellipsized');
      if (o.getMaxIntrinsicHeight(o.size.width) > o.size.height + 0.5) cut.add('$text: taller than its box');
      if (box.left < screen.left - 0.5 || box.right > screen.right + 0.5) cut.add('$text: off screen at $box');
    }
    o.visitChildren(visit);
  }

  for (final e in root.evaluate()) {
    visit(e.renderObject!);
  }
  return cut;
}
