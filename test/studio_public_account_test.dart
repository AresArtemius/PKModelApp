import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'public_account_review.dart';

void main() {
  setupAccounts();

  for (final mode in Brightness.values) {
    testWidgets('Cover, public links and post contrast – $mode', (
      tester,
    ) async {
      await showAccount(tester, brightness: mode, hasPost: true);
      final palette = mode == Brightness.dark
          ? StudioPalette.night
          : StudioPalette.wine;
      final canvas = tester
          .widget<Scaffold>(find.byType(Scaffold))
          .backgroundColor!;
      expect(canvas, palette.canvas);
      expect(find.text('Марк Белов'), findsOneWidget);
      expect(
        find.textContaining('Анкеты  2', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Войти'), findsNothing);
      expect(find.byTooltip('Ещё'), findsOneWidget);
      final button = tester.getSize(find.text('Подписаться'));
      expect(button.height, lessThan(30));
      await openTab(tester, 'about');
      expect(find.text('Telegram'), findsOneWidget);
      expect(find.text('VK'), findsOneWidget);
      expect(find.text('Сайт'), findsOneWidget);
      expect(find.text('Марк Белов'), findsNothing);
      await openTab(tester, 'posts');
      final post = find.text('Новая съёмка для FORMA.');
      expect(post, findsOneWidget);
      final a = canvas.computeLuminance() + .05;
      final b =
          tester.widget<Text>(post).style!.color!.computeLuminance() + .05;
      expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5));
      await tester.tap(find.byTooltip('Комментарии'));
      await tester.pumpAndSettle();
      expect(find.text('Комментариев пока нет'), findsOneWidget);
      await openTab(tester, 'profiles');
      await tester.tap(find.text('Марк Белов'));
      await tester.pumpAndSettle();
      expect(find.text('${Routes.publicModelPrefix}model0'), findsOneWidget);
    });
  }

  testWidgets('Own cover has one action, no chat or report', (tester) async {
    await showAccount(tester, viewer: 'owner', account: {'avatar_url': ''});
    expect(find.text('КВ'), findsOneWidget);
    expect(find.text('Подписаться'), findsNothing);
    expect(find.text('Написать'), findsNothing);
    expect(find.byTooltip('Ещё'), findsNothing);
    await tester.tap(find.text('Мой аккаунт'));
    await tester.pumpAndSettle();
    expect(find.text(Routes.me), findsOneWidget);
  });
  testWidgets('Guest returns to the same account after login', (tester) async {
    final r = await showAccount(tester, viewer: null);
    expect(find.byTooltip('Ещё'), findsNothing);
    expect(find.text('Войти'), findsOneWidget);
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(
      r.routeInformationProvider.value.uri.queryParameters['next'],
      '/@kira',
    );
  });

  testWidgets('Small phone: post counters and casting content fit at 150%', (
    tester,
  ) async {
    await showAccount(
      tester,
      width: 320,
      scale: 1.5,
      brightness: Brightness.dark,
      hasPost: true,
      postData: {
        'kind': 'casting',
        'casting_title': 'Весенний лукбук',
        'like_count': 125,
        'comment_count': 17,
        'repost_count': 12,
      },
    );
    await openTab(tester, 'posts');
    expect(find.text('Весенний лукбук'), findsOneWidget);
    expect(find.text('125'), findsOneWidget);
  });

  testWidgets('No visible tag, profile or bio: only posts', (tester) async {
    await showAccount(tester, byId: true, profiles: 0);
    expect(find.text('Аккаунт'), findsOneWidget);
    expect(find.textContaining('@'), findsNothing);
    expect(find.text('Постов пока нет'), findsOneWidget);
    expect(find.byKey(const ValueKey('account-tab-profiles')), findsNothing);
    expect(find.byKey(const ValueKey('account-tab-about')), findsNothing);
  });
  for (final (width, lang) in [
    (320, 'ru'),
    (320, 'en'),
    (390, 'ru'),
    (768, 'ru'),
    (900, 'en'),
    (1440, 'ru'),
  ]) {
    testWidgets('Long names and 150%: $width $lang', (tester) async {
      await showAccount(
        tester,
        width: width.toDouble(),
        scale: 1.5,
        lang: lang,
        hasPost: true,
        profiles: 12,
        following: true,
        account: {
          'full_name': 'Александра Волкова-Александровская',
          'account_position': '',
        },
      );
      expect(
        find.textContaining(lang == 'ru' ? 'Скаут / букер' : 'Scout / booker'),
        findsOneWidget,
      );
      expect(
        find.text(lang == 'ru' ? 'Вы подписаны' : 'Following'),
        findsOneWidget,
      );
      expect(find.textContaining('12', findRichText: true), findsNothing);
      await openTab(tester, 'posts');
      expect(find.text('Новая съёмка для FORMA.'), findsOneWidget);
      await openTab(tester, 'about');
      expect(find.text('Telegram'), findsOneWidget);
    });
  }
}
