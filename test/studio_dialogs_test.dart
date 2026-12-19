import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/router.dart';

import 'chat_review.dart' as fixture;
import 'public_account_review.dart' as accounts;

Future<void> _tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target.first);
  await t.tap(target.first);
  await t.pumpAndSettle();
}

void main() {
  accounts.setupAccounts();
  testWidgets('Unmatched query is distinct from an empty inbox', (t) async {
    await fixture.mountChats(t, Routes.chats, request: false);
    await t.enterText(find.byType(EditableText).first, 'Киностудия');
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
    expect(find.text('Ничего не найдено'), findsOneWidget);
    await _tap(t, find.text('Сбросить поиск'));
    expect(find.text('FORMA Studio'), findsOneWidget);
  });

  testWidgets('Requests, roles and return from a thread', (t) async {
    await fixture.mountChats(t, Routes.chats, dark: true);
    expect(find.text('Максим Власов'), findsNothing);
    await _tap(t, find.text('Запросы'));
    expect(find.text('Максим Власов'), findsOneWidget);
    expect(find.text('FORMA Studio'), findsNothing);
    await _tap(t, find.text('К диалогам'));
    await _tap(t, find.text('Как заказчик'));
    expect(find.text('Анна Орлова'), findsOneWidget);
    expect(find.text('FORMA Studio'), findsNothing);
    await _tap(t, find.text('Как модель'));
    expect(find.text('Анна Орлова'), findsNothing);
    await _tap(t, find.text('FORMA Studio'));
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Text && w.semanticsLabel == 'Бриф_Весенний_лукбук_январь.pdf',
      ),
      findsOneWidget,
    );
    await _tap(t, find.byTooltip('Назад'));
    expect(find.text('Запросы'), findsOneWidget);
  });

  testWidgets('Invitation and notification cancellation keeps data', (t) async {
    await fixture.mountChats(t, Routes.chats);
    await _tap(t, find.text('Приглашения'));
    await _tap(t, find.text('FORMA Studio'));
    expect(find.text('Нужна видеовизитка'), findsOneWidget);
    await _tap(t, find.text('Удалить'));
    expect(find.text('Удалить приглашение?'), findsOneWidget);
    await _tap(t, find.text('Отмена'));
    expect(find.text('Нужна видеовизитка'), findsOneWidget);
    await _tap(t, find.byIcon(Icons.arrow_back_rounded));
    await _tap(t, find.text('Назад'));
    await _tap(t, find.byTooltip('Уведомления'));
    await _tap(t, find.byTooltip('Очистить'));
    expect(find.text('Очистить уведомления?'), findsOneWidget);
    await _tap(t, find.text('Отмена'));
    expect(find.text('Новое сообщение'), findsOneWidget);
    await _tap(t, find.text('Назад'));
    expect(find.text('Запросы'), findsOneWidget);
  });

  testWidgets('File details at 320px with large text do not download', (
    t,
  ) async {
    await fixture.mountChats(
      t,
      '${Routes.chatPrefix}spring',
      width: 320,
      dark: true,
    );
    await _tap(
      t,
      find.byWidgetPredicate(
        (w) =>
            w is Text && w.semanticsLabel == 'Бриф_Весенний_лукбук_январь.pdf',
      ),
    );
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.text('Скопировать'), findsOneWidget);
    await _tap(t, find.byIcon(Icons.close_rounded));
    expect(find.byType(Dialog), findsNothing);
  });
}
