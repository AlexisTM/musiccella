import 'package:flutter/material.dart';

/// The launcher icon (assets/icon/icon.svg), rounded like a launcher shows it.
class AppLogo extends StatelessWidget {
  const AppLogo({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size * 0.24),
    child: Image.asset('assets/icon/icon.png', width: size, height: size, filterQuality: FilterQuality.medium),
  );
}
