import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/auth/auth_required_page.dart';
import 'package:modelapp/features/chat/chat_providers.dart';
import 'package:modelapp/features/safety/safety_service.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'public_account_review.dart';
import 'release_ui_test.dart' show FakeChatService;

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

  // ACC-05: a guest who pressed «Подписаться» was sent to sign in with no
  // way back to the account. The address now travels with them; nothing is
  // followed on their behalf.
  testWidgets('Guest who wants to follow returns to the same account', (
    tester,
  ) async {
    final seen = <String>[];
    final r = await showAccount(tester, viewer: null);
    final inner = handle;
    handle = (req) {
      seen.add(req.url.pathSegments.last);
      return inner(req);
    };
    await tester.tap(find.text('Подписаться'));
    await tester.pumpAndSettle();
    final uri = r.routeInformationProvider.value.uri;
    expect(uri.path, Routes.authRequired);
    expect(uri.queryParameters['next'], '/@kira');
    expect(seen, isEmpty, reason: 'Nothing is sent for a guest.');
  });

  testWidgets('The sign-in prompt passes the way back to sign-in only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final router = GoRouter(
      initialLocation: Routes.authRequiredReturning('/@kira'),
      routes: [
        GoRoute(
          path: Routes.authRequired,
          builder: (_, state) =>
              AuthRequiredPage(next: state.uri.queryParameters['next'] ?? ''),
        ),
        for (final route in [Routes.login, Routes.register])
          GoRoute(path: route, builder: (_, _) => Text(route)),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('ru'),
          theme: StudioPalette.lightTheme,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await tester.pumpAndSettle();
    Uri where() => router.routeInformationProvider.value.uri;

    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(where().path, Routes.login);
    expect(where().queryParameters['next'], '/@kira');

    router.go(Routes.authRequiredReturning('/@kira'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Создать аккаунт'));
    await tester.pumpAndSettle();
    expect(where().path, Routes.register);
    expect(
      where().queryParameters.containsKey('next'),
      isFalse,
      reason: 'A new registration keeps its own steps.',
    );

    router.go(Routes.authRequiredReturning('//outside.example.invalid'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Войти'));
    await tester.pumpAndSettle();
    expect(where().path, Routes.login);
    expect(
      where().queryParameters.containsKey('next'),
      isFalse,
      reason: 'Only a path inside the app is passed on.',
    );
  });

  // ACC-07: a failed request looked like a missing account when opened by id
  // and printed the server's reply when opened by tag. A failure now says
  // so in plain words and can be tried again; a missing account stays a
  // missing account.
  for (final byId in [false, true]) {
    final request = byId
        ? 'get_public_account_profile_by_id'
        : 'get_public_account_profile';
    testWidgets('A failed load is not a missing account – '
        '${byId ? 'by id' : 'by tag'}', (tester) async {
      var down = true;
      await showAccount(
        tester,
        byId: byId,
        errorOn: request,
        broken: () => down,
        account: {'full_name': 'Кира Власова'},
      );
      expect(find.text('Не удалось открыть'), findsOneWidget);
      expect(find.text('Аккаунт не найден'), findsNothing);
      for (final internal in ['demo failure', 'TEST', 'Exception']) {
        expect(find.textContaining(internal), findsNothing, reason: internal);
      }
      down = false;
      await tester.tap(find.text('Повторить'));
      await tester.pumpAndSettle();
      expect(find.text('Кира Власова'), findsOneWidget);
      expect(find.text('Не удалось открыть'), findsNothing);
    });
  }

  testWidgets('An id that is not an id is a missing account', (tester) async {
    await showAccount(
      tester,
      byId: true,
      errorOn: 'get_public_account_profile_by_id',
      errorCode: '22P02',
    );
    expect(find.text('Аккаунт не найден'), findsOneWidget);
    expect(find.text('Не удалось открыть'), findsNothing);
    expect(find.textContaining('@tag'), findsNothing);
  });

  testWidgets('A missing account opened by tag is not called a failure', (
    tester,
  ) async {
    await showAccount(tester, empty: true);
    expect(find.text('Аккаунт не найден'), findsOneWidget);
    expect(find.text('Повторить'), findsNothing);
  });

  // SET-04 on this page: «Написать» showed the server's or the network's
  // own error text when the chat could not be opened.
  for (final (name, error, shown) in <(String, Object, String)>[
    (
      'the server refuses',
      const PostgrestException(
        message: 'new row violates row-level security policy',
        code: '23514',
      ),
      'Не удалось открыть чат. Попробуйте ещё раз.',
    ),
    (
      'the account has blocked the viewer',
      const PostgrestException(message: 'blocked', code: '42501'),
      'Этому аккаунту нельзя написать.',
    ),
    (
      'there is no network',
      StateError("ClientException: Failed host lookup: 'example.invalid'"),
      'Не удалось открыть чат. Проверьте соединение и попробуйте ещё раз.',
    ),
  ]) {
    testWidgets('«Написать» fails in plain words when $name', (tester) async {
      await showAccount(
        tester,
        extra: [chatServiceProvider.overrideWithValue(_NoChat(error))],
      );
      await tester.tap(find.text('Написать').first);
      await tester.pumpAndSettle();
      expect(find.text(shown), findsOneWidget);
      for (final raw in ['security policy', 'ClientException', 'Bad state']) {
        expect(find.textContaining(raw), findsNothing, reason: raw);
      }
    });
  }

  // ACC-10: «Пожаловаться на аккаунт» was filed on the account's latest
  // profile, and an account without profiles could not be reported at all.
  // The report is about the account now, with or without profiles.
  Future<void> sendReport(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Ещё'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Пожаловаться'));
    await tester.pumpAndSettle();
    expect(find.text('Пожаловаться на аккаунт'), findsOneWidget);
    await tester.tap(find.text('Спам или реклама'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'рассылает рекламу');
    await tester.tap(find.text('Отправить'));
    await tester.pumpAndSettle();
  }

  for (final profiles in [0, 2]) {
    testWidgets('A report is filed on the account itself – '
        '$profiles profiles', (tester) async {
      final reports = _Reports(sb);
      await showAccount(
        tester,
        profiles: profiles,
        extra: [safetyServiceProvider.overrideWithValue(reports)],
      );
      await sendReport(tester);
      expect(reports.accounts, [('owner', 'spam', 'рассылает рекламу')]);
      expect(reports.profiles, isEmpty);
      expect(find.text('Жалоба отправлена'), findsOneWidget);
    });
  }

  testWidgets('A server without account reports gets it on a profile', (
    tester,
  ) async {
    final reports = _Reports(sb, known: false);
    await showAccount(
      tester,
      extra: [safetyServiceProvider.overrideWithValue(reports)],
    );
    await sendReport(tester);
    expect(reports.accounts, isEmpty);
    expect(reports.profiles, [('model0', 'spam', 'рассылает рекламу')]);
    expect(find.text('Жалоба отправлена'), findsOneWidget);
  });

  testWidgets('…and with no profile either the failure is said aloud', (
    tester,
  ) async {
    final reports = _Reports(sb, known: false);
    await showAccount(
      tester,
      profiles: 0,
      extra: [safetyServiceProvider.overrideWithValue(reports)],
    );
    await sendReport(tester);
    expect(reports.profiles, isEmpty);
    expect(find.text('Не удалось отправить'), findsOneWidget);
    expect(find.text('Жалоба отправлена'), findsNothing);
  });

  // ACC-09: an account showed its twelve newest profiles and no way to the
  // rest. The rest is loaded on request, page by page; the number on the tab
  // appears only when it is the whole number.
  testWidgets('More than twelve profiles: the rest is shown on request', (
    tester,
  ) async {
    await showAccount(tester, profiles: 30);
    final more = find.byKey(const ValueKey('account-profiles-more'));
    expect(find.text('Анкета 12'), findsNothing);
    expect(find.textContaining('30', findRichText: true), findsNothing);
    for (final last in ['Анкета 23', 'Анкета 29']) {
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text(last), findsOneWidget);
    }
    expect(find.text('Анкета 12'), findsOneWidget);
    expect(more, findsNothing, reason: 'Everything is loaded.');
    expect(
      find.textContaining('Анкеты  30', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('Exactly twelve profiles: one request more ends the list', (
    tester,
  ) async {
    await showAccount(tester, profiles: 12);
    final more = find.byKey(const ValueKey('account-profiles-more'));
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(more, findsNothing);
    expect(
      find.textContaining('Анкеты  12', findRichText: true),
      findsOneWidget,
    );
  });

  // ACC-08: a block that failed to load could not be asked again, and the
  // profiles block vanished as if the account had none.
  for (final (request, tab, retry, message, loaded) in [
    (
      'catalog_profiles',
      'profiles',
      'account-profiles-retry',
      'Не удалось загрузить анкеты',
      'Марк Белов',
    ),
    (
      'get_feed',
      'posts',
      'author-posts-retry',
      'Не удалось загрузить посты',
      'Новая съёмка для FORMA.',
    ),
  ]) {
    testWidgets('Only the failed block is asked again – $tab', (tester) async {
      var down = true;
      await showAccount(
        tester,
        errorOn: request,
        broken: () => down,
        hasPost: true,
      );
      await openTab(tester, tab);
      expect(find.text(message), findsOneWidget);
      expect(find.text('Кира Власова'), findsOneWidget);

      final seen = <String>{};
      final inner = handle;
      handle = (req) {
        seen.add(req.url.pathSegments.last);
        return inner(req);
      };
      down = false;
      await tester.tap(find.byKey(ValueKey(retry)));
      await tester.pumpAndSettle();
      expect(find.text(loaded), findsOneWidget);
      expect(find.text(message), findsNothing);
      expect(seen, contains(request));
      expect(
        seen.intersection({
          'get_public_account_profile',
          if (request != 'catalog_profiles') 'catalog_profiles',
          if (request != 'get_feed') 'get_feed',
        }),
        isEmpty,
        reason: 'The blocks that had loaded are not asked again.',
      );
    });
  }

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

/// Records what would be sent; [known] false stands for a server that has
/// no reports on accounts yet.
class _Reports extends SafetyService {
  _Reports(super.sb, {this.known = true});

  final bool known;
  final accounts = <(String, String, String)>[];
  final profiles = <(String, String, String)>[];

  @override
  Future<bool?> reportAccount({
    required String userId,
    required String reason,
    String comment = '',
  }) async {
    if (!known) return null;
    accounts.add((userId, reason, comment));
    return true;
  }

  @override
  Future<bool> reportProfile({
    required String profileId,
    required String reason,
    String comment = '',
  }) async {
    profiles.add((profileId, reason, comment));
    return true;
  }
}

/// A chat service whose direct chat cannot be opened.
class _NoChat extends FakeChatService {
  _NoChat(this.error);

  final Object error;

  @override
  Future<String> ensureDirectChat(String otherUserId) async => throw error;
}
