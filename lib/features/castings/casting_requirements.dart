import '../profile/profile_model.dart';

enum CastingField {
  height('height', 'Рост', 'Height', 30, 220),
  bust('bust', 'Обхват груди', 'Bust', 10, 200),
  waist('waist', 'Талия', 'Waist', 10, 200),
  hips('hips', 'Бёдра', 'Hips', 10, 200),
  shoe('shoe_size', 'Размер обуви', 'Shoe size', 1, 70),
  age('age', 'Возраст', 'Age', 0, 99);

  const CastingField(this.key, this.ru, this.en, this.low, this.high);
  final String key, ru, en;
  final int low, high;
  String label(bool russian) => russian ? ru : en;
  String completeLabel(bool russian) {
    if (!russian) {
      return this == age ? 'Add birth date' : 'Add ${en.toLowerCase()}';
    }
    return switch (this) {
      CastingField.height => 'Указать рост',
      CastingField.bust => 'Указать обхват груди',
      CastingField.waist => 'Указать обхват талии',
      CastingField.hips => 'Указать обхват бёдер',
      CastingField.shoe => 'Указать размер обуви',
      CastingField.age => 'Указать дату рождения',
    };
  }

  String unit(bool russian) => switch (this) {
    CastingField.age => russian ? ' лет' : ' yr',
    CastingField.shoe => '',
    _ => russian ? ' см' : ' cm',
  };

  int? read(MyProfileState p, DateTime today) {
    if (this == age) {
      // As in the database, use the birth date, not the cached age.
      final birth = DateTime.tryParse(p.birthDate.trim());
      if (birth == null) return null;
      final birthday =
          today.month * 100 + today.day >= birth.month * 100 + birth.day;
      final years = today.year - birth.year - (birthday ? 0 : 1);
      return years >= 0 ? years : null;
    }
    final value = switch (this) {
      CastingField.height => p.height,
      CastingField.bust => p.bust,
      CastingField.waist => p.waist,
      CastingField.hips => p.hips,
      CastingField.shoe => p.shoeSize,
      CastingField.age => throw StateError('Expected a measurement'),
    };
    return value > 0 ? value : null;
  }
}

class CastingRule {
  const CastingRule(
    this.field, {
    this.min,
    this.max,
    this.values = const [],
    this.preferred = false,
  });
  final CastingField field;
  final int? min, max;
  final List<int> values;
  final bool preferred;

  bool get valid {
    bool within(int n) => n >= field.low && n <= field.high;
    if (values.isNotEmpty) {
      return min == null &&
          max == null &&
          values.length <= 20 &&
          values.toSet().length == values.length &&
          values.every(within);
    }
    return (min != null || max != null) &&
        within(min ?? field.low) &&
        within(max ?? field.high) &&
        (min ?? field.low) <= (max ?? field.high);
  }

  bool accepts(int? n) =>
      n != null &&
      (values.isNotEmpty
          ? values.contains(n)
          : n >= (min ?? field.low) && n <= (max ?? field.high));

  String describe(bool ru) {
    final range = values.isNotEmpty
        ? values.join(' / ')
        : min == max
        ? '$min'
        : min == null
        ? '${ru ? 'до' : 'up to'} $max'
        : max == null
        ? '${ru ? 'от' : 'from'} $min'
        : '$min–$max';
    return '${field.label(ru)}: $range${field.unit(ru)}';
  }

  Map<String, dynamic> toJson() => {
    'field': field.key,
    'min': min,
    'max': max,
    'values': values,
    'preferred': preferred,
  };

  factory CastingRule.fromJson(Map raw) {
    final field = CastingField.values
        .where((f) => f.key == raw['field'])
        .firstOrNull;
    if (field == null ||
        raw.length != 5 ||
        !raw.containsKey('min') ||
        !raw.containsKey('max') ||
        raw['preferred'] is! bool ||
        raw['values'] is! List ||
        (raw['min'] != null && raw['min'] is! int) ||
        (raw['max'] != null && raw['max'] is! int) ||
        (raw['values'] as List).any((v) => v is! int)) {
      throw const FormatException('Unknown casting condition');
    }
    final rule = CastingRule(
      field,
      min: raw['min'],
      max: raw['max'],
      values: List<int>.from(raw['values']),
      preferred: raw['preferred'],
    );
    if (!rule.valid) throw const FormatException('Invalid casting condition');
    return rule;
  }
}

class CastingRole {
  const CastingRole(this.name, this.rules);
  final String name;
  final List<CastingRule> rules;

  Map<String, dynamic> toJson() => {
    'name': name,
    'rules': rules.map((r) => r.toJson()).toList(),
  };

  static List<CastingRole> parse(Object? raw) {
    if (raw is! List || raw.length > 12) {
      throw const FormatException('Invalid roles');
    }
    final names = <String>{};
    return raw
        .map((item) {
          if (item is! Map ||
              item.length != 2 ||
              item['name'] is! String ||
              item['rules'] is! List) {
            throw const FormatException('Invalid role');
          }
          final name = item['name'] as String;
          final rules = <CastingRule>[];
          if (name.isEmpty ||
              name.trim() != name ||
              name.length > 64 ||
              name.contains(RegExp(r'[\r\n\t]')) ||
              !names.add(name.toLowerCase())) {
            throw const FormatException('Invalid role name');
          }
          for (final row in item['rules']) {
            if (row is! Map) throw const FormatException('Invalid condition');
            final rule = CastingRule.fromJson(row);
            if (rules.any((r) => r.field == rule.field)) {
              throw const FormatException('Duplicate field');
            }
            rules.add(rule);
          }
          if (rules.isEmpty) throw const FormatException('Empty role');
          return CastingRole(name, rules);
        })
        .toList(growable: false);
  }

  RoleMatch match(MyProfileState profile, {DateTime? today}) {
    final date = (today ?? DateTime.now()).toUtc();
    final failures = <RuleFailure>[];
    for (final rule in rules) {
      if (rule.preferred) continue;
      final actual = rule.field.read(profile, date);
      if (!rule.accepts(actual)) failures.add((rule: rule, actual: actual));
    }
    return RoleMatch(name, failures);
  }
}

typedef RuleFailure = ({CastingRule rule, int? actual});

class RoleMatch {
  const RoleMatch(this.role, this.failures);
  final String role;
  final List<RuleFailure> failures;
  bool get eligible => failures.isEmpty;
  bool get mismatch => failures.any((f) => f.actual != null);
  String reason(bool ru) => failures
      .map((f) {
        final field = f.rule.field;
        if (f.actual == null) {
          return '${ru ? 'Нет данных' : 'Missing'}: ${field.label(ru).toLowerCase()}';
        }
        final value = '${f.actual}${field.unit(ru)}';
        return '${f.rule.describe(ru)} · ${ru ? 'в анкете' : 'profile'}: $value';
      })
      .join('\n');
}
