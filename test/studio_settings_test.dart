import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/ui/brand/settings_page_v2.dart';

import 'public_account_review.dart' as accounts;
import 'settings_review.dart' as fixture;

void main() {
  accounts.setupAccounts();

  testWidgets(
    'Support: compose with keyboard at 150%, cancel without submission',
    (t) async {
      await fixture.mountSettings(t, Routes.support, width: 320, dark: true);
      await t.tap(find.text('Написать'));
      await t.pumpAndSettle();
      t.view.viewInsets = const FakeViewPadding(bottom: 270);
      await t.pumpAndSettle();
      final body = find.byType(TextField).last;
      await t.enterText(body, 'Нужна помощь с обложкой');
      await t.pumpAndSettle();
      expect(find.text('Отправить').hitTestable(), findsOneWidget);
      await t.tap(find.text('Отмена'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.text('Как заменить обложку анкеты?'), findsOneWidget);
    },
  );

  testWidgets('Cancelling request deletion keeps the thread', (t) async {
    await fixture.mountSettings(t, Routes.support);
    await t.tap(find.byTooltip('Удалить'));
    await t.pumpAndSettle();
    expect(find.text('Удалить обращение?'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(find.text('Как заменить обложку анкеты?'), findsOneWidget);
  });

  testWidgets(
    'Placement status follows selection, no mobile payment controls',
    (t) async {
      await fixture.mountSettings(t, Routes.billing, dark: true);
      Finder statusFor(String name) => find.descendant(
        of: find.byKey(ValueKey(name)),
        matching: find.byType(SettingsStatus),
      );
      const first = 'Анна Орлова';
      const second = 'Александра Кузнецова-Смирнова';
      expect(statusFor(first), findsOneWidget);
      expect(statusFor(second), findsNothing);
      await t.tap(find.text(second));
      await t.pumpAndSettle();
      expect(statusFor(first), findsNothing);
      expect(statusFor(second), findsOneWidget);
      expect(find.textContaining('₽'), findsNothing);
      expect(find.text('Перейти к оплате'), findsNothing);
    },
  );

  for (final verified in [false, true]) {
    testWidgets('Recovery UI requires a verified factor: $verified', (t) async {
      await fixture.mountSettings(
        t,
        Routes.accountMfa,
        width: 320,
        dark: true,
        verified: verified,
      );
      expect(
        find.text('Подключить Authenticator'),
        verified ? findsNothing : findsOneWidget,
      );
      expect(
        find.textContaining('Активных кодов: 4'),
        verified ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('Создать новые коды'),
        verified ? findsOneWidget : findsNothing,
      );
    });
  }

  for (final path in [
    Routes.accountDevices,
    Routes.billing,
    Routes.support,
    Routes.blockedUsers,
  ]) {
    testWidgets('Offline $path has a retry without exposing exceptions', (
      t,
    ) async {
      await fixture.mountSettings(t, path, offline: true);
      expect(find.textContaining('Bad state'), findsNothing);
      await t.tap(find.text('Повторить'));
      await t.pumpAndSettle();
      expect(find.text('Повторить'), findsOneWidget);
      expect(find.textContaining('offline'), findsNothing);
    });
  }
}
