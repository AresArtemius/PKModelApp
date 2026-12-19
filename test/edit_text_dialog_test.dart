import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/features/feed/edit_text_dialog.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';

/// The dialog used to edit a post or a comment. Closing it must not leave an
/// error behind: the text controller has to outlive the closing animation
/// (the same defect class as SET-07).
void main() {
  // Returned inside a list so that awaiting the helper never waits for the
  // dialog itself.
  Future<List<Future<String?>>> open(
    WidgetTester tester,
    String initial,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ru'),
        theme: StudioPalette.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: SizedBox.expand()),
      ),
    );
    final results = <Future<String?>>[
      showEditTextDialog(
        tester.element(find.byType(Scaffold)),
        title: 'Изменить',
        initial: initial,
      ),
    ];
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    return results;
  }

  testWidgets('Cancel returns nothing and leaves no error', (tester) async {
    final result = (await open(tester, 'Первый текст')).single;
    await tester.enterText(find.byType(TextField), 'Черновик');
    await tester.tap(find.text('Отмена'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    expect(await result, isNull);
  });

  testWidgets('Save returns the trimmed new text and leaves no error', (
    tester,
  ) async {
    final result = (await open(tester, 'Первый текст')).single;
    await tester.enterText(find.byType(TextField), '  Второй текст  ');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    expect(await result, 'Второй текст');
  });

  testWidgets('Unchanged text counts as no edit', (tester) async {
    final result = (await open(tester, 'Первый текст')).single;
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(await result, isNull);
  });
}
