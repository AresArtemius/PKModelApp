// Offline diagnostic of remaining legacy surfaces in the main navigation.
// The platform is light; the in-app appearance is selected independently.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/account_profile_service.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/profile/account_profile_edit_page.dart';
import 'package:modelapp/features/admin/catalog_admin_page.dart';
import 'package:modelapp/features/admin/create_casting_admin_page.dart';

import 'admin_review.dart' show mountAdmin;
import 'feed_review.dart' show mountFeed;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _folder = 'Shell-Review';

Future<void> _record(WidgetTester t, String name) async {
  await t.pumpAndSettle();
  if (_dir.isEmpty) return;
  final screen = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('feed-review')),
  );
  final image = await screen.toImage();
  try {
    await expectLater(image, matchesGoldenFile('$_dir/$_folder/$name.png'));
  } finally {
    image.dispose();
  }
}

// Keep the first cause of each layout failure but still capture the settled UI.
void _review(String name, WidgetTesterCallback check) {
  testWidgets(name, (t) async {
    final previous = FlutterError.onError;
    final failures = <String>{};
    FlutterError.onError = (error) {
      final title = error.exceptionAsString().split('\n').first;
      if (failures.isEmpty ||
          title.contains('overflowed') ||
          title.contains('unbounded height')) {
        failures.add(title);
      }
    };
    try {
      await check(t);
    } on TestFailure catch (failure) {
      failures.add(failure.toString());
    } finally {
      FlutterError.onError = previous;
    }
    if (failures.isNotEmpty) fail('$name: ${failures.join('; ')}');
  });
}

void main() {
  fixture.setupAccounts();
  const routes = {
    Routes.accountProfile: AccountProfileEditPage,
    Routes.catalogAdmin: CatalogAdminPage,
    Routes.createCastingAdmin: CreateCastingAdminPage,
  };
  final shell = appRoutes.whereType<ShellRoute>().single;
  final profileRoutes = shell.routes
      .whereType<GoRoute>()
      .where((r) => r.path == Routes.accountProfile)
      .toList();
  for (final offline in [false, true]) {
    final name = offline
        ? 'account-profile-offline'
        : 'account-profile-loading';
    _review(name, (t) async {
      final response = Completer<AccountOwnerProfile>();
      await mountFeed(
        t,
        path: Routes.accountProfile,
        shellRoutes: profileRoutes,
        settle: false,
        extra: [
          accountOwnerProfileProvider.overrideWith((_) => response.future),
        ],
      );
      if (offline) {
        response.completeError(StateError('probe-offline'));
      } else {
        response.complete(AccountOwnerProfile.empty());
      }
      await _record(t, name);
      if (offline) {
        expect(find.textContaining('probe-offline'), findsNothing);
      }
    });
  }
  for (final (width, dark, lang) in [
    (390, false, 'ru'),
    (390, true, 'ru'),
    (320, true, 'ru'),
    (768, false, 'en'),
    (1440, true, 'ru'),
  ]) {
    for (final entry in routes.entries) {
      final path = entry.key;
      final name =
          '${path.substring(1)}-$width-$lang-${dark ? 'dark' : 'light'}';
      _review(name, (t) async {
        if (path == Routes.accountProfile) {
          await mountFeed(
            t,
            path: path,
            width: width.toDouble(),
            dark: dark,
            lang: lang,
            scale: width == 320 ? 1.5 : 1,
            shellRoutes: profileRoutes,
            extra: [
              accountOwnerProfileProvider.overrideWith(
                (_) => AccountOwnerProfile.empty(),
              ),
            ],
          );
        } else {
          await mountAdmin(
            t,
            path,
            width: width.toDouble(),
            dark: dark,
            lang: lang,
          );
        }
        await _record(t, name);
        final body = find
            .descendant(
              of: find.byType(entry.value),
              matching: find.byType(Scaffold),
            )
            .first;
        final sc = t.widget<Scaffold>(body);
        final color =
            sc.backgroundColor ??
            Theme.of(t.element(body)).scaffoldBackgroundColor;
        if (dark) {
          expect(
            color.computeLuminance(),
            lessThan(0.5),
            reason: '$path: light scaffold $color despite selected dark theme',
          );
        }
      });
    }
  }
}
