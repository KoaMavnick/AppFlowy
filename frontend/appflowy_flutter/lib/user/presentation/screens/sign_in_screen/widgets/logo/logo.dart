import 'package:flutter/material.dart';

/// Notely logo: clean neutral mark with crisp white "N".
class AFLogo extends StatelessWidget {
  const AFLogo({
    super.key,
    this.size = const Size.square(36),
  });

  final Size size;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size.width,
      height: size.height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size.width * 0.22),
        color: isDark ? const Color(0xFF2F2F2F) : const Color(0xFF242424),
        border: Border.all(
          color: isDark
              ? const Color(0xFF454545)
              : const Color(0xFF1A1A1A),
        ),
      ),
      child: Text(
        'N',
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: size.height * 0.62,
          height: 1,
        ),
      ),
    );
  }
}
