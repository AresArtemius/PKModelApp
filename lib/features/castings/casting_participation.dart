import 'package:flutter/material.dart';

import '../../ui/brand/brand_theme.dart';
import '../profile/profile_model.dart';
import 'casting_response_status.dart';
import 'casting_model.dart';
import 'casting_requirements.dart';

typedef Candidate = ({
  String id,
  String name,
  CastingResponseStatus? status,
  List<RoleMatch> matches,
});

extension CandidateEligibility on Candidate {
  List<String> get roles =>
      matches.where((r) => r.eligible).map((r) => r.role).toList();
  bool get eligible => matches.isEmpty || matches.any((m) => m.eligible);
}

class CastingParticipation {
  const CastingParticipation(this.entries, {this.blocked = false});
  final bool blocked;

  factory CastingParticipation.forUser(
    String userId,
    List<MyProfileState> profiles,
    Map<String, CastingResponseStatus> statuses, {
    CastingModel? casting,
  }) {
    final entries = <Candidate>[];
    final seen = <String>{};
    for (final p in profiles) {
      final id = p.id.trim();
      if (p.userId != userId || id.isEmpty || !seen.add(id)) continue;
      entries.add((
        id: id,
        name: p.fullName.trim(),
        status: statuses[id],
        matches: [
          if (statuses[id] == null &&
              casting != null &&
              casting.acceptsResponses)
            for (final role in casting.roles) role.match(p),
        ],
      ));
    }
    return CastingParticipation(
      entries,
      blocked:
          casting?.awaitingReview == true ||
          casting?.invalidRequirements == true,
    );
  }

  final List<Candidate> entries;
  List<Candidate> get available => blocked
      ? const []
      : entries
            .where((e) => e.status == null && e.eligible)
            .toList(growable: false);
  int get count => entries.where((e) => e.status != null).length;

  String name(Candidate entry, bool ru) => entry.name.isNotEmpty
      ? entry.name
      : '${ru ? 'Анкета' : 'Profile'} ${entries.indexOf(entry) + 1}';

  String summary(bool ru) {
    final invited = entries.any(
      (e) => e.status == CastingResponseStatus.invited,
    );
    if (invited) {
      return ru
          ? 'Участвуют $count из ${entries.length}'
          : 'Participating: $count of ${entries.length}';
    }
    return ru
        ? 'Подано $count из ${entries.length}'
        : 'Submitted: $count of ${entries.length}';
  }

  Color get badgeColor => entries.length == 1 && entries.single.status != null
      ? castingResponseStatusColor(entries.single.status!)
      : BrandTheme.textDark;
  String badge(bool ru) => entries.length == 1
      ? decisionLabel(entries.single.status, ru)
      : summary(ru);
}

String decisionLabel(CastingResponseStatus? status, bool ru) =>
    switch (status) {
      null => ru ? 'Нет отклика' : 'Not submitted',
      CastingResponseStatus.submitted => ru ? 'Отправлено' : 'Submitted',
      CastingResponseStatus.viewed => ru ? 'Просмотрено' : 'Viewed',
      CastingResponseStatus.shortlist => ru ? 'В шорт-листе' : 'Shortlisted',
      CastingResponseStatus.callback =>
        ru ? 'Приглашение на пробы' : 'Callback',
      CastingResponseStatus.approved => ru ? 'Утверждено' : 'Approved',
      CastingResponseStatus.reserve => ru ? 'В резерве' : 'On reserve',
      CastingResponseStatus.invited => ru ? 'Приглашение' : 'Invited',
      CastingResponseStatus.rejected => ru ? 'Отказ' : 'Not selected',
    };
