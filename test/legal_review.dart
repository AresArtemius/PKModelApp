// Offline diagnostic. Run explicitly, not as part of the default test suite.
// No real user, consent, mail, payment or deletion requests.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/auth/register_page.dart';
import 'package:modelapp/features/legal/legal_documents.dart';
import 'package:modelapp/features/legal/legal_page_v2.dart';
import 'package:modelapp/features/legal/requisites_card.dart';

import 'feed_review.dart' show mountFeed;
import 'public_account_review.dart' as fixture;
import 'settings_review.dart' show mountSettings;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _folder = 'Legal-After';
final _paths = [...legalDocuments.map((d) => d.route), Routes.accountDeletion];

Future<void> openLegalReview(
  WidgetTester t,
  String path, {
  required double width,
  bool dark = false,
  String lang = 'ru',
}) async {
  await mountFeed(
    t,
    path: path,
    guest: true,
    width: width,
    dark: dark,
    lang: lang,
    scale: width == 320 ? 1.5 : 1,
    outsideRoutes: [
      ...appRoutes.whereType<GoRoute>().where(
        (r) => _paths.contains(r.path) || r.path == Routes.register,
      ),
      // A marker for the login destination; do not launch the landing video.
      GoRoute(
        path: Routes.login,
        builder: (_, _) => const Scaffold(body: Text('LOGIN DESTINATION')),
      ),
    ],
  );
}

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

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
    } finally {
      FlutterError.onError = previous;
    }
    if (failures.isNotEmpty) fail('$name: ${failures.join('; ')}');
  });
}

