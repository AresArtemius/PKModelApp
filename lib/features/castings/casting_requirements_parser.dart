import 'casting_requirements.dart';

/// Numeric syntax shared by the editor and conservative offline extraction.
/// Do not infer roles from demographics, pictures or an unlabelled number.
CastingRule? parseCastingRange(
  CastingField field,
  String input, {
  bool preferred = false,
}) {
  final text = input.trim().toLowerCase().replaceAll(RegExp(r'[–—]'), '-');
  if (text.isEmpty) return null;
  final list = RegExp(r'^\d{1,3}(?:\s*[,/]\s*\d{1,3})+$');
  final range = RegExp(
    r'^(?:от\s*|from\s*)?(\d{1,3})\s*(?:-|до|to)\s*(\d{1,3})$',
  );
  final lower = RegExp(r'^(?:от|from|>=|≥)\s*(\d{1,3})$');
  final upper = RegExp(r'^(?:до|up to|<=|≤)\s*(\d{1,3})$');
  int? min, max;
  var values = <int>[];
  if (list.hasMatch(text)) {
    values = text.split(RegExp(r'\s*[,/]\s*')).map(int.parse).toList();
  } else if (range.firstMatch(text) case final match?) {
    min = int.parse(match[1]!);
    max = int.parse(match[2]!);
  } else if (lower.firstMatch(text) case final match?) {
    min = int.parse(match[1]!);
  } else if (upper.firstMatch(text) case final match?) {
    max = int.parse(match[1]!);
  } else if (RegExp(r'^\d{1,3}$').hasMatch(text)) {
    min = max = int.parse(text);
  } else {
    return null;
  }
  final result = CastingRule(
    field,
    min: min,
    max: max,
    values: values,
    preferred: preferred,
  );
  return result.valid ? result : null;
}

String editableRange(CastingRule rule) => rule.values.isNotEmpty
    ? rule.values.join(' / ')
    : rule.min == rule.max
    ? '${rule.min}'
    : rule.min == null
    ? '≤${rule.max}'
    : rule.max == null
    ? '≥${rule.min}'
    : '${rule.min}–${rule.max}';

List<CastingRole> localCastingDraft(String text, {required bool ru}) {
  const aliases = {
    CastingField.height: 'рост|height',
    CastingField.bust: 'обхват груди|грудь|ог|bust',
    CastingField.waist: 'обхват талии|талия|waist',
    CastingField.hips: 'обхват б[её]дер|б[её]дра|об|hips',
    CastingField.shoe: 'размер обуви|обувь|shoe size',
    CastingField.age: 'возраст|age',
  };
  final groups = text.trim().split(
    RegExp(r'(?=^(?:роль|role)\s*:)', multiLine: true, caseSensitive: false),
  );
  final result = <CastingRole>[];
  for (final group in groups) {
    final header = RegExp(
      r'^(?:роль|role)\s*:\s*([^\n,;]+)',
      caseSensitive: false,
    ).firstMatch(group);
    final rules = <CastingRule>[];
    for (final entry in aliases.entries) {
      final re = RegExp(
        r'(?:^|[\s,;])(?:(желательно|предпочтительно|preferred)\s+)?(?:'
        '${entry.value}'
        r')\s*[:=]?\s*((?:от|до|from|up to|≥|≤)?\s*\d{1,3}(?:\s*(?:[-–—/]|до|to)\s*\d{1,3})*)'
        r'\s*(?:см|cm|лет|года?|years?)?(?=\s*(?:$|[,;\n]|\.(?!\d)))',
        caseSensitive: false,
        multiLine: true,
      );
      final hits = re.allMatches(group).toList();
      if (hits.length > 1) {
        throw const FormatException('Several ranges for one field');
      }
      if (hits.isEmpty) continue;
      final rule = parseCastingRange(
        entry.key,
        hits.single[2]!,
        preferred: hits.single[1] != null,
      );
      if (rule == null) throw const FormatException('Ambiguous range');
      rules.add(rule);
    }
    if (rules.isEmpty) continue;
    final name = header?[1]?.trim() ?? (ru ? 'Модель' : 'Model');
    result.add(CastingRole(name, rules));
  }
  return CastingRole.parse(result.map((r) => r.toJson()).toList());
}
