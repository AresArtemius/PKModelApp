import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:modelapp/core/admin_dashboard_counts_provider.dart';
import 'package:modelapp/core/supabase_provider.dart';
import 'package:modelapp/features/admin/safety_admin_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// ADM-26: the «Безопасность» badge, the moderator's queue and the server's
// decision must mean the same reports by "open". The badge left out the
// status "reviewing", which the queue shows as open and a decision closes.
void main() {
  test('The queue calls open exactly the statuses the badge counts', () {
    for (final status in [
      'open',
      'in_review',
      'reviewing',
      'resolved',
      'dismissed',
      'closed',
    ]) {
      final report = ModerationReport.fromMap({
        'report_id': 'r',
        'report_table': 'profile_reports',
        'kind': 'profile',
        'target_id': 't',
        'status': status,
        'created_at': '2026-01-01T00:00:00Z',
      });
      expect(
        report.isOpen,
        openReportStatuses.contains(status),
        reason: status,
      );
    }
    expect(openReportStatuses, ['open', 'in_review', 'reviewing']);
  });

  test('The badge asks every report table for the same open statuses, '
      'reports on accounts included', () async {
    final asked = <String, String>{};
    final client = SupabaseClient(
      'https://example.invalid',
      'fixture',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((req) async {
        final table = req.url.pathSegments.last;
        if (req.method != 'HEAD') {
          return http.Response.bytes(
            utf8.encode('[]'),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
            request: req,
          );
        }
        final reports = table.endsWith('_reports');
        if (reports) asked[table] = req.url.queryParameters['or'] ?? '';
        return http.Response(
          '',
          200,
          headers: {'content-range': reports ? '*/2' : '*/0'},
          request: req,
        );
      }),
    );
    addTearDown(client.dispose);
    final container = ProviderContainer(
      overrides: [supabaseProvider.overrideWithValue(client)],
    );
    addTearDown(container.dispose);

    final counts = await container.read(adminDashboardCountsProvider.future);
    expect(asked.keys.toSet(), {
      'profile_reports',
      'post_reports',
      'comment_reports',
      'account_reports',
    });
    for (final entry in asked.entries) {
      expect(
        entry.value,
        '(status.is.null,status.eq.open,status.eq.in_review,'
        'status.eq.reviewing)',
        reason: entry.key,
      );
    }
    expect(counts.safety, 8);
  });

  // The admin desk lists tasks. A report that has been decided is not a task:
  // the desk used to ask for the latest reports whatever their status.
  test('The desk asks only for the profile reports that still wait for a '
      'decision', () async {
    Uri? asked;
    final client = SupabaseClient(
      'https://example.invalid',
      'fixture',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((req) async {
        if (req.url.pathSegments.last == 'profile_reports') asked = req.url;
        return http.Response.bytes(
          utf8.encode(
            '[{"id":"r1","profile_id":"p","reason":"spam","comment":"",'
            '"status":"reviewing","created_at":"2026-01-01T00:00:00Z"}]',
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: req,
        );
      }),
    );
    addTearDown(client.dispose);
    final container = ProviderContainer(
      overrides: [supabaseProvider.overrideWithValue(client)],
    );
    addTearDown(container.dispose);
    // The provider lives only while somebody listens to it.
    final listener = container.listen(safetyReportsProvider, (_, _) {});
    addTearDown(listener.close);

    final rows = await container.read(safetyReportsProvider.future);
    expect(rows.single['id'], 'r1');
    expect(
      asked?.queryParameters['or'],
      '(status.is.null,status.eq.open,status.eq.in_review,'
      'status.eq.reviewing)',
    );
  });
}
