import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/supabase_provider.dart';
import '../../ui/brand/ui_constants.dart';
import 'casting_requirements.dart';
import 'casting_requirements_parser.dart';

class CastingRequirementsView extends StatelessWidget {
  const CastingRequirementsView({super.key, required this.roles});
  final List<CastingRole> roles;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final role in roles) ...[
            Text(role.name, style: AppText.smallStrong),
            for (final preferred in [false, true])
              if (role.rules.any((r) => r.preferred == preferred))
                Text(
                  role.rules
                          .where((r) => r.preferred == preferred)
                          .map((r) => r.describe(ru))
                          .join(' · ') +
                      (preferred ? (ru ? ' (пожелание)' : ' (preferred)') : ''),
                  style: AppText.small.copyWith(color: Tokens.textSecondary),
                ),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

Future<List<CastingRole>?> editCastingRequirements(
  BuildContext context, {
  required String description,
  List<CastingRole> initial = const [],
}) => showDialog<List<CastingRole>>(
  context: context,
  barrierDismissible: false,
  builder: (_) =>
      _RequirementsEditor(description: description, initial: initial),
);

class _RequirementsEditor extends ConsumerStatefulWidget {
  const _RequirementsEditor({required this.description, required this.initial});
  final String description;
  final List<CastingRole> initial;
  @override
  ConsumerState<_RequirementsEditor> createState() => _EditorState();
}

class _Draft {
  _Draft(String title, [List<CastingRule> rules = const []]) : name = title {
    for (final r in rules) {
      fields[r.field] = editableRange(r);
      if (r.preferred) preferred.add(r.field);
    }
  }

  String name;
  final fields = <CastingField, String>{};
  final preferred = <CastingField>{};

  CastingRole build() {
    final rules = <CastingRule>[];
    for (final entry in fields.entries) {
      if (entry.value.trim().isEmpty) continue;
      final rule = parseCastingRange(
        entry.key,
        entry.value,
        preferred: preferred.contains(entry.key),
      );
      if (rule == null) throw const FormatException('Invalid range');
      rules.add(rule);
    }
    return CastingRole(name.trim(), rules);
  }
}

class _EditorState extends ConsumerState<_RequirementsEditor> {
  bool get ru => Localizations.localeOf(context).languageCode == 'ru';
  late final drafts = [for (final r in widget.initial) _Draft(r.name, r.rules)];
  final form = GlobalKey<FormState>();
  bool busy = false;
  bool unrestricted = false;
  String? notice;
  String? error;

  void confirm() {
    if (busy) return;
    if (unrestricted) {
      Navigator.pop(context, <CastingRole>[]);
      return;
    }
    if (!form.currentState!.validate()) {
      setState(
        () => error = ru
            ? 'Проверьте выделенные поля'
            : 'Check highlighted fields',
      );
      return;
    }
    try {
      final roles = CastingRole.parse(
        drafts.map((d) => d.build().toJson()).toList(),
      );
      if (roles.isEmpty) throw const FormatException();
      Navigator.pop(context, roles);
    } on FormatException {
      setState(
        () => error = ru
            ? 'Укажите разные названия ролей и хотя бы один параметр для каждой или выберите «Без ограничений».'
            : 'Enter a unique name and a condition for each role, or choose No restrictions.',
      );
    }
  }

  Future<void> extract(bool ai) async {
    if (busy) return;
    if (drafts.isNotEmpty || ai) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            ai
                ? (ru ? 'Разобрать с ИИ?' : 'Extract with AI?')
                : (ru ? 'Заменить черновик?' : 'Replace draft?'),
          ),
          content: Text(
            [
              if (ai)
                ru
                    ? 'Описание и дополнительные сведения кастинга будут отправлены в OpenAI. Уберите личные данные и контакты из текста.'
                    : 'The casting description and extra information will be sent to OpenAI. Remove personal and contact details first.',
              if (drafts.isNotEmpty)
                ru
                    ? 'Новые условия заменят текущий черновик.'
                    : 'New conditions will replace the current draft.',
            ].join('\n'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(ru ? 'Отмена' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(ru ? 'Продолжить' : 'Continue'),
            ),
          ],
        ),
      );
      if (!mounted || accepted != true) return;
    }
    setState(() {
      busy = true;
      error = notice = null;
    });
    try {
      List<CastingRole> roles;
      String? warning;
      if (ai) {
        final response = await ref
            .read(supabaseProvider)
            .functions
            .invoke(
              'casting-requirements',
              body: {'description': widget.description},
            )
            .timeout(const Duration(seconds: 35));
        roles = CastingRole.parse(response.data['roles']);
        if (response.data['review'] == true) {
          warning = ru
              ? 'В тексте есть неоднозначные или неподдерживаемые условия.'
              : 'Some conditions are ambiguous or unsupported.';
        }
      } else {
        roles = localCastingDraft(widget.description, ru: ru);
      }
      if (!mounted) return;
      if (roles.isEmpty) throw const FormatException();
      setState(() {
        drafts
          ..clear()
          ..addAll(roles.map((r) => _Draft(r.name, r.rules)));
        unrestricted = false;
        notice = [
          if (warning != null) warning,
          ru
              ? 'Это черновик. Сверьте роли, цифры и пожелания с описанием.'
              : 'Draft only. Check roles, numbers and preferences against the description.',
        ].join(' ');
      });
    } catch (e) {
      if (!mounted) return;
      setState(
        () => error = e is FormatException || !ai
            ? (ru
                  ? 'Не удалось однозначно определить параметры. Введите их вручную.'
                  : 'Unclear measurements. Enter them manually.')
            : (ru
                  ? 'ИИ недоступен. Используйте местный разбор или заполните вручную.'
                  : 'AI unavailable. Try local parsing or manual entry.'),
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget roleEditor(_Draft draft) => Container(
    key: ObjectKey(draft),
    margin: const EdgeInsets.only(top: 14),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: Tokens.border),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextFormField(
                initialValue: draft.name,
                decoration: InputDecoration(labelText: ru ? 'Роль' : 'Role'),
                onChanged: (v) => draft.name = v,
                maxLength: 64,
                validator: (v) => (v ?? '').trim().isEmpty
                    ? (ru ? 'Назовите роль' : 'Enter a role')
                    : null,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: ru ? 'Удалить роль' : 'Delete role',
              onPressed: () => setState(() => drafts.remove(draft)),
            ),
          ],
        ),
        for (final field in CastingField.values)
          if (draft.fields.containsKey(field))
            Column(
              key: ValueKey(field),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        initialValue: draft.fields[field],
                        maxLength: 96,
                        decoration: InputDecoration(
                          counterText: '',
                          labelText: field.label(ru),
                          suffixText: field == CastingField.age
                              ? null
                              : field.unit(ru),
                          errorMaxLines: 2,
                        ),
                        onChanged: (v) => draft.fields[field] = v,
                        validator: (v) =>
                            parseCastingRange(field, v ?? '') == null
                            ? '${ru ? 'Укажите значения' : 'Enter values'}: ${field.low}–${field.high}'
                            : null,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: ru ? 'Убрать параметр' : 'Remove condition',
                      onPressed: () => setState(() {
                        draft.fields.remove(field);
                        draft.preferred.remove(field);
                      }),
                    ),
                  ],
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(ru ? 'Только пожелание' : 'Preference only'),
                  value: draft.preferred.contains(field),
                  onChanged: (value) => setState(() {
                    if (value == true) {
                      draft.preferred.add(field);
                    } else {
                      draft.preferred.remove(field);
                    }
                  }),
                ),
              ],
            ),
        Wrap(
          spacing: 6,
          children: [
            for (final field in CastingField.values)
              if (!draft.fields.containsKey(field))
                ActionChip(
                  label: Text('+ ${field.label(ru)}'),
                  onPressed: () => setState(() => draft.fields[field] = ''),
                ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final hasText = widget.description.trim().isNotEmpty;
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 20),
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      title: Text(
        ru ? 'Требования к участникам' : 'Participant requirements',
        style: AppText.bodyStrong,
      ),
      scrollable: true,
      content: SizedBox(
        width: 520,
        child: AbsorbPointer(
          absorbing: busy,
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (hasText) ...[
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(
                      ru ? 'Посмотреть описание' : 'View description',
                      style: AppText.small,
                    ),
                    children: [SelectableText(widget.description)],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => extract(false),
                        icon: const Icon(Icons.text_snippet_outlined, size: 18),
                        label: Text(
                          ru ? 'Разобрать на устройстве' : 'Parse locally',
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => extract(true),
                        icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                        label: Text(ru ? 'Разобрать с ИИ' : 'Extract with AI'),
                      ),
                    ],
                  ),
                ],
                if (busy) const LinearProgressIndicator(),
                if (notice != null) Text(notice!, style: AppText.smallStrong),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(ru ? 'Без ограничений' : 'No restrictions'),
                  value: unrestricted,
                  onChanged: (v) => setState(() {
                    unrestricted = v == true;
                    error = null;
                  }),
                ),
                if (!unrestricted) ...[
                  Text(
                    ru
                        ? 'Укажите точное число, диапазон или список: 170, 170–175, от 170, до 175, 38 / 40. Возраст — в полных годах на дату отклика.'
                        : 'Enter a value, range or list: 170, 170–175, from 170, up to 175, 38 / 40. Age in years on the application date.',
                    style: AppText.small,
                  ),
                  for (final draft in drafts) roleEditor(draft),
                  if (drafts.length < 12)
                    TextButton.icon(
                      onPressed: () => setState(() {
                        drafts.add(
                          _Draft(
                            drafts.isEmpty ? (ru ? 'Модель' : 'Model') : '',
                          ),
                        );
                        error = null;
                      }),
                      icon: const Icon(Icons.add),
                      label: Text(ru ? 'Добавить роль' : 'Add role'),
                    ),
                ] else if (drafts.isNotEmpty)
                  Text(
                    ru
                        ? 'При подтверждении условия для всех ролей будут удалены.'
                        : 'Confirming removes conditions for all roles.',
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        if (error != null)
          Text(error!, style: AppText.small.copyWith(color: Tokens.accent)),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(ru ? 'Отмена' : 'Cancel'),
        ),
        FilledButton(
          onPressed: busy ? null : confirm,
          child: Text(ru ? 'Подтвердить' : 'Confirm'),
        ),
      ],
    );
  }
}
