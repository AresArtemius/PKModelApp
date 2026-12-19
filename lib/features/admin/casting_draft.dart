import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/admin_action_log_service.dart';
import '../castings/casting_model.dart';
import '../castings/casting_project_stage.dart';
import '../castings/casting_reference_media.dart';
import '../castings/casting_requirements.dart';

/// State local to the editor. Existing media keep their original JSON, including
/// attributes the current application may not know how to display.
class CastingDraft {
  CastingDraft();
  String title = '', description = '', extra = '', fee = '', rights = '';
  CastingProjectStage stage = CastingProjectStage.acceptingApplications;
  final dates = <DateTime>{};
  final existing = <Map<String, dynamic>>[];
  final pending = <PendingCastingReferenceMedia>[];
  List<CastingRole>? roles;
  (String, String)? confirmed;

  (String, String) get brief => (description.trim(), extra.trim());
  String get briefText =>
      [brief.$1, brief.$2].where((s) => s.isNotEmpty).join('\n');
  bool get verified => roles != null && confirmed == brief;
  void confirm(List<CastingRole> value) {
    roles = value;
    confirmed = brief;
  }

  CastingDraft copy() => CastingDraft()
    ..title = title
    ..description = description
    ..extra = extra
    ..fee = fee
    ..rights = rights
    ..stage = stage
    ..dates.addAll(dates)
    ..existing.addAll(existing)
    ..pending.addAll(pending)
    ..roles = roles
    ..confirmed = confirmed;

  factory CastingDraft.fromRow(Map<String, dynamic> row) {
    final model = CastingModel.fromMap(row);
    final rawDates = switch (row['dates']) {
      null || '' => const [],
      String value when value.trimLeft().startsWith('[') => jsonDecode(value),
      String value => [value],
      final value => value,
    };
    final media = row['reference_media'];
    if (model.invalidRequirements ||
        !row.containsKey('casting_requirements') ||
        model.requirementsVersion == null ||
        media is! List ||
        media.length != model.referenceMedia.length ||
        castingProjectStageToString(model.projectStage) !=
            row['project_stage'] ||
        rawDates is! List) {
      throw const FormatException('Unknown casting data');
    }
    final result = CastingDraft()
      ..title = model.title
      ..description = model.description
      ..extra = model.extraInfo
      ..fee = model.fee
      ..rights = model.rights
      ..stage = model.projectStage
      ..existing.addAll(media.cast<Map<String, dynamic>>());
    if (!model.awaitingReview) result.confirm(model.roles);
    for (final value in rawDates) {
      // These are calendar days, not instants in the viewer's time zone.
      if (value is! String || DateTime.tryParse(value) == null) {
        throw const FormatException('Unrecognized date format');
      }
      final day = value.split(RegExp('[T ]')).first;
      final date = DateTime.tryParse(day);
      if (date == null || date.toIso8601String().substring(0, 10) != day) {
        throw const FormatException('Invalid casting date');
      }
      result.dates.add(date);
    }
    return result;
  }

  Map<String, dynamic> _fields() => {
    'title': title.trim(),
    'description': brief.$1,
    'extra_info': brief.$2,
    'fee': fee.trim(),
    'rights': rights.trim(),
    'project_stage': castingProjectStageToString(stage),
    'dates': (dates.toList()..sort()).map((d) => d.toIso8601String()).toList(),
    'reference_media': existing,
    'casting_requirements': roles?.map((role) => role.toJson()).toList(),
  };

  Map<String, dynamic> changes(CastingDraft? original) {
    final fields = _fields();
    if (original != null) {
      final old = original._fields();
      fields.removeWhere((k, v) => jsonEncode(v) == jsonEncode(old[k]));
      if (brief != original.brief) {
        fields['casting_requirements'] = _fields()['casting_requirements'];
      }
    }
    return fields;
  }

  bool differsFrom(CastingDraft other) =>
      !listEquals(pending, other.pending) ||
      confirmed != other.confirmed ||
      changes(other).isNotEmpty;
}

/// Stores one reference file and tells where it is.
typedef CastingReferenceUploader =
    Future<CastingReferenceMedia> Function(PendingCastingReferenceMedia item);

/// A snapshot and its concurrency token must always travel together.
class CastingEditorSession {
  CastingEditorSession(
    this.client, {
    this.id,
    CastingReferenceUploader? upload,
  }) : _upload = upload;
  final SupabaseClient client;
  final String? id;
  final CastingReferenceUploader? _upload;
  String? _version;
  CastingDraft? _original;
  final _uploaded = <PendingCastingReferenceMedia, CastingReferenceMedia>{};

  Future<CastingReferenceMedia> _uploadOne(
    PendingCastingReferenceMedia item,
  ) async {
    final uploads = await uploadCastingReferenceMedia(
      supabase: client,
      ownerId: client.auth.currentUser?.id ?? '',
      items: [item],
      startIndex: _uploaded.length,
    );
    if (uploads.length != 1) throw StateError('Incomplete upload');
    return uploads.single;
  }

  Future<CastingDraft> load() async {
    if (id == null) return CastingDraft();
    final row = await client.rpc<Map<String, dynamic>>(
      'admin_get_casting_for_edit',
      params: {'p_casting_id': id},
    );
    final version = row['edit_version'];
    if (row['id'] != id || version is! String || version.isEmpty) {
      throw const FormatException('Incorrect casting snapshot');
    }
    final original = CastingDraft.fromRow(row);
    _version = version;
    _original = original;
    _uploaded.clear();
    return original.copy();
  }

  Future<void> save(CastingDraft d) async {
    if (d.title.trim().isEmpty ||
        !d.verified ||
        (id != null && _version == null)) {
      throw StateError('Incomplete casting');
    }
    final patch = d.changes(_original);
    if (d.pending.isNotEmpty) {
      // One file at a time, each remembered as soon as it is stored. If the
      // batch breaks in the middle, the next attempt sends only what is
      // still missing instead of storing the first files a second time.
      for (final item in d.pending) {
        if (_uploaded.containsKey(item)) continue;
        _uploaded[item] = await (_upload ?? _uploadOne)(item);
      }
      patch['reference_media'] = [
        ...d.existing,
        for (final item in d.pending) _uploaded[item]!.toJson(),
      ];
    }
    if (id == null) {
      await client.from('castings').insert({
        ...patch,
        'created_at': DateTime.now().toIso8601String(),
      });
    } else {
      if (patch.isEmpty) return;
      await client.rpc(
        'admin_update_casting',
        params: {
          'p_casting_id': id,
          'p_edit_version': _version,
          'p_changes': patch,
        },
      );
    }
    // A log transport failure must never prompt a second insert.
    try {
      await AdminActionLogService(client)
          .log(
            actionType: id == null ? 'casting_created' : 'casting_updated',
            title: id == null ? 'Кастинг создан' : 'Кастинг изменён',
            description: id == null ? d.description.trim() : '',
            targetTable: 'castings',
            targetId: id ?? '',
            targetText: d.title.trim(),
            status: id == null ? 'created' : 'updated',
            metadata: {'fields': patch.keys.toList()},
          )
          .timeout(const Duration(seconds: 5));
    } on Exception {
      // The write already succeeded. Audit logging is best effort.
    }
  }
}
