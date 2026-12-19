import 'package:flutter/material.dart';

import '../../ui/brand/design_tokens.dart';
import '../../ui/brand/studio_theme.dart';

/// Portrait (3:4), two separately scaled lines and their vertical gaps.
double catalogTileHeight(BuildContext context, double width) {
  final scaler = MediaQuery.textScalerOf(context);
  double line(TextStyle style) =>
      (scaler.scale(style.fontSize!) * style.height!).ceilToDouble();
  return width * 4 / 3 +
      10 +
      line(AppText.smallStrong) +
      2 +
      line(AppText.caption);
}

class CatalogPhotoPlaceholder extends StatelessWidget {
  const CatalogPhotoPlaceholder({super.key});
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: context.studio.veil,
    child: Center(
      child: Icon(
        Icons.person_outline_rounded,
        size: 40,
        color: context.studio.muted,
      ),
    ),
  );
}