void main() {
  fixture.setupAccounts();
  for (final (width, dark, lang) in [
    (390, false, 'ru'),
    (390, true, 'ru'),
    (320, true, 'ru'),
    (768, false, 'en'),
    (900, false, 'ru'),
    (1180, false, 'en'),
    (1440, true, 'ru'),
  ]) {
    final ru = lang == 'ru';
    final suffix = '$width-$lang-${dark ? 'dark' : 'light'}';
    _review('hub-$suffix', (t) async {
      await mountSettings(
        t,
        Routes.dataPrivacy,
        width: width.toDouble(),
        dark: dark,
        lang: lang,
      );
      await _record(t, 'hub-$suffix');
      await _tap(
        t,
        find.byKey(const ValueKey('document:${Routes.privacyPolicy}')),
      );
      await _record(t, 'hub-reader-$suffix');
      await _tap(t, find.byKey(const ValueKey('legal-size')));
      await _record(t, 'hub-zoom-$suffix');
      await _tap(t, find.byIcon(Icons.arrow_back_rounded));
      expect(find.byKey(const ValueKey('open-export')), findsOneWidget);
    });
    for (final path in _paths) {
      final name = '${path.substring(1)}-$suffix';
      _review(name, (t) async {
        await openLegalReview(
          t,
          path,
          width: width.toDouble(),
          dark: dark,
          lang: lang,
        );
        final page = t.widget<LegalPageV2>(find.byType(LegalPageV2));
        expect(page.currentRoute, path);
        expect(page.sections, isNotEmpty);
        final expected = <String, String>{
          for (final doc in legalDocuments) doc.route: doc.title(ru),
          Routes.accountDeletion: ru ? 'Удаление аккаунта' : 'Account deletion',
        };
        expect(page.title, expected.remove(path));
        final paged =
            path == Routes.termsOfService ||
            path == Routes.processingNotice ||
            path == Routes.cookiePolicy ||
            path == Routes.childSafety;
        final shortcut = find.byKey(const ValueKey('child-safety-report'));
        expect(
          shortcut,
          path == Routes.childSafety ? findsOneWidget : findsNothing,
        );
        final company = path == Routes.requisites;
        final deletion = path == Routes.accountDeletion;
        if (width == 390 ||
            width == 1440 ||
            path == Routes.privacyPolicy ||
            deletion ||
            company) {
          await _record(t, name);
        }
        final inline = width < LegalPageV2.tocBreakpoint;
        if (deletion) {
          expect(find.byKey(const ValueKey('legal-toc')), findsNothing);
          expect(find.byKey(const ValueKey('deletion-body-0')), findsOneWidget);
          for (var i = 1; i < page.sections.length; i++) {
            expect(find.byKey(ValueKey('deletion-body-$i')), findsNothing);
          }
        }
        if (company) {
          expect(find.byKey(const ValueKey('legal-toc')), findsNothing);
          expect(
            find.byType(RequisitesCard),
            findsNWidgets(page.sections.length),
          );
          expect(
            find.byKey(const ValueKey('requisites-body-bank')),
            findsNothing,
          );
        }
        final headings = find.byWidgetPredicate((w) => w is SelectableText);
        for (final (i, section) in page.sections.indexed) {
          expect(section.body.trim(), isNotEmpty);
          if (deletion) {
            final item = find.byKey(ValueKey('deletion-section-$i'));
            expect(
              find.descendant(of: item, matching: find.text(section.title)),
              findsOneWidget,
            );
            if (!inline) {
              await _tap(t, find.byKey(ValueKey('legal-toc-entry-$i')));
            } else if (i == 1) {
              await t.tap(item);
              await t.pumpAndSettle();
            } else if (i > 1) {
              await _tap(t, item);
            }
            expect(item.hitTestable(), findsOneWidget);
            expect(find.byKey(ValueKey('deletion-body-$i')), findsOneWidget);
            if (i == 1) {
              expect(
                find.byKey(const ValueKey('deletion-body-0')),
                findsNothing,
              );
              await _record(t, '$name-section');
            }
            if (i == 3 && width == 390) await _record(t, '$name-details');
            continue;
          }
          if (company) {
            final group = RequisitesGroup.at(i, page.sections.length);
            final card = find.byType(RequisitesCard).at(i);
            final label = find.descendant(
              of: card,
              matching: find.text(section.title),
            );
            expect(label, findsOneWidget);
            if (!inline) {
              await _tap(t, find.byKey(ValueKey('legal-toc-entry-$i')));
            } else if (group.collapsible) {
              await _tap(t, label);
            } else {
              await t.ensureVisible(label);
              await t.pumpAndSettle();
            }
            expect(label.hitTestable(), findsOneWidget);
            expect(
              find.byKey(ValueKey('requisites-body-${group.name}')),
              findsOneWidget,
            );
            if (group == RequisitesGroup.bank) {
              await _record(t, '$name-bank');
            }
            continue;
          }
          if (inline) {
            await _tap(t, find.byKey(const ValueKey('legal-toc')));
            if (section == page.sections.first &&
                (path == Routes.privacyPolicy || paged) &&
                width == 390) {
              await _record(t, '$name-toc');
            }
          }
          final link = find.byKey(ValueKey('legal-toc-entry-$i'));
          expect(
            find.descendant(of: link, matching: find.text(section.title)),
            findsOneWidget,
          );
          await _tap(t, link);
          final heading = headings.evaluate().where(
            (e) => (e.widget as SelectableText).data == section.title,
          );
          expect(heading, hasLength(1));
          if (paged) {
            expect(find.text(section.body), findsOneWidget);
            if (section == page.sections[3]) {
              await _record(t, '$name-section');
            }
            if (path == Routes.cookiePolicy &&
                section == page.sections[2] &&
                width == 390) {
              await _record(t, '$name-analytics');
            }
            if (path == Routes.processingNotice &&
                section == page.sections.last &&
                width == 390) {
              await _record(t, '$name-withdrawal');
            }
          }
          final top = t.getTopLeft(find.byWidget(heading.single.widget)).dy;
          if (width == 390 && !dark && section.title == 'Запросы по данным') {
            await _record(t, '$name-section');
          }
          expect(
            top,
            inInclusiveRange(0, t.getSize(find.byType(LegalPageV2)).height - 1),
          );
        }
        if (company) {
          await _tap(t, find.byKey(const ValueKey('requisites-contacts')));
          final contacts = find.byKey(
            const ValueKey('requisites-body-contacts'),
          );
          expect(
            find
                .descendant(of: contacts, matching: find.byType(IconButton))
                .first
                .hitTestable(),
            findsOneWidget,
          );
          await _record(t, '$name-contacts');
        }
        for (final route in expected.keys) {
          expect(find.byKey(ValueKey('document:$route')), findsOneWidget);
        }
        await t.ensureVisible(
          find.byKey(ValueKey('document:${expected.keys.last}')),
        );
        await t.pumpAndSettle();
        if (width == 320 || width == 390 && !dark || width == 1440) {
          await _record(t, '$name-end');
        }
        await _tap(t, find.byKey(ValueKey('document:${expected.keys.last}')));
        expect(
          t.widget<LegalPageV2>(find.byType(LegalPageV2)).currentRoute,
          expected.keys.last,
        );
      });
    }
  }

  for (final phone in [false, true]) {
    final mode = phone ? 'phone' : 'email';
    _review('register-$mode-all-links', (t) async {
      await openLegalReview(t, Routes.register, width: 390, dark: phone);
      if (phone) await _tap(t, find.text('Телефон'));
      final input = find.byType(TextField).first;
      await t.enterText(input, phone ? '0000000000' : 'probe@example.invalid');
      await t.pumpAndSettle();
      final value = t.widget<TextField>(input).controller!.text;
      expect(value, isNotEmpty);
      if (phone) await _record(t, 'register-phone');
      for (final link in const {
        'Конфиденциальность': Routes.privacyPolicy,
        'Условия': Routes.termsOfService,
        'Безопасность детей': Routes.childSafety,
        'Cookies': Routes.cookiePolicy,
        'Обработка данных': Routes.processingNotice,
        'Реквизиты': Routes.requisites,
      }.entries) {
        await _tap(t, find.text(link.key));
        expect(
          t.widget<LegalPageV2>(find.byType(LegalPageV2)).currentRoute,
          link.value,
        );
        await _tap(t, find.byKey(const ValueKey('legal-back')));
        expect(t.widget<TextField>(input).controller!.text, value);
        expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);
      }
    });
  }
  for (final width in [390, 1440]) {
    for (final follow in [false, true]) {
      final name = 'register-$width-${follow ? 'chain' : 'direct'}';
      _review(name, (t) async {
        await openLegalReview(t, Routes.register, width: width.toDouble());
        const email = 'probe@example.invalid';
        await t.enterText(find.byType(TextField).first, email);
        await t.testTextInput.receiveAction(TextInputAction.done);
        await t.pumpAndSettle();
        if (!follow) await _record(t, 'register-$width');
        await _tap(t, find.text('Конфиденциальность').first);
        expect(
          t.widget<LegalPageV2>(find.byType(LegalPageV2)).currentRoute,
          Routes.privacyPolicy,
        );
        if (follow) {
          await _tap(
            t,
            find.widgetWithText(TextButton, 'Условия использования'),
          );
          expect(
            t.widget<LegalPageV2>(find.byType(LegalPageV2)).currentRoute,
            Routes.termsOfService,
          );
        }
        await _record(t, name);
        final back = find.byKey(const ValueKey('legal-back'));
        expect(back, findsOneWidget);
        await _tap(t, back);

        expect(
          find.byType(RegisterPage),
          findsOneWidget,
          reason: find.text('LOGIN DESTINATION').evaluate().isEmpty
              ? 'lost form'
              : 'went to login',
        );
        expect(
          t.widget<TextField>(find.byType(TextField).first).controller!.text,
          email,
        );
      });
    }
  }
}
