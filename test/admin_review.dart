// Standalone offline layout audit. Never approve, delete, send or publish.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:modelapp/core/admin_dashboard_counts_provider.dart';
import 'package:modelapp/core/roles_provider.dart';
import 'package:modelapp/core/router.dart';
import 'package:modelapp/features/admin/admin_page.dart';
import 'package:modelapp/features/admin/moderation_admin_page.dart';
import 'package:modelapp/features/admin/admin_support_page.dart';
import 'package:modelapp/features/admin/casting_agent_applications_page.dart';
import 'package:modelapp/features/admin/account_merge_requests_page.dart';
import 'package:modelapp/features/admin/profile_slot_requests_page.dart';
import 'package:modelapp/features/admin/safety_admin_page.dart';
import 'package:modelapp/features/admin/admin_users_page.dart';
import 'package:modelapp/features/admin/admin_profiles_page.dart';
import 'package:modelapp/features/admin/admin_castings_page.dart';
import 'package:modelapp/features/admin/admin_selections_table_page.dart';
import 'package:modelapp/features/admin/selection_admin_page.dart';
import 'package:modelapp/features/admin/profile_action_audit_page.dart';
import 'package:modelapp/features/admin/create_casting_admin_page.dart';
import 'package:modelapp/features/admin/catalog_admin_page.dart';
import 'package:modelapp/features/support/support_unread_provider.dart';
import 'feed_review.dart' show mountFeed;
import 'public_account_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _folder = String.fromEnvironment(
  'ADMIN_FOLDER',
  defaultValue: 'Admin-Before',
);
const _pages = {
  Routes.admin: AdminPage(),
  Routes.moderationAdmin: ModerationAdminPage(),
  Routes.adminSupport: AdminSupportPage(),
  Routes.castingAgentApplicationsAdmin: CastingAgentApplicationsPage(),
  Routes.accountMergeRequestsAdmin: AccountMergeRequestsPage(),
  Routes.profileSlotRequestsAdmin: ProfileSlotRequestsPage(),
  Routes.safetyAdmin: SafetyAdminPage(),
  Routes.adminUsers: AdminUsersPage(),
  Routes.adminProfiles: AdminProfilesPage(),
  Routes.adminCastings: AdminCastingsPage(),
  Routes.adminSelectionsTable: AdminSelectionsTablePage(),
  Routes.adminSelection: SelectionAdminPage(),
  Routes.profileActionAuditAdmin: ProfileActionAuditPage(),
  Routes.createCastingAdmin: CreateCastingAdminPage(),
  Routes.catalogAdmin: CatalogAdminPage(),
};
const _desk = '/admin?view=desk';
const _name = 'Александра Кузнецова-Смирнова';
const _now = '2026-12-15T08:18:00Z';
const _owner = {
  'user_id': 'owner',
  'full_name': _name,
  'account_tag': 'alexandra.kuznetsova',
  'city': 'Санкт-Петербург',
  'company_name': 'FORMA Studio',
  'email': 'alexandra@example.invalid',
  'updated_at': _now,
  'last_seen_at': _now,
};
const _profile = {
  'id': 'profile',
  'user_id': 'owner',
  'full_name': _name,
  'status': 'pending',
  'city': 'Санкт-Петербург',
  'height': 174,
  'created_at': _now,
  'updated_at': _now,
};
const _rows = <String, Object>{
  'current_user_is_support_staff': true,
  'user_profiles': [_owner],
  'profiles': [_profile],
  'pending_profiles_for_moderation': [_profile],
  'profile_reports': [
    {
      'id': 'report',
      'profile_id': 'profile',
      'reason': 'spam',
      'comment': 'Повторная публикация',
      'status': 'open',
      'created_at': _now,
    },
  ],
  'admin_list_reports': [
    {
      'report_id': 'report',
      'report_table': 'profile_reports',
      'kind': 'profile',
      'target_id': 'profile',
      'author_id': 'owner',
      'author_name': _name,
      'reason': 'spam',
      'note': 'Повторная публикация',
      'status': 'open',
      'created_at': _now,
    },
  ],
  'admin_task_assignments': [
    {
      'id': 'task',
      'target_table': 'profiles',
      'target_id': 'profile',
      'assigned_to_user_id': 'viewer',
      'assigned_to_name': 'Мария Орлова',
      'priority': 'critical',
      'due_at': '2026-12-14T09:00:00Z',
      'assigned_at': _now,
    },
  ],
  'castings': [
    {
      'id': 'casting',
      'title': 'Весенняя кампания · съёмка для каталога',
      'dates': '2027-01-21',
      'fee': '25 000 ₽',
      'description': 'Москва',
      'created_at': _now,
      'created_by': 'owner',
    },
  ],
  'selections': [
    {
      'id': 'selection',
      'title': 'Весенняя кампания · финальный состав',
      'status': 'draft',
      'created_at': _now,
      'created_by': 'owner',
      'client_name': 'FORMA Studio',
      'is_public': false,
    },
  ],
  'support_tickets': [
    {
      'id': 'ticket',
      'user_id': 'owner',
      'status': 'new',
      'channel': 'app',
      'subject': 'Как заменить обложку в опубликованной анкете?',
      'category': 'other',
      'priority': 'normal',
      'created_at': _now,
      'updated_at': _now,
    },
  ],
  'support_messages': [
    {
      'id': 'message',
      'ticket_id': 'ticket',
      'author_kind': 'user',
      'body': 'Не получается выбрать новую фотографию.',
      'created_at': _now,
    },
  ],
};

