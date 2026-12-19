import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/router.dart';
import '../../ui/brand/studio_theme.dart';
import '../catalog/catalog_page.dart';

class CatalogAdminPage extends StatelessWidget {
  const CatalogAdminPage({super.key});

  @override
  Widget build(BuildContext context) {
    final label = Localizations.localeOf(context).languageCode == 'ru'
        ? 'В админку'
        : 'Back to admin';
    void goBack() => context.go(Routes.admin);

    return CatalogPage(
      leading: CatalogPage.isDesktop(context)
          ? TextButton.icon(
              onPressed: goBack,
              style: TextButton.styleFrom(
                foregroundColor: context.studio.accent,
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 44),
              ),
              icon: const Icon(Icons.arrow_back_rounded, size: 18),
              label: Text(label),
            )
          : IconButton(
              tooltip: label,
              onPressed: goBack,
              icon: Icon(Icons.arrow_back_rounded, color: context.studio.ink),
            ),
    );
  }
}
