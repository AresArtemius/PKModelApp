import 'casting_project_stage.dart';
import 'casting_reference_media.dart';
import 'casting_requirements.dart';

class CastingModel {
  const CastingModel({
    required this.id,
    required this.title,
    required this.description,
    required this.rights,
    required this.fee,
    required this.datesText,
    required this.projectStage,
    required this.referenceMedia,
    this.extraInfo = '',
    this.roles = const [],
    this.requirementsVersion,
    this.awaitingReview = false,
    this.invalidRequirements = false,
  });

  final String id;
  final String title;
  final String description;
  final String rights;
  final String fee;
  final String datesText;
  final CastingProjectStage projectStage;
  bool get acceptsResponses =>
      projectStage == CastingProjectStage.acceptingApplications;
  final List<CastingReferenceMedia> referenceMedia;

  /// «Дополнительная информация» (free text, optional).
  final String extraInfo;
  final List<CastingRole> roles;
  final String? requirementsVersion;
  final bool awaitingReview;
  final bool invalidRequirements;

  factory CastingModel.fromMap(Map<String, dynamic> map) {
    final id = (map['id'] ?? '').toString();
    final title = (map['title'] ?? '').toString();
    final description = (map['description'] ?? '').toString();
    final rights = (map['rights'] ?? '').toString();
    final fee = (map['fee'] ?? '').toString();
    final datesText = _datesToText(map['dates']);
    // Older installations had no stage and accepted responses by default.
    final projectStage = map.containsKey('project_stage')
        ? castingProjectStageFromString(map['project_stage']?.toString())
        : CastingProjectStage.acceptingApplications;
    final referenceMedia = _referenceMediaFromValue(map['reference_media']);
    // A database without the requirements schema returns no such column:
    // responses stay open there, as they were before this schema existed.
    final hasRequirementsSchema = map.containsKey('casting_requirements');
    final raw = map['casting_requirements'];
    final version = map['requirements_version']?.toString();
    var roles = const <CastingRole>[];
    var invalid = false;
    if (raw != null) {
      try {
        roles = CastingRole.parse(raw);
        invalid = version == null || version.isEmpty;
      } on FormatException {
        invalid = true;
      }
    }

    return CastingModel(
      id: id,
      title: title,
      description: description,
      rights: rights,
      fee: fee,
      datesText: datesText,
      projectStage: projectStage,
      referenceMedia: referenceMedia,
      extraInfo: (map['extra_info'] ?? '').toString().trim(),
      roles: roles,
      requirementsVersion: version,
      awaitingReview: hasRequirementsSchema && raw == null,
      invalidRequirements: invalid,
    );
  }
}

List<CastingReferenceMedia> _referenceMediaFromValue(dynamic value) {
  if (value is! List) return const <CastingReferenceMedia>[];
  return value
      .whereType<Map>()
      .map(
        (item) =>
            CastingReferenceMedia.fromJson(Map<String, dynamic>.from(item)),
      )
      .where((item) => item.url.trim().isNotEmpty)
      .toList(growable: false);
}

String _datesToText(dynamic datesRaw) {
  if (datesRaw == null) return '';
  if (datesRaw is List) {
    final parts = <String>[];
    for (final x in datesRaw) {
      final s = x?.toString().trim() ?? '';
      if (s.isNotEmpty) parts.add(s.length >= 10 ? s.substring(0, 10) : s);
    }
    return parts.join(', ');
  }
  final s = datesRaw.toString().trim();
  if (s.isEmpty) return '';
  return s.length >= 10 ? s.substring(0, 10) : s;
}
