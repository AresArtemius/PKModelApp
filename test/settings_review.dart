// Run explicitly as an offline UI audit; see docs/issues_1_2_0.md.
// No billing, authentication changes, exports, ticket submissions or unblocks.
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:modelapp/core/mfa_recovery_code_service.dart';
import 'package:modelapp/core/roles_provider.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/core/user_security_audit_service.dart';
import 'package:modelapp/features/billing/billing_page.dart';
import 'package:modelapp/features/legal/account_deletion_page.dart';
import 'package:modelapp/features/legal/legal_document_page.dart';
import 'package:modelapp/features/legal/legal_documents.dart';
import 'package:modelapp/features/profile/account_devices_page.dart';
import 'package:modelapp/features/profile/account_mfa_page.dart';
import 'package:modelapp/features/profile/data_privacy_page.dart';
import 'package:modelapp/features/profile/my_profile_controller.dart';
import 'package:modelapp/features/profile/profile_model.dart';
import 'package:modelapp/features/safety/blocked_users_page.dart';
import 'package:modelapp/features/safety/safety_service.dart';
import 'package:modelapp/features/support/support_page.dart';
import 'package:modelapp/features/support/support_unread_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show Factor, FactorType, FactorStatus;
import 'analytics_review.dart' show pumpAnalytics;
import 'feed_review.dart' show mountFeed;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _folder = String.fromEnvironment(
  'SETTINGS_FOLDER',
  defaultValue: 'Settings-Before',
);

