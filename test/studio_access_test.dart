import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/auth_providers.dart';
import 'package:modelapp/core/onboarding_provider.dart';
import 'package:modelapp/features/auth/auth_controller.dart';
import 'package:modelapp/features/auth/auth_required_page.dart';
import 'package:modelapp/features/auth/email_verification_page.dart';
import 'package:modelapp/features/auth/register_page.dart';
import 'package:modelapp/features/onboarding/role_onboarding_page.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/ui/brand/brand_theme.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _screen = ValueKey('access-preview');
const _address = 'casting.team@example.org';

Future<void> _open(
  WidgetTester tester,
  Widget page, {
  Size size = const Size(390, 844),
  ThemeMode mode = ThemeMode.dark,
  double scale = 1,
  String language = 'ru',
  List<Override> overrides = const [],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: StudioPalette.lightTheme,
        darkTheme: StudioPalette.darkTheme,
        themeMode: mode,
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        builder: (context, child) => RepaintBoundary(
          key: _screen,
          child: MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
        ),
        home: page,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final font = FontLoader(kBrandFontFamily);
    for (final style in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      font.addFont(rootBundle.load('assets/fonts/GolosText-$style.ttf'));
    }
    await font.load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  const folder = String.fromEnvironment('STUDIO_PREVIEWS');
  for (final theme in [ThemeMode.light, ThemeMode.dark]) {
    for (final (label, screen, size) in [
      ('roles', const RoleOnboardingPage(), const Size(390, 844)),
      ('roles', const RoleOnboardingPage(), const Size(768, 1024)),
      ('register', const RegisterPage(), const Size(390, 844)),
      ('register', const RegisterPage(), const Size(1440, 960)),
      (
        'email',
        const EmailVerificationPage(email: _address),
        const Size(390, 844),
      ),
      ('guest', const AuthRequiredPage(), const Size(390, 844)),
    ]) {
      final name = 'access-$label-${theme.name}-${size.width.toInt()}';
      testWidgets(name, (tester) async {
        await _open(tester, screen, size: size, mode: theme);
        if (folder.isEmpty) return;
        for (final element in find.byType(Image).evaluate()) {
          await tester.runAsync(
            () => precacheImage((element.widget as Image).image, element),
          );
        }
        await tester.pumpAndSettle();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(_screen),
        );
        final image = await boundary.toImage(
          pixelRatio: size.width > 500 ? 1 : 2,
        );
        try {
          await expectLater(
            image,
            matchesGoldenFile('$folder/Access-After/$name.png'),
          );
        } finally {
          image.dispose();
        }
      });
    }
  }
  for (final mode in [ThemeMode.light, ThemeMode.dark]) {
    testWidgets('Registration panel contrast in ${mode.name}', (tester) async {
      await _open(
        tester,
        const RegisterPage(),
        size: const Size(1440, 960),
        mode: mode,
      );
      final panel = find
          .ancestor(of: find.text('Кто вы'), matching: find.byType(ColoredBox))
          .first;
      final canvas = tester.widget<ColoredBox>(panel).color;
      expect(
        canvas,
        mode == ThemeMode.dark
            ? StudioPalette.night.canvas
            : StudioPalette.wine.canvas,
      );
      for (final label in [
        'Создать аккаунт',
        'Бесплатно.',
        'Кто вы',
        'Я принимаю',
        'Конфиденциальность',
        'Условия',
        'Безопасность детей',
        'Cookies',
        'Обработка данных',
        'Реквизиты',
        'Уже есть аккаунт?',
        'Войти',
      ]) {
        final found = find.textContaining(label, findRichText: true);
        final labels = found.evaluate().where(
          (e) =>
              e.widget is RichText &&
              e.findAncestorWidgetOfExactType<FilledButton>() == null,
        );
        expect(labels, isNotEmpty, reason: label);
        for (final node in labels) {
          final color = (node.widget as RichText).text.style!.color!;
          final a = Color.alphaBlend(color, canvas).computeLuminance() + .05;
          final b = canvas.computeLuminance() + .05;
          expect(
            a > b ? a / b : b / a,
            greaterThanOrEqualTo(4.5),
            reason: label,
          );
        }
      }
    });
    for (final language in ['ru', 'en']) {
      testWidgets(
        'Small registration, verification and roles: ${mode.name}/$language',
        (tester) async {
          Future<void> open(Widget page) => _open(
            tester,
            page,
            size: const Size(320, 568),
            scale: 1.5,
            language: language,
            mode: mode,
          );
          await open(const RegisterPage());
          final ru = language == 'ru';
          await tester.enterText(find.byType(TextField).at(1), 'short');
          await tester.pumpAndSettle();
          await _tap(tester, find.text(ru ? 'Заказчик' : 'Hiring'));
          await _tap(tester, find.byType(FilledButton));
          expect(
            find.textContaining(
              ru ? 'Примите документы' : 'Accept the documents',
            ),
            findsOneWidget,
          );
          await open(
            const EmailVerificationPage(
              email: 'very.long.address.for.registration@example.org',
            ),
          );
          await tester.ensureVisible(find.byType(OutlinedButton));
          await tester.pumpAndSettle();
          await open(const AuthRequiredPage());
          await open(const RoleOnboardingPage());
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
  testWidgets(
    'Role selection uses two columns on tablets and allows retry on failure',
    (tester) async {
      final service = _Roles();
      await _open(
        tester,
        const RoleOnboardingPage(),
        size: const Size(768, 1024),
        overrides: [
          currentUserProvider.overrideWithValue(_User()),
          accountOnboardingServiceProvider.overrideWithValue(service),
        ],
      );
      expect(
        tester.getTopLeft(find.text('Я модель')).dy,
        tester.getTopLeft(find.text('Я актер')).dy,
      );
      await tester.tap(find.text('Я модель'));
      await tester.pump();
      expect(service.chosen, OnboardingAccountType.model);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      service.response.completeError(StateError('offline'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Не удалось сохранить роль'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await _tap(tester, find.text('Я актер'));
      expect(service.chosen, OnboardingAccountType.actor);
    },
  );
  testWidgets('Phone country picker and resend at large text with keyboard', (
    tester,
  ) async {
    final auth = _Auth();
    await _open(
      tester,
      const RegisterPage(),
      size: const Size(320, 568),
      scale: 1.5,
      overrides: [authControllerProvider.overrideWithValue(auth)],
    );
    await _tap(tester, find.text('Телефон'));
    await _tap(tester, find.text('RU +7'));
    tester.view.viewInsets = const FakeViewPadding(bottom: 246);
    await tester.pumpAndSettle();
    final search = find.descendant(
      of: find.byType(Dialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(search, '+971');
    await tester.pumpAndSettle();
    await _tap(tester, find.textContaining('United Arab Emirates'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(find.text('AE +971'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '501234567');
    for (final i in [1, 2]) {
      await tester.enterText(find.byType(TextField).at(i), 'Pk!T3st-zF28');
    }
    await _tap(tester, find.byType(Checkbox));
    await _tap(tester, find.text('Отправить код'));
    expect(auth.sent, '+971501234567');
    expect(find.textContaining('Отправить ещё раз через'), findsOneWidget);
    await tester.pump(const Duration(seconds: 61));
    // The local cooldown uses wall time, not the widget test's virtual clock.
    SharedPreferences.setMockInitialValues({});
    auth.sent = null;
    await _tap(tester, find.text('Отправить ещё раз'));
    expect(auth.sent, '+971501234567');
    expect(find.text('Изменить номер'), findsOneWidget);
    await _tap(tester, find.text('Изменить номер'));
    expect(find.text('Отправить код'), findsOneWidget);
  });
}

Future<void> _tap(WidgetTester tester, Finder item) async {
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

class _Roles extends Fake implements AccountOnboardingService {
  final response = Completer<void>();
  OnboardingAccountType? chosen;
  @override
  Future<void> complete({
    required User user,
    required OnboardingAccountType accountType,
  }) {
    chosen = accountType;
    return response.future;
  }
}

class _User extends Fake implements User {}

class _Auth extends Fake implements AuthController {
  String? sent;
  @override
  Future<void> sendPhoneOtp({required String phone}) async {
    sent = phone;
  }
}
