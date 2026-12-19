import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/account_profile_service.dart';
import 'package:modelapp/core/auth_providers.dart';
import 'package:modelapp/core/router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show User;

import 'feed_review.dart' show mountFeed;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _profile = AccountOwnerProfile(
  fullName: 'Кира Власова',
  companyName: 'FORMA',
  position: 'Скаут и букер',
  email: 'kira@example.com',
  phone: '',
  accountTag: 'kira',
  accountTagVisibility: AccountTagVisibility.public,
  avatarUrl: 'https://example.invalid/portrait-0',
  city: 'Москва',
  country: 'Россия',
  website: '',
  socialUrl: '',
  bio: '',
);

class _Store extends Fake implements AccountProfileService {
  AccountOwnerProfile? saved;

  @override
  Future<void> saveOwnerProfile(User user, AccountOwnerProfile profile) async {
    saved = profile;
  }
}

Future<void> _mount(
  WidgetTester t, {
  double width = 390,
  bool dark = false,
  String lang = 'ru',
  double scale = 1,
  _Store? store,
  FutureOr<AccountOwnerProfile> Function()? load,
}) => mountFeed(
  t,
  width: width,
  dark: dark,
  lang: lang,
  scale: scale,
  path: Routes.accountProfile,
  settle: load == null,
  shellRoutes: appRoutes
      .whereType<ShellRoute>()
      .single
      .routes
      .whereType<GoRoute>()
      .where((r) => r.path == Routes.accountProfile)
      .toList(),
  accountOverride: currentUserProvider.overrideWithValue(
    const User(
      id: 'viewer',
      appMetadata: {},
      userMetadata: {},
      aud: 'authenticated',
      createdAt: '2026-01-01',
      email: 'kira@example.com',
      emailConfirmedAt: '2026-01-01',
    ),
  ),
  extra: [
    accountOwnerProfileProvider.overrideWith(
      (_) => load == null ? _profile : load(),
    ),
    accountProfileServiceProvider.overrideWithValue(store ?? _Store()),
  ],
);

Future<void> _capture(WidgetTester t, String name) async {
  if (_dir.isEmpty) return;
  final screen = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('feed-review')),
  );
  final image = await screen.toImage(
    pixelRatio: t.view.physicalSize.width > 700 ? 1 : 2,
  );
  try {
    await expectLater(image, matchesGoldenFile('$_dir/$name.png'));
  } finally {
    image.dispose();
  }
}

Finder _field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);

