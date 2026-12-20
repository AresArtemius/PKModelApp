import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_compat.dart';
import 'supabase_provider.dart';

class AdminDashboardCounts {
  const AdminDashboardCounts({
    this.moderation = 0,
    this.agentApplications = 0,
    this.accountMerges = 0,
    this.profileSlotRequests = 0,
    this.safety = 0,
    this.overdueTasks = 0,
    this.criticalTasks = 0,
    this.myOverdueTasks = 0,
  });

  final int moderation;
  final int agentApplications;
  final int accountMerges;
  final int profileSlotRequests;
  final int safety;
  final int overdueTasks;
  final int criticalTasks;
  final int myOverdueTasks;

  int get total =>
      moderation +
      agentApplications +
      accountMerges +
      profileSlotRequests +
      safety;
}

final adminDashboardCountsProvider =
    FutureProvider.autoDispose<AdminDashboardCounts>((ref) async {
      // Admin badges must keep up with new queue items even when the admin
      // remains on another page. Realtime is not guaranteed to be enabled for
      // every moderation table, so use a small, admin-only polling fallback.
      final refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        ref.invalidateSelf();
      });
      ref.onDispose(refreshTimer.cancel);

      final sb = ref.read(supabaseProvider);
      final userId = sb.auth.currentUser?.id;

      final values = await Future.wait<int>([
        _countPendingProfiles(sb),
        _countPendingRows(sb, 'casting_agent_applications'),
        _countPendingRows(sb, 'account_merge_requests'),
        _countPendingRows(sb, 'profile_slot_requests'),
        _countOpenSafetyReports(sb),
        _countOverdueAdminTasks(sb),
        _countCriticalAdminTasks(sb),
        _countMyOverdueAdminTasks(sb, userId),
      ]);

      return AdminDashboardCounts(
        moderation: values[0],
        agentApplications: values[1],
        accountMerges: values[2],
        profileSlotRequests: values[3],
        safety: values[4],
        overdueTasks: values[5],
        criticalTasks: values[6],
        myOverdueTasks: values[7],
      );
    });

Future<int> _countPendingProfiles(SupabaseClient sb) async {
  // Use the security-definer moderation RPC first. A direct profiles count can
  // legitimately return zero under RLS even though the same admin can see the
  // moderation queue through its protected RPC.
  try {
    final response = await sb.rpc('profile_moderation_status_counts');
    if (response is List) {
      for (final rawRow in response) {
        if (rawRow is! Map) continue;
        final row = Map<String, dynamic>.from(rawRow);
        if (row['status']?.toString().trim() != 'pending') continue;
        return int.tryParse(row['count']?.toString() ?? '') ?? 0;
      }
      return 0;
    }
  } on PostgrestException {
    // Older production schemas may expose only the queue RPC. It is also the
    // safest fallback if the aggregate RPC is temporarily unavailable.
    try {
      final response = await sb.rpc('pending_profiles_for_moderation');
      if (response is List) return response.length;
    } on PostgrestException {
      // Fall through to the legacy direct count below.
    }
  }

  try {
    return await sb
        .from('profiles')
        .count(CountOption.exact)
        .eq('status', 'pending');
  } on PostgrestException {
    return 0;
  }
}

Future<int> _countPendingRows(SupabaseClient sb, String table) async {
  try {
    return await sb
        .from(table)
        .count(CountOption.exact)
        .eq('status', 'pending');
  } on PostgrestException catch (e) {
    if (SupabaseCompat.isMissingRelation(e, [table]) ||
        SupabaseCompat.isMissingAnyColumn(e, const ['status'])) {
      return 0;
    }
    return 0;
  }
}

Future<int> _countOpenSafetyReports(SupabaseClient sb) async {
  // Profile reports + (step 47) post reports share the «Безопасность» badge.
  return await _countOpenReports(sb, 'profile_reports') +
      await _countOpenReports(sb, 'post_reports') +
      await _countOpenReports(sb, 'comment_reports') +
      // Reports on accounts (account_reports.sql); counts as none on a
      // server without them.
      await _countOpenReports(sb, 'account_reports');
}

/// The statuses of a report that still waits for a decision. One list for
/// the badge, for the moderator's queue and for what the server closes with a
/// decision: the badge used to leave "reviewing" out.
const openReportStatuses = ['open', 'in_review', 'reviewing'];

/// The same as a filter for a query on a report table: a report without a
/// status counts as open, as the moderator's list treats it.
final String openReportsFilter = [
  'status.is.null',
  for (final status in openReportStatuses) 'status.eq.$status',
].join(',');

Future<int> _countOpenReports(SupabaseClient sb, String table) async {
  try {
    return await sb
        .from(table)
        .count(CountOption.exact)
        .or(openReportsFilter);
  } on PostgrestException catch (e) {
    if (SupabaseCompat.isMissingRelation(e, [table]) ||
        SupabaseCompat.isMissingAnyColumn(e, const ['status'])) {
      return 0;
    }
    return 0;
  }
}

Future<int> _countOverdueAdminTasks(SupabaseClient sb) async {
  try {
    return await sb
        .from('admin_task_assignments')
        .count(CountOption.exact)
        .lt('due_at', DateTime.now().toUtc().toIso8601String());
  } on PostgrestException catch (e) {
    if (SupabaseCompat.isMissingRelation(e, const ['admin_task_assignments']) ||
        SupabaseCompat.isMissingAnyColumn(e, const ['due_at'])) {
      return 0;
    }
    return 0;
  }
}

Future<int> _countCriticalAdminTasks(SupabaseClient sb) async {
  try {
    return await sb
        .from('admin_task_assignments')
        .count(CountOption.exact)
        .eq('priority', 'critical');
  } on PostgrestException catch (e) {
    if (SupabaseCompat.isMissingRelation(e, const ['admin_task_assignments']) ||
        SupabaseCompat.isMissingAnyColumn(e, const ['priority'])) {
      return 0;
    }
    return 0;
  }
}

Future<int> _countMyOverdueAdminTasks(SupabaseClient sb, String? userId) async {
  if (userId == null || userId.isEmpty) return 0;
  try {
    return await sb
        .from('admin_task_assignments')
        .count(CountOption.exact)
        .eq('assigned_to_user_id', userId)
        .lt('due_at', DateTime.now().toUtc().toIso8601String());
  } on PostgrestException catch (e) {
    if (SupabaseCompat.isMissingRelation(e, const ['admin_task_assignments']) ||
        SupabaseCompat.isMissingAnyColumn(e, const [
          'assigned_to_user_id',
          'due_at',
        ])) {
      return 0;
    }
    return 0;
  }
}