class _Profiles extends StateNotifier<AsyncValue<List<MyProfileState>>>
    implements MyProfileController {
  _Profiles(bool empty, {bool loading = false, bool offline = false})
    : super(
        loading
            ? const AsyncLoading()
            : offline
            ? AsyncError(StateError('offline'), StackTrace.empty)
            : AsyncData([
                if (!empty)
                  for (final name in [
                    'Анна Орлова',
                    'Александра Кузнецова-Смирнова',
                  ])
                    MyProfileState.blank(userId: 'viewer').copyWith(
                      id: name,
                      fullName: name,
                      status: ProfileStatus.approved,
                    ),
              ]),
      );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _pages = {
  Routes.billing: BillingPage(),
  Routes.support: SupportPage(),
  Routes.accountDevices: AccountDevicesPage(),
  Routes.accountMfa: AccountMfaPage(),
  Routes.blockedUsers: BlockedUsersPage(),
  Routes.dataPrivacy: DataPrivacyPage(),
};
final _docs = {
  Routes.accountDeletion: const AccountDeletionPage(),
  for (final kind in LegalDocumentKind.values)
    legalDocumentByKind(kind).route: LegalDocumentPage(kind: kind),
};

Future<void> mountSettings(
  WidgetTester t,
  String path, {
  double width = 390,
  bool dark = false,
  bool verified = false,
  String lang = 'ru',
  bool empty = false,
  bool offline = false,
  bool loading = false,
}) async {
  final now = DateTime.now();
  await mountFeed(
    t,
    path: path,
    width: width,
    dark: dark,
    lang: lang,
    loading: loading ? Completer<void>() : null,
    scale: width == 320 ? 1.5 : 1,
    shellRoutes: [
      for (final page in _pages.entries)
        GoRoute(path: page.key, builder: (_, _) => page.value),
    ],
    outsideRoutes: [
      for (final doc in _docs.entries)
        GoRoute(path: doc.key, builder: (_, _) => doc.value),
    ],
    extra: [
      myProfileProvider.overrideWith(
        (_) => _Profiles(empty, offline: offline, loading: loading),
      ),
      accountDevicesProvider.overrideWith(
        (_) async => offline
            ? throw StateError('offline')
            : [
                if (!empty)
                  for (final os in ['ios', 'android'])
                    AccountDeviceEntry(
                      id: os,
                      platform: os,
                      enabled: os == 'ios',
                      createdAt: now,
                      updatedAt: now,
                      lastSeenAt: now,
                    ),
              ],
      ),
      accountMfaStatusProvider.overrideWith(
        (_) async => AccountMfaStatus(
          role: AccountRole.user,
          factors: [
            if (verified)
              Factor(
                id: 'fixture',
                friendlyName: 'Test',
                factorType: FactorType.totp,
                status: FactorStatus.verified,
                createdAt: now,
                updatedAt: now,
              ),
          ],
          currentLevel: null,
          nextLevel: null,
        ),
      ),
      mfaRecoveryCodeStatusProvider.overrideWith(
        (_) async => verified
            ? const MfaRecoveryCodeStatus(
                activeCount: 4,
                usedCount: 1,
                lastGeneratedAt: null,
              )
            : null,
      ),
      userSecurityAuditEntriesProvider.overrideWith((_) async => []),
      supportUnreadByTicketProvider.overrideWith((_) async => {'demo': 1}),
      telegramSupportLinkProvider.overrideWith((_) async => false),
      supportTicketMessagesProvider.overrideWith(
        (_, _) async => const [
          SupportTicketMessage(
            authorKind: 'user',
            body: 'Как заменить обложку анкеты?',
          ),
          SupportTicketMessage(
            authorKind: 'admin',
            body:
                'Откройте редактирование анкеты и выберите фотографию для обложки.',
          ),
        ],
      ),
      supportTicketAttachmentsProvider.overrideWith((_, _) async => const []),
      supportTicketsProvider.overrideWith(
        (_) async => offline
            ? throw StateError('offline')
            : [
                if (!empty)
                  SupportTicket(
                    id: 'demo',
                    category: 'other',
                    subject: 'Как заменить обложку анкеты?',
                    status: 'new',
                    updatedAt: now,
                  ),
              ],
      ),
      blockedUsersProvider.overrideWith(
        (_) async => offline
            ? throw StateError('offline')
            : [
                if (!empty)
                  const BlockedAccount(
                    userId: 'demo',
                    name: 'Александра Кузнецова-Смирнова',
                    avatarUrl: '',
                    accountTag: 'alexandra.kuznetsova',
                  ),
              ],
      ),
    ],
  );
}

Future<void> _record(
  WidgetTester t,
  String name, {
  bool account = false,
}) async {
  await t.pumpAndSettle();
  if (_dir.isEmpty) return;
  final screen = t.renderObject<RenderRepaintBoundary>(
    find.byKey(ValueKey(account ? 'analytics-review' : 'feed-review')),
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
    (1440, true, 'ru'),
  ]) {
    final suffix = '$width-$lang-${dark ? 'dark' : 'light'}';
    for (final path in [..._pages.keys, ..._docs.keys]) {
      final name = '${path.substring(1)}-$suffix';
      _review(name, (t) async {
        await mountSettings(
          t,
          path,
          width: width.toDouble(),
          dark: dark,
          lang: lang,
        );
        await _record(t, name);
        if (path == Routes.billing) {
          expect(find.text('Перейти к оплате'), findsNothing);
        }
      });
    }
  }
  for (final path in [
    Routes.support,
    Routes.accountDevices,
    Routes.blockedUsers,
    Routes.billing,
  ]) {
    for (final condition in ['empty', 'offline']) {
      final name = '${path.substring(1)}-$condition';
      _review(name, (t) async {
        await mountSettings(
          t,
          path,
          empty: condition == 'empty',
          offline: condition == 'offline',
        );
        await _record(t, name);
      });
    }
  }
  _review('billing-loading', (t) async {
    await mountSettings(t, Routes.billing, loading: true);
    await t.pump(const Duration(milliseconds: 100));
  });
  _review('support-faq', (t) async {
    await mountSettings(t, Routes.support);
    final question = find.text('Как оплатить размещение?');
    await t.ensureVisible(question);
    await t.pumpAndSettle();
    await t.tap(question);
    await t.pumpAndSettle();
    await t.drag(find.byType(Scrollable).first, const Offset(0, -340));
    await _record(t, 'support-faq');
    expect(find.textContaining('Покупка и продление'), findsOneWidget);
  });
  for (final w in [390, 320]) {
    _review('support-form-$w', (t) async {
      await mountSettings(t, Routes.support, width: w.toDouble(), dark: true);
      await t.tap(find.text('Написать'));
      await _record(t, 'support-form-$w');
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Новое обращение'),
        ),
        findsOneWidget,
      );
      t.view.viewInsets = const FakeViewPadding(bottom: 270);
      await t.enterText(find.byType(TextField).last, 'Как заменить фото?');
      await t.pumpAndSettle();
      await _record(t, 'support-keyboard-$w');
    });
    _review('support-thread-$w', (t) async {
      await mountSettings(t, Routes.support, width: w.toDouble(), dark: true);
      await t.tap(find.text('Как заменить обложку анкеты?'));
      await _record(t, 'support-thread-$w');
      expect(find.text('Вы'), findsOneWidget);
      t.view.viewInsets = const FakeViewPadding(bottom: 270);
      await t.enterText(find.byType(TextField).last, 'Спасибо!');
      await t.pumpAndSettle();
      await _record(t, 'support-reply-$w');
      await t.tap(find.text('Закрыть'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
    _review('cancel-deletion-$w', (t) async {
      await pumpAnalytics(
        t,
        width: w.toDouble(),
        fromAccount: true,
        theme: Brightness.dark,
        scale: w == 320 ? 1.5 : 1,
      );
      await t.pumpAndSettle();
      final entry = find.text('Удалить аккаунт');
      await t.scrollUntilVisible(
        entry,
        320,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      await t.ensureVisible(entry);
      await t.pumpAndSettle();
      await t.tap(entry);
      await _record(t, 'deletion-dialog-$w', account: true);
      expect(find.text('Удалить аккаунт?'), findsOneWidget);
      await t.tap(find.text('Отмена'));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  }
}
