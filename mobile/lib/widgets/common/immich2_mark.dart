import 'package:flutter/material.dart';
import 'package:immich_mobile/extensions/build_context_extensions.dart';

/// The "²" that follows upstream's "immich" wordmark images, so the app's name reads "Immich²".
/// [height] is the height of the wordmark's letters; the mark sits at their top, like a superscript.
class Immich2Mark extends StatelessWidget {
  final double height;
  final Color? color;

  const Immich2Mark({super.key, required this.height, this.color});

  /// The wordmark's own colour in upstream's inline logo (immich-logo-inline-light/-dark.svg).
  static Color wordmarkColor(BuildContext context) =>
      context.isDarkTheme ? const Color(0xFFACCBFA) : const Color(0xFF4251B0);

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Text(
      '²',
      textScaler: TextScaler.noScaling,
      style: TextStyle(
        fontSize: height * 1.5,
        height: 1,
        fontWeight: FontWeight.w700,
        color: color ?? wordmarkColor(context),
      ),
    ),
  );
}
