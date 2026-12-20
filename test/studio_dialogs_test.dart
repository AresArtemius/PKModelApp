import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/notifications/app_notifications.dart';
import 'package:modelapp/features/notifications/notifications_page.dart';
import 'package:modelapp/ui/brand/skeleton.dart';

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

  // CHAT-03: a message search the server did not answer looked like "nothing
  // found", or like a complete result when the chat list had matches.
  Future<void> search(WidgetTester t, String query) async {
    await t.enterText(find.byType(EditableText).first, query);
    await t.pump(const Duration(milliseconds: 500));
    await t.pumpAndSettle();
  }

  testWidgets('A failed message search is not "nothing found"', (t) async {
    var down = true;
    final asked = <String>[];
    await fixture.mountChats(
      t,
      Routes.chats,
      request: false,
      search: (query) async {
        asked.add(query);
        if (down) throw StateError('offline');
        return {'kira'};
      },
    );
    await search(t, 'Киностудия');
    expect(find.text('Поиск не завершён'), findsOneWidget);
    expect(find.text('Ничего не найдено'), findsNothing);
    expect(find.byKey(const ValueKey('chat-search-incomplete')), findsNothing);
    expect(find.text('Сбросить поиск'), findsOneWidget);

    down = false;
    await _tap(t, find.byKey(const ValueKey('chat-search-retry')));
    expect(asked, ['Киностудия', 'Киностудия']);
    expect(find.text('Поиск не завершён'), findsNothing);
    expect(find.text('Кира Власова'), findsOneWidget);
    expect(find.text('FORMA Studio'), findsNothing);
  });

  testWidgets('Matches from the list alone are marked as partial', (t) async {
    var down = true;
    await fixture.mountChats(
      t,
      Routes.chats,
      request: false,
      search: (query) async => down ? throw StateError('offline') : {'kira'},
    );
    final notice = find.byKey(const ValueKey('chat-search-incomplete'));
    await search(t, 'FORMA');
    expect(find.text('FORMA Studio'), findsOneWidget);
    expect(find.text('Кира Власова'), findsNothing);
    expect(notice, findsOneWidget);
    expect(find.text('Поиск не завершён'), findsNothing);

    down = false;
    await _tap(
      t,
      find.descendant(of: notice, matching: find.text('Повторить')),
    );
    expect(notice, findsNothing);
    expect(find.text('FORMA Studio'), findsOneWidget);
    expect(find.text('Кира Власова'), findsOneWidget);

    // A new query starts clean: the old failure is not carried over.
    down = true;
    await search(t, 'FORMA S');
    expect(notice, findsOneWidget);
    await search(t, '');
    expect(notice, findsNothing);
    expect(find.text('Анна Орлова'), findsOneWidget);
  });

  testWidgets('A search that found nothing is still "nothing found"', (
    t,
  ) async {
    await fixture.mountChats(
      t,
      Routes.chats,
      request: false,
      search: (query) async => {},
    );
    await search(t, 'Киностудия');
    expect(find.text('Ничего не найдено'), findsOneWidget);
    expect(find.text('Поиск не завершён'), findsNothing);
    expect(find.byKey(const ValueKey('chat-search-retry')), findsNothing);
  });

  testWidgets('A chat list that failed to load is asked again in place', (
    t,
  ) async {
    var down = true;
    await fixture.mountChats(t, Routes.chats, chatsDown: () => down);
    final retry = find.byKey(const ValueKey('chats-retry'));
    expect(retry, findsOneWidget);
    expect(find.text('Чатов нет'), findsNothing);
    expect(find.text('FORMA Studio'), findsNothing);

    down = false;
    await _tap(t, retry);
    expect(retry, findsNothing);
    expect(find.text('FORMA Studio'), findsOneWidget);
  });

  // CHAT-02: the row with the two counters holds any number, at any width.
  for (final width in [320, 390, 1440]) {
    testWidgets('Counters above 99 are capped and fit – $width', (t) async {
      await fixture.mountChats(t, Routes.chats, width: width, crowd: 120);
      for (final shortcut in ['Приглашения', 'Запросы']) {
        expect(
          find.descendant(
            of: find.widgetWithText(InkWell, shortcut),
            matching: find.text('99+'),
          ),
          findsOneWidget,
          reason: shortcut,
        );
      }
      expect(find.text('121'), findsNothing);
    });
  }

  // CHAT-01, CHAT-04: the frames of a slow answer, then what it brings. The
  // page says "nothing here" or "all read" only after an answer that says so.
  for (final (path, loaded, nothing, retry) in [
    (
      Routes.invitations,
      'FORMA Studio',
      'Приглашений нет',
      'invitations-retry',
    ),
    (
      Routes.notifications,
      'Новое сообщение',
      'Уведомлений нет',
      'notifications-retry',
    ),
  ]) {
    for (final outcome in ['data', 'nothing', 'failure']) {
      testWidgets('Slow $path: placeholders, then $outcome', (t) async {
        final gate = Completer<void>();
        var down = outcome == 'failure';
        await fixture.mountChats(
          t,
          path,
          gate: gate.future,
          none: outcome == 'nothing',
          down: () => down,
        );
        await t.pump(const Duration(milliseconds: 400));
        expect(find.byType(SkeletonList), findsWidgets);
        for (final early in [
          loaded,
          nothing,
          'Всё прочитано',
          'Повторить',
          'Неизвестная ошибка',
        ]) {
          expect(find.text(early), findsNothing, reason: early);
        }

        gate.complete();
        await t.pumpAndSettle();
        expect(find.byType(SkeletonList), findsNothing);
        expect(
          find.text(loaded),
          outcome == 'data' ? findsWidgets : findsNothing,
        );
        expect(
          find.text(nothing),
          outcome == 'nothing' ? findsOneWidget : findsNothing,
        );
        final again = find.byKey(ValueKey(retry));
        expect(again, outcome == 'failure' ? findsOneWidget : findsNothing);
        if (outcome != 'failure') return;

        // The failure carries no "empty" or "all read" caption and nothing
        // to clear; asking again brings the list.
        expect(find.text('Неизвестная ошибка'), findsOneWidget);
        expect(find.text('Всё прочитано'), findsNothing);
        expect(find.byTooltip('Очистить'), findsNothing);
        down = false;
        await _tap(t, again);
        expect(again, findsNothing);
        expect(find.text(loaded), findsWidgets);
      });
    }
  }

  // CHAT-04: a list that was loaded and then failed to refresh. What
  // belonged to the list goes with it, the way to clear it included.
  testWidgets('A failed refresh leaves no action for the hidden list', (
    t,
  ) async {
    var down = false;
    await fixture.mountChats(t, Routes.notifications, down: () => down);
    final retry = find.byKey(const ValueKey('notifications-retry'));
    expect(find.byTooltip('Очистить'), findsOneWidget);
    expect(find.text('Новое сообщение'), findsOneWidget);

    down = true;
    ProviderScope.containerOf(
      t.element(find.byType(NotificationsPage)),
    ).invalidate(appNotificationsProvider);
    await t.pumpAndSettle();
    expect(retry, findsOneWidget);
    expect(find.text('Новое сообщение'), findsNothing);
    expect(find.byTooltip('Очистить'), findsNothing);
    expect(find.text('Прочитать все'), findsNothing);

    down = false;
    await _tap(t, retry);
    expect(retry, findsNothing);
    expect(find.byTooltip('Очистить'), findsOneWidget);
    expect(find.text('Новое сообщение'), findsOneWidget);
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
