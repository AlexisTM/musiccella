import 'package:flutter/widgets.dart';

/// Gives [child] at least the box's height to spread out in, and scales it
/// down when its natural height is taller, so nothing is clipped.
///
/// The child must support intrinsic sizing (no LayoutBuilder inside).
class FitBox extends StatelessWidget {
  const FitBox({super.key, required this.child, this.alignment = Alignment.topLeft});
  final Widget child;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: alignment,
      child: SizedBox(
        width: box.hasBoundedWidth ? box.maxWidth : null,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: box.hasBoundedHeight ? box.maxHeight : 0),
          child: IntrinsicHeight(child: child),
        ),
      ),
    ),
  );
}
