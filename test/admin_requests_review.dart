// Dedicated offline review. Synthetic rows only, no calls to decision methods.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/core/admin_dashboard_counts_provider.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/admin/account_merge_requests_page.dart';
import 'package:modelapp/features/admin/casting_agent_applications_page.dart';
import 'package:modelapp/features/admin/profile_slot_requests_page.dart';
import 'package:modelapp/features/support/support_unread_provider.dart';
import 'feed_review.dart' show mountFeed;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _folder = String.fromEnvironment(
  'REQUESTS_FOLDER',
  defaultValue: 'Admin-Requests-After',
);
const _name = 'Александра Кузнецова-Смирнова';
const _note =
    'В старом аккаунте с этим номером осталась анкета. Сейчас вхожу по электронной почте. Хочу сохранить свои материалы и переписку.';
const _comment = 'Подбираю актёров для съёмок весенней коллекции.';
const _phone = '+7 000 000-14-26';
const _paths = {
  'roles': (
    Routes.castingAgentApplicationsAdmin,
    CastingAgentApplicationsPage(),
  ),
  'merge': (Routes.accountMergeRequestsAdmin, AccountMergeRequestsPage()),
  'extra': (Routes.profileSlotRequestsAdmin, ProfileSlotRequestsPage()),
};

Future<void> openRequests(
  WidgetTester t,
  String section,
  int width, {
  String? requestId,
  String Function()? phone,
  bool Function()? failLoad,
  bool empty = false,
  bool error = false,
  bool dark = true,
  String lang = 'ru',
}) async {
  final names = empty ? <String>[] : [_name, 'Дарья Соколова', 'Никита Ветров'];
  String date(int i) => '2026-12-${17 - i}T08:30:00Z';
  void checkLoad() {
    if (error || failLoad?.call() == true) throw Exception('Synthetic failure');
  }

  await mountFeed(
    t,
    path: Uri(
      path: _paths[section]!.$1,
      queryParameters: requestId == null ? null : {'request': requestId},
    ).toString(),
    width: width.toDouble(),
    scale: width == 320 ? 1.5 : 1,
    dark: dark,
    lang: lang,
    admin: true,
    counts: AdminDashboardCounts(
      agentApplications: names.length,
      accountMerges: names.length,
      profileSlotRequests: names.length,
    ),
    shellRoutes: [
      for (final (path, page) in _paths.values)
        GoRoute(path: path, builder: (_, _) => page),
      GoRoute(
        path: Routes.admin,
        builder: (_, _) => const Text('Admin fixture'),
      ),
    ],
    mockHandler: (req) async => http.Response(
      '[]',
      200,
      request: req,
      headers: {'content-type': 'application/json'},
    ),
    extra: [
      supportUnreadByTicketProvider.overrideWith((_) async => <String, int>{}),
      castingAgentApplicationsProvider.overrideWith((_) async {
        checkLoad();
        return [
          for (var i = 0; i < names.length; i++)
            CastingAgentApplication.fromMap({
                'id': 'status-$i',
                'user_id': 'profile-$i',
                'created_at': date(i),
                'status': 'pending',
                'requested_account_type': [
                  'casting_director',
                  'agency',
                  'photo_video',
                ][i],
                'comment': i == 0
                    ? _comment
                    : i == 1
                    ? 'agency'
                    : '',
              })
              ..owner = AccountApplicationOwner.fromMap({
                'full_name': names[i],
                'company_name': ['FORMA Studio', 'Маяк', ''][i],
                'city': i == 0 ? 'Санкт-Петербург' : 'Москва',
                'position': i == 0 ? 'Руководитель отдела кастинга' : '',
                'email': 'studio$i@example.invalid',
                'phone': '+7 000 000-00-0$i',
              }),
        ];
      }),
      accountMergeRequestsProvider.overrideWith((_) async {
        checkLoad();
        return [
          for (var i = 0; i < names.length; i++)
            AccountMergeRequest.fromMap({
              'id': 'merge-$i',
              'requester_user_id': 'profile-$i',
              'created_at': date(i),
              'requester_full_name': names[i],
              'requester_email': 'model$i@example.invalid',
              'requested_phone': i == 0
                  ? (phone?.call() ?? _phone)
                  : '+7 000 000-36-2$i',
              'requester_note': i == 0 ? _note : '',
            }),
        ];
      }),
      profileSlotRequestsProvider.overrideWith((_) async {
        checkLoad();
        return [
          for (var i = 0; i < names.length; i++)
            ProfileSlotRequest(
              id: 'extra-$i',
              userId: 'profile-$i',
              createdAt: DateTime.parse(date(i)),
              owner: names[i],
            ),
        ];
      }),
    ],
  );
}

Future<void> _record(WidgetTester t, String name) async {
  await t.pumpAndSettle();
  if (_dir.isEmpty) return;
  final screen = t.renderObject<RenderRepaintBoundary>(
    find.byKey(const ValueKey('feed-review')),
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
  for (final section in _paths.keys) {
    for (final (width, dark, lang) in [
      (320, true, 'ru'),
      (390, false, 'ru'),
      (390, true, 'ru'),
      (768, false, 'en'),
      (1100, false, 'ru'),
      (1440, true, 'ru'),
    ]) {
      final label = '$section-$width-$lang-${dark ? 'dark' : 'light'}';
      _review(label, (t) async {
        await openRequests(t, section, width, dark: dark, lang: lang);
        await _record(t, label);
        expect(find.text(_name), findsWidgets);
        if (width <= 390 && section != 'merge') {
          final id = section == 'roles' ? 'status-0' : 'extra-0';
          await t.tap(find.byKey(ValueKey('open-$id')));
          await _record(t, '$label-expanded');
        }
        if (width <= 390 || (section == 'merge' && width == 1440)) {
          final approve = find.byKey(const ValueKey('approve-request'));
          await t.ensureVisible(approve);
          await t.pumpAndSettle();
          await t.tap(approve);
          await _record(t, '$label-confirm');
          expect(find.byKey(const ValueKey('confirm-request')), findsOneWidget);
        }
      });
    }
    for (final error in [true, false]) {
      final label = '$section-${error ? 'error' : 'empty'}';
      _review(label, (t) async {
        await openRequests(t, section, 390, error: error, empty: !error);
        await _record(t, label);
        expect(find.text(_name), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        if (error) {
          expect(find.textContaining('Synthetic failure'), findsNothing);
          expect(
            find.textContaining(RegExp('Ошибка|Не удалось')),
            findsWidgets,
          );
        } else {
          expect(
            find.textContaining(RegExp('нет', caseSensitive: false)),
            findsWidgets,
          );
        }
      });
    }
  }

  _review('status: comment visible to reviewer', (t) async {
    await openRequests(t, 'roles', 390);
    expect(find.textContaining(_comment), findsNothing);
    await t.tap(find.byKey(const ValueKey('open-status-0')));
    await t.pumpAndSettle();
    expect(find.textContaining(_comment), findsWidgets);
  });
  for (final width in [390, 768, 1440]) {
    _review('merge: full requested phone $width', (t) async {
      await openRequests(t, 'merge', width, lang: width == 768 ? 'en' : 'ru');
      final label = find.textContaining(_phone);
      expect(label, findsNWidgets(width >= 900 ? 2 : 1));
      for (final paragraph in t.renderObjectList<RenderParagraph>(label)) {
        expect(
          paragraph.didExceedMaxLines,
          isFalse,
          reason: 'Requested number clipped before decision',
        );
      }
    });
  }
}
