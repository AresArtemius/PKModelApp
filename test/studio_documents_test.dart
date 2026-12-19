import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/legal/legal_documents.dart';
import 'package:modelapp/features/legal/legal_page_v2.dart';
import 'package:modelapp/features/support/support_page.dart';

import 'legal_review.dart' show openLegalReview;
import 'public_account_review.dart' show setupAccounts;
import 'settings_review.dart' show mountSettings;

Finder _key(String name) => find.byKey(ValueKey(name));

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
  await t.pumpAndSettle();
}

void main() {
  setupAccounts();

  for (final (kind, width, lang) in [
    for (final kind in [
      LegalDocumentKind.terms,
      LegalDocumentKind.processingNotice,
      LegalDocumentKind.cookies,
      LegalDocumentKind.childSafety,
    ]) ...[(kind, 320.0, 'ru'), (kind, 1440.0, 'en')],
  ]) {
    testWidgets('${kind.name} shows original sections one at a time: $lang', (
      t,
    ) async {
      final doc = legalDocumentByKind(kind);
      await openLegalReview(
        t,
        doc.route,
        width: width,
        lang: lang,
        dark: width == 320,
      );
      final ru = lang == 'ru';
      final sections = doc.sections(ru);
      final next = _key('terms-next');
      final prev = _key('terms-prev');
      final page = t.widget<LegalPageV2>(find.byType(LegalPageV2));
      expect(page.updated, doc.version);
      expect(page.sections.length, sections.length);
      void check(int i) {
        expect(
          find.text(
            ru
                ? '${i + 1} из ${sections.length}'
                : '${i + 1} of ${sections.length}',
          ),
          findsOneWidget,
        );
        for (final (j, section) in sections.indexed) {
          expect(
            find.text(section.body),
            j == i ? findsOneWidget : findsNothing,
          );
        }
        expect(find.text(doc.title(ru)).hitTestable(), findsOneWidget);
        expect(next.hitTestable(), findsOneWidget);
      }

      check(0);
      if (width == 320) await _tap(t, _key('legal-size'));
      if (kind == LegalDocumentKind.childSafety) {
        final shortcut = _key('child-safety-report');
        final title = ru
            ? 'Как сообщить о нарушении'
            : 'How to report a concern';
        final report = sections.indexWhere((s) => s.title == title);
        expect(report, isNonNegative);
        expect(
          find.descendant(of: shortcut, matching: find.text(title)),
          findsOneWidget,
        );
        expect(shortcut.hitTestable(), findsOneWidget);
        if (width == 320) await _tap(t, _key('legal-toc'));
        await _tap(t, shortcut);
        check(report);
        expect(shortcut, findsNothing);
        if (width == 320) expect(_key('legal-toc-entry-0'), findsNothing);
        expect(find.text('artem@president-kids.ru'), findsOneWidget);
        await _tap(t, prev);
        check(report - 1);
        expect(shortcut, findsOneWidget);
        for (var i = report - 1; i > 0; i--) {
          await _tap(t, prev);
        }
        check(0);
      }
      for (int i = 1; i < sections.length; i++) {
        await _tap(t, next);
        check(i);
        if (i == 3 && width == 320) {
          final start = t.getRect(next).topCenter - const Offset(0, 60);
          await t.dragFrom(start, const Offset(0, -320));
          await t.pumpAndSettle();
          expect(find.text(doc.title(ru)).hitTestable(), findsNothing);
          expect(next.hitTestable(), findsOneWidget);
        }
      }
      await _tap(t, prev);
      check(sections.length - 2);
      await _tap(t, next);
      await _tap(t, next);
      check(0);
    });
  }

  for (final (width, lang) in [(320.0, 'ru'), (1440.0, 'en')]) {
    testWidgets('Deletion guide preserves all five sections: $lang', (t) async {
      await openLegalReview(
        t,
        Routes.accountDeletion,
        width: width,
        lang: lang,
      );
      final page = t.widget<LegalPageV2>(find.byType(LegalPageV2));
      expect(page.sections, hasLength(5));
      expect(find.text(page.lead!), findsOneWidget);
      Finder body(int i) => _key('deletion-body-$i');
      Future<void> tapSection(int i) => _tap(t, _key('deletion-section-$i'));

      void check(int i) {
        final parts = t.widgetList<Widget>(
          find.descendant(
            of: body(i),
            matching: find.byWidgetPredicate(
              (w) => w is Text || w is SelectableText,
            ),
          ),
        );
        final text = parts
            .map((w) {
              if (w is Text) return w.data!;
              final item = w as SelectableText;
              return item.data ?? item.textSpan!.toPlainText();
            })
            .join(' ');
        // The layout replaces the original newlines with gaps between rows.
        expect(text, page.sections[i].body.replaceAll(RegExp(r'\n+'), ' '));
      }

      check(0);
      await _tap(t, _key('legal-size'));
      check(0);
      await tapSection(1);
      expect(body(0), findsNothing);
      check(1);
      for (var i = 2; i < page.sections.length; i++) {
        await tapSection(i);
        check(i);
      }
      await tapSection(3);
      expect(body(3), findsNothing);
      await tapSection(0);
      expect(body(1), findsNothing);
      for (final i in [0, 2, 4]) {
        check(i);
      }
      await _tap(t, _key('legal-back'));
      expect(find.text('LOGIN DESTINATION'), findsOneWidget);
    });
  }

  testWidgets('Account hub keeps export, deletion guide and support separate', (
    t,
  ) async {
    await mountSettings(t, Routes.dataPrivacy);
    final back = find.byIcon(Icons.arrow_back_rounded);
    expect(find.text('Данные и документы'), findsOneWidget);
    expect(find.text('Скопировать JSON'), findsNothing);
    await _tap(t, _key('open-export'));
    expect(find.text('Скопировать JSON'), findsOneWidget);
    await _tap(t, back);
    await _tap(t, _key('document:${Routes.accountDeletion}'));
    expect(
      t.widget<LegalPageV2>(find.byType(LegalPageV2)).currentRoute,
      Routes.accountDeletion,
    );
    await _tap(t, find.text('Помощь и поддержка'));
    expect(find.byType(SupportPage), findsOneWidget);
    await _tap(t, back);
    expect(_key('open-export'), findsOneWidget);
  });

  testWidgets('Inline contents, text size and system back at 150%', (t) async {
    await mountSettings(t, Routes.dataPrivacy, width: 320, dark: true);
    await _tap(t, _key('document:${Routes.privacyPolicy}'));
    expect(_key('terms-next'), findsNothing);
    final reader = find.byType(LegalPageV2);
    final first = t.widget<LegalPageV2>(reader);
    final last = first.sections.last;
    final entry = find.byWidgetPredicate(
      (w) => w is Text && w.data == last.title,
    );
    expect(entry, findsNothing);
    await _tap(t, _key('legal-toc'));
    await _tap(t, entry);
    expect(entry, findsNothing);
    expect(find.text(last.title).hitTestable(), findsOneWidget);
    double bodySize() => t
        .widget<SelectableText>(
          find.byWidgetPredicate(
            (w) =>
                w is SelectableText &&
                w.data == t.widget<LegalPageV2>(reader).sections.first.body,
          ),
        )
        .style!
        .fontSize!;
    final normal = bodySize();
    await _tap(t, _key('legal-size'));
    expect(bodySize(), greaterThan(normal));
    await _tap(t, _key('document:${Routes.termsOfService}'));
    expect(bodySize(), greaterThan(normal));
    await _tap(t, _key('legal-size'));
    expect(bodySize(), normal);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(_key('open-export'), findsOneWidget);
  });

  testWidgets('Desktop sidebar switches document without hiding the caller', (
    t,
  ) async {
    await mountSettings(t, Routes.dataPrivacy, width: 1440, lang: 'en');
    await _tap(t, _key('document:${Routes.privacyPolicy}'));
    expect(_key('legal-toc'), findsNothing);
    await _tap(t, _key('document:${Routes.childSafety}'));
    expect(
      t.widget<LegalPageV2>(find.byType(LegalPageV2)).currentRoute,
      Routes.childSafety,
    );
    await _tap(t, _key('legal-back'));
    expect(find.text('Data and documents'), findsOneWidget);
    await _tap(t, _key('document:${Routes.privacyPolicy}'));
    await _tap(t, _key('open-export'));
    expect(find.text('Copy JSON'), findsOneWidget);
    await _tap(t, find.byIcon(Icons.arrow_back_rounded));
    expect(find.text('Data and documents'), findsOneWidget);
  });

  for (final width in [390.0, 1440.0]) {
    testWidgets('Registration survives a chain of documents at $width', (
      t,
    ) async {
      await openLegalReview(t, Routes.register, width: width);
      final input = find.byType(TextField).first;
      const email = 'probe@example.invalid';
      await t.enterText(input, email);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
      await _tap(t, find.byType(Checkbox));
      expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
      await _tap(t, find.text('Конфиденциальность').first);
      await _tap(t, _key('document:${Routes.termsOfService}'));
      await _tap(t, _key('terms-next'));
      await _tap(t, _key('terms-documents'));
      await _tap(t, _key('document:${Routes.processingNotice}'));
      expect(find.text('1 из 6'), findsOneWidget);
      await _tap(t, _key('terms-next'));
      expect(find.text('2 из 6'), findsOneWidget);
      await _tap(t, _key('terms-documents'));
      await _tap(t, _key('document:${Routes.cookiePolicy}'));
      expect(find.text('1 из 4'), findsOneWidget);
      await _tap(t, _key('terms-next'));
      expect(find.text('2 из 4'), findsOneWidget);
      await _tap(t, _key('terms-documents'));
      await _tap(t, _key('document:${Routes.childSafety}'));
      await _tap(t, _key('child-safety-report'));
      expect(find.text('4 из 7'), findsOneWidget);
      expect(_key('open-export'), findsNothing);
      await _tap(t, find.text('К регистрации'));
      expect(t.widget<TextField>(input).controller!.text, email);
      expect(t.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);
    });
  }
}