Future<void> mountAdmin(
  WidgetTester t,
  String path, {
  double width = 390,
  bool dark = false,
  String lang = 'ru',
  bool admin = true,
  bool offline = false,
  bool empty = false,
  int safetyCount = 1,
  bool Function(String call)? failRequest,
  Map<String, Object> data = const {},
}) async {
  final populated = !empty && !offline && admin;
  await mountFeed(
    t,
    path: path,
    admin: admin,
    // Let the offline checks inspect a persistent loading state.
    settle: !offline,
    width: width,
    lang: lang,
    dark: dark,
    scale: width == 320 ? 1.5 : 1,
    counts: populated
        ? AdminDashboardCounts(
            moderation: 1,
            agentApplications: 1,
            accountMerges: 1,
            profileSlotRequests: 1,
            safety: safetyCount,
            overdueTasks: 1,
            criticalTasks: 1,
            myOverdueTasks: 1,
          )
        : const AdminDashboardCounts(),
    shellRoutes: [
      for (final entry in _pages.entries)
        GoRoute(path: entry.key, builder: (_, _) => entry.value),
    ],
    extra: [
      accountRoleProvider.overrideWith(
        (_) async => admin ? AccountRole.admin : AccountRole.user,
      ),
      supportUnreadByTicketProvider.overrideWith(
        (_) async => {if (populated) 'ticket': 1},
      ),
      castingAgentApplicationsProvider.overrideWith(
        (_) async => [
          if (populated)
            CastingAgentApplication.fromMap({
                'id': 'application',
                'user_id': 'owner',
                'status': 'pending',
                'created_at': _now,
                'comment': 'Представляю студию коммерческой съёмки.',
              })
              ..owner = AccountApplicationOwner.fromMap({
                ..._owner,
                'full_name': 'Елена Миронова',
              }),
        ],
      ),
      accountMergeRequestsProvider.overrideWith(
        (_) async => [
          if (populated)
            AccountMergeRequest.fromMap({
              'id': 'merge',
              'requester_user_id': 'owner',
              'requester_full_name': 'Дарья Соколова',
              'requester_email': 'daria@example.invalid',
              'created_at': _now,
            }),
        ],
      ),
      profileSlotRequestsProvider.overrideWith(
        (_) async => [
          if (populated)
            ProfileSlotRequest(
              id: 'extra',
              userId: 'owner',
              createdAt: DateTime.parse(_now),
              owner: _name,
            ),
        ],
      ),
    ],
    mockHandler: (req) async {
      final call = req.url.pathSegments.last;
      final failed = offline || (failRequest?.call(call) ?? false);
      final rows = failed
          ? {'message': 'offline', 'code': 'TEST'}
          : populated
          ? data[call] ?? _rows[call] ?? const []
          : call == 'current_user_is_support_staff'
          ? admin
          : const [];
      return http.Response.bytes(
        utf8.encode(jsonEncode(rows)),
        failed ? 503 : 200,
        request: req,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    },
  );
}

Future<void> _record(WidgetTester t, String name) async {
  if (name.endsWith('-offline')) {
    // The local HTTP handler returns the 503 immediately. Bound the wait
    // even if an animated progress indicator never leaves the tree.
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 300));
    }
  } else {
    await t.pumpAndSettle();
  }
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
  for (final (width, dark, lang) in [
    (390, false, 'ru'),
    (390, true, 'ru'),
    (320, true, 'ru'),
    (768, false, 'en'),
    (1440, true, 'ru'),
  ]) {
    for (final path in [..._pages.keys, if (width < 1100) _desk]) {
      final id = path == _desk ? 'desk' : path.substring(1);
      final name = '$id-$width-$lang-${dark ? 'dark' : 'light'}';
      _review(name, (t) async {
        await mountAdmin(
          t,
          path,
          width: width.toDouble(),
          dark: dark,
          lang: lang,
        );
        await _record(t, name);
        expect(
          find.byType(_pages[path == _desk ? Routes.admin : path].runtimeType),
          findsOneWidget,
        );
      });
    }
  }
  for (final width in [320, 390, 768]) {
    _review('menu-$width', (t) async {
      await mountAdmin(
        t,
        Routes.admin,
        width: width.toDouble(),
        dark: width != 390,
        lang: width == 768 ? 'en' : 'ru',
      );
      await t.tap(find.byKey(const ValueKey('admin-sections')));
      await _record(t, 'menu-$width');
      expect(
        find.text(width == 768 ? 'Moderation' : 'Модерация'),
        findsOneWidget,
      );
    });
  }
  for (final width in [320, 390]) {
    _review('selection-$width', (t) async {
      await mountAdmin(t, Routes.admin, width: width.toDouble(), dark: true);
      await t.tap(find.byKey(const ValueKey('check-profile:profile')));
      await _record(t, 'selection-$width');
      expect(find.text('Выбрано: 1'), findsOneWidget);
    });
  }
  _review('search-keyboard', (t) async {
    await mountAdmin(t, Routes.admin, dark: true);
    await t.tap(find.byTooltip('Поиск'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Орлова');
    t.view.viewInsets = const FakeViewPadding(bottom: 270);
    addTearDown(t.view.resetViewInsets);
    await _record(t, 'search-keyboard');
    expect(find.byType(Checkbox), findsOneWidget);
  });
  for (final width in [1099, 1100]) {
    _review('admin-$width', (t) async {
      await mountAdmin(t, Routes.admin, width: width.toDouble());
      await _record(t, 'admin-$width');
    });
  }
  _review('no-access', (t) async {
    await mountAdmin(t, Routes.admin, admin: false, dark: true);
    await _record(t, 'no-access');
    expect(find.text('Рабочий стол'), findsNothing);
  });
  for (final path in [
    _desk,
    Routes.adminUsers,
    Routes.adminSupport,
    Routes.moderationAdmin,
  ]) {
    for (final state in ['offline', 'empty']) {
      final name = '${path == _desk ? 'desk' : path.substring(1)}-$state';
      _review(name, (t) async {
        await mountAdmin(
          t,
          path,
          offline: state == 'offline',
          empty: state == 'empty',
        );
        await _record(t, name);
        if (state == 'offline') {
          expect(
            find.byType(CircularProgressIndicator),
            findsNothing,
            reason: 'HTTP 503 should leave loading and indicate an error.',
          );
          if (path == _desk) {
            expect(
              find.text('В очереди пока нет задач'),
              findsNothing,
              reason: 'Failed queues must not appear successfully empty.',
            );
          }
        } else if (path == _desk) {
          expect(find.text('В очереди пока нет задач'), findsOneWidget);
        }
      });
    }
  }
}