Future<void> _tap(WidgetTester t, String label) async {
  final target = find.text(label).first;
  if (target.hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(t.element(target), alignment: .35);
  }
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  fixture.setupAccounts();
  for (final (width, dark, lang) in [
    (390, false, 'ru'),
    (390, true, 'ru'),
    (320, true, 'ru'),
    (320, false, 'en'),
    (768, false, 'en'),
    (1440, true, 'ru'),
  ]) {
    final name = '${width}px-$lang-${dark ? 'dark' : 'light'}';
    testWidgets('Owner cover and sections $name', (t) async {
      await _mount(
        t,
        width: width.toDouble(),
        dark: dark,
        lang: lang,
        scale: width == 320 ? 1.5 : 1,
      );
      expect(find.text('@kira'), findsOneWidget);
      expect(find.text('Скаут и букер · FORMA'), findsOneWidget);
      expect(
        find.byTooltip(lang == 'ru' ? 'Выбрать фото' : 'Choose photo'),
        findsOneWidget,
      );
      await _capture(t, 'basics-$name');
      await _tap(t, lang == 'ru' ? 'Тэг аккаунта' : 'Account tag');
      await _tap(t, lang == 'ru' ? 'Собеседникам' : 'Chats');
      expect(
        find.textContaining(lang == 'ru' ? 'ваших диалогов' : 'your chats'),
        findsOneWidget,
      );
      await _capture(t, 'tag-$name');
      await _tap(t, lang == 'ru' ? 'Вход' : 'Sign-in');
      expect(find.textContaining('kira@example.com'), findsWidgets);
      expect(
        find.text(
          lang == 'ru' ? 'Двухфакторная защита' : 'Two-factor authentication',
        ),
        findsOneWidget,
      );
      await _capture(t, 'login-$name');
      await t.ensureVisible(
        find.text(lang == 'ru' ? 'Устройства и входы' : 'Devices & logins'),
      );
      await t.pumpAndSettle();
      expect(
        find.text(lang == 'ru' ? 'Сохранить' : 'Save').hitTestable(),
        findsOneWidget,
      );
    });
  }

  testWidgets(
    'Owner without portrait: initials, narrow screen, keyboard and back',
    (t) async {
      final store = _Store();
      await _mount(
        t,
        width: 320,
        dark: true,
        scale: 1.5,
        store: store,
        load: AccountOwnerProfile.empty,
      );
      await t.pumpAndSettle();
      await t.enterText(_field('Имя / ФИО'), 'Кира Власова');
      await t.pumpAndSettle();
      expect(find.text('КВ'), findsOneWidget);
      t.view.viewInsets = const FakeViewPadding(bottom: 270);
      await t.enterText(
        _field('Должность'),
        'Координатор международных проектов',
      );
      await t.pumpAndSettle();
      expect(find.text('Сохранить').hitTestable(), findsOneWidget);
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await _tap(t, 'Отмена');
      expect(find.text('My account fixture'), findsOneWidget);
      expect(store.saved, isNull);
    },
  );

  testWidgets(
    'Owner sign-in: phone country menu, password dialog and security actions',
    (t) async {
      await _mount(t, width: 320, dark: true, scale: 1.5);
      await _tap(t, 'Вход');
      await _tap(t, 'RU +7');
      await t.tap(find.text('US +1').last);
      await t.pumpAndSettle();
      await t.enterText(_field('Телефон'), '123-45');
      await t.pumpAndSettle();
      expect(t.widget<TextField>(_field('Телефон')).controller!.text, '12345');
      await _tap(t, 'Сменить пароль');
      expect(find.byType(AlertDialog), findsOneWidget);
      t.view.viewInsets = const FakeViewPadding(bottom: 240);
      await t.pumpAndSettle();
      await _capture(t, 'dialog-320px-ru-dark');
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    },
  );

  // SET-08: uploading a photo or linking a contact wrote the whole form, so
  // text typed on other tabs was stored even when the user then cancelled.
  test('SET-08 a side save leaves unsaved text out', () {
    final draft = _profile.copyWith(
      fullName: 'Черновик',
      companyName: 'Draft',
      accountTag: 'draft',
      accountTagVisibility: AccountTagVisibility.hidden,
      bio: 'Не сохранено',
      avatarUrl: 'https://example.invalid/new-portrait',
      phone: '+70000000000',
    );
    final saved = ownerProfileSideSave(_profile, draft);
    expect(
      [saved.fullName, saved.companyName, saved.accountTag, saved.bio],
      [_profile.fullName, _profile.companyName, _profile.accountTag, ''],
    );
    expect(saved.accountTagVisibility, AccountTagVisibility.public);
    expect(
      [saved.avatarUrl, saved.phone, saved.email],
      ['https://example.invalid/new-portrait', '+70000000000', _profile.email],
    );
    expect(ownerProfileSideSave(null, draft), same(draft));
  });

  // SET-07: the password dialog used to dispose its controller as soon as
  // showDialog returned, while the closing animation still rebuilt the field.
  // Formerly an opt-in reproduction behind OWNER_PASSWORD_REVIEW.
  testWidgets('SET-07 closing password dialog', (t) async {
    await _mount(t, width: 320, dark: true, scale: 1.5);
    await _tap(t, 'Вход');
    final cancel = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Отмена'),
    );
    // Cancel, then open again: the second dialog gets a fresh controller.
    for (final typed in ['', 'Qw7!example']) {
      await _tap(t, 'Сменить пароль');
      t.view.viewInsets = const FakeViewPadding(bottom: 240);
      await t.pumpAndSettle();
      if (typed.isNotEmpty) {
        await t.enterText(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          ),
          typed,
        );
        await t.pumpAndSettle();
      }
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      await t.tap(cancel);
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    }
  });

  testWidgets(
    'Owner drafts survive tab changes; only confirmed contacts are saved',
    (t) async {
      final store = _Store();
      await _mount(t, store: store);
      await t.enterText(_field('Имя / ФИО'), 'Мария Тестова');
      await t.enterText(_field('Компания / агентство'), 'Linea');
      await t.pumpAndSettle();
      expect(find.text('Скаут и букер · Linea'), findsOneWidget);
      await _tap(t, 'Тэг аккаунта');
      await t.enterText(_field('Тэг аккаунта'), 'maria');
      await _tap(t, 'Никому');
      await _tap(t, 'Вход');
      await t.enterText(_field('Email'), 'draft@example.com');
      await _tap(t, 'Основное');
      expect(
        t.widget<TextField>(_field('Имя / ФИО')).controller!.text,
        'Мария Тестова',
      );
      expect(find.text('@maria'), findsOneWidget);
      await _tap(t, 'Вход');
      expect(
        t.widget<TextField>(_field('Email')).controller!.text,
        'draft@example.com',
      );
      await _tap(t, 'Тэг аккаунта');
      expect(find.textContaining('не показывается другим'), findsOneWidget);
      expect(store.saved, isNull);
      await _tap(t, 'Сохранить');
      expect(store.saved!.fullName, 'Мария Тестова');
      expect(store.saved!.companyName, 'Linea');
      expect(store.saved!.accountTag, 'maria');
      expect(store.saved!.accountTagVisibility, AccountTagVisibility.hidden);
      expect(store.saved!.email, _profile.email);
      expect(find.text('My account fixture'), findsOneWidget);
    },
  );

  testWidgets(
    'Owner loading and offline states cannot save; retry loads data',
    (t) async {
      final response = Completer<AccountOwnerProfile>();
      var attempts = 0;
      await _mount(t, load: () => attempts++ == 0 ? response.future : _profile);
      FilledButton save() => t.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Сохранить'),
      );
      expect(save().onPressed, isNull);
      response.completeError(StateError('probe-offline'));
      await t.pumpAndSettle();
      expect(find.textContaining('probe-offline'), findsNothing);
      expect(save().onPressed, isNull);
      await _tap(t, 'Повторить');
      expect(find.text('@kira'), findsOneWidget);
      expect(save().onPressed, isNotNull);
    },
  );
}
