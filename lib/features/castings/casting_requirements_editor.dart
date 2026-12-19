import 'package:flutter/material.dart';

import '../../ui/brand/ui_constants.dart';
import '../../ui/brand/studio_theme.dart';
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
            Text(
              role.name,
              style: AppText.smallStrong.copyWith(color: context.studio.ink),
            ),
            for (final preferred in [false, true])
              if (role.rules.any((r) => r.preferred == preferred))
                Text(
                  role.rules
                          .where((r) => r.preferred == preferred)
                          .map((r) => r.describe(ru))
                          .join(' · ') +
                      (preferred ? (ru ? ' (пожелание)' : ' (preferred)') : ''),
                  style: AppText.small.copyWith(color: context.studio.muted),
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
      CastingRequirementsEditor(description: description, initial: initial),
);

class CastingRequirementsEditor extends StatefulWidget {
  const CastingRequirementsEditor({
    super.key,
    required this.description,
    required this.initial,
    this.onConfirm,
    this.onChange,
    this.unrestricted = false,
  });
  final ValueChanged<List<CastingRole>>? onConfirm;
  final VoidCallback? onChange;
  final bool unrestricted;
  final String description;
  final List<CastingRole> initial;
  @override
  State<CastingRequirementsEditor> createState() =>
      CastingRequirementsEditorState();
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

class CastingRequirementsEditorState extends State<CastingRequirementsEditor> {
  bool get ru => Localizations.localeOf(context).languageCode == 'ru';
  late final drafts = [for (final r in widget.initial) _Draft(r.name, r.rules)];
  final form = GlobalKey<FormState>();
  late bool unrestricted = widget.unrestricted;
  bool get inline => widget.onConfirm != null;
  void _finish(List<CastingRole> roles) {
    if (inline) {
      widget.onConfirm!(roles);
    } else {
      Navigator.pop(context, roles);
    }
  }

  void _change(VoidCallback mutation) {
    setState(() {
      mutation();
      error = null;
    });
    widget.onChange?.call();
  }

  String? notice;
  String? error;

  void confirm() {
    if (unrestricted) {
      _finish(<CastingRole>[]);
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
      _finish(roles);
    } on FormatException {
      setState(
        () => error = ru
            ? 'Укажите разные названия ролей и хотя бы один параметр для каждой или выберите «Без ограничений».'
            : 'Enter a unique name and a condition for each role, or choose No restrictions.',
      );
    }
  }

  Future<void> extract() async {
    if (drafts.isNotEmpty) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ru ? 'Заменить черновик?' : 'Replace draft?'),
          content: Text(
            ru
                ? 'Новые условия заменят текущий черновик.'
                : 'New conditions will replace the current draft.',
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
    try {
      final roles = localCastingDraft(widget.description, ru: ru);
      if (roles.isEmpty) throw const FormatException();
      _change(() {
        drafts
          ..clear()
          ..addAll(roles.map((r) => _Draft(r.name, r.rules)));
        unrestricted = false;
        error = null;
        notice = ru
            ? 'Это черновик. Сверьте роли, цифры и пожелания с описанием.'
            : 'Draft only. Check roles, numbers and preferences against the description.';
      });
    } on FormatException {
      setState(() {
        notice = null;
        error = ru
            ? 'Не удалось однозначно определить параметры. Введите их вручную.'
            : 'Unclear measurements. Enter them manually.';
      });
    }
  }

  InputDecoration _decoration(String label, {String? suffix}) {
    final c = context.studio;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: BorderSide(color: c.line),
    );
    return InputDecoration(
      labelText: label,
      suffixText: suffix,
      labelStyle: AppText.small.copyWith(color: c.muted),
      counterText: '',
      errorMaxLines: 3,
      contentPadding: const EdgeInsets.fromLTRB(12, 18, 8, 14),
      filled: true,
      fillColor: c.dark ? c.veil : c.paper,
      enabledBorder: border,
      border: border,
      focusedBorder: border.copyWith(borderSide: BorderSide(color: c.accent)),
    );
  }

  Widget _metric(_Draft draft, CastingField field) {
    final active = draft.fields[field]?.trim().isNotEmpty == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          initialValue: draft.fields[field] ?? '',
          maxLength: 96,
          style: AppText.body.copyWith(color: context.studio.ink),
          decoration: _decoration(
            field.label(ru),
            suffix: field == CastingField.age ? null : field.unit(ru),
          ),
          onChanged: (v) => _change(() {
            draft.fields[field] = v;
            if (v.trim().isEmpty) draft.preferred.remove(field);
          }),
          validator: (v) =>
              (v ?? '').trim().isNotEmpty &&
                  parseCastingRange(field, v!) == null
              ? '${ru ? 'От' : 'From'} ${field.low} ${ru ? 'до' : 'to'} ${field.high}'
              : null,
        ),
        if (active)
          CheckboxListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              ru ? 'Пожелание' : 'Preferred',
              style: AppText.caption.copyWith(color: context.studio.ink),
            ),
            value: draft.preferred.contains(field),
            onChanged: (v) => _change(() {
              if (v == true) {
                draft.preferred.add(field);
              } else {
                draft.preferred.remove(field);
              }
            }),
          ),
      ],
    );
  }

  Widget _inlineRole(_Draft draft) => Padding(
    key: ObjectKey(draft),
    padding: const EdgeInsets.only(top: 14, bottom: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextFormField(
                initialValue: draft.name,
                style: AppText.bodyStrong.copyWith(color: context.studio.ink),
                decoration: _decoration(ru ? 'Роль' : 'Role'),
                maxLength: 64,
                onChanged: (v) => _change(() => draft.name = v),
                validator: (v) => (v ?? '').trim().isEmpty
                    ? (ru ? 'Назовите роль' : 'Enter a role')
                    : null,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline_rounded),
              tooltip: ru ? 'Удалить роль' : 'Delete role',
              onPressed: () => _change(() => drafts.remove(draft)),
            ),
          ],
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, box) {
            final two =
                box.maxWidth >= 320 &&
                MediaQuery.textScalerOf(context).scale(14) < 17;
            return Wrap(
              spacing: 12,
              runSpacing: 14,
              children: [
                for (final field in [
                  CastingField.age,
                  CastingField.height,
                  CastingField.bust,
                  CastingField.waist,
                  CastingField.hips,
                  CastingField.shoe,
                ])
                  SizedBox(
                    key: ValueKey(field),
                    width: two ? (box.maxWidth - 12) / 2 : box.maxWidth,
                    child: _metric(draft, field),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );

  Widget _roleEditor(_Draft draft) => Container(
    key: ObjectKey(draft),
    margin: const EdgeInsets.only(top: 14),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      border: Border.all(color: context.studio.line),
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
                onChanged: (v) => _change(() => draft.name = v),
                maxLength: 64,
                validator: (v) => (v ?? '').trim().isEmpty
                    ? (ru ? 'Назовите роль' : 'Enter a role')
                    : null,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: ru ? 'Удалить роль' : 'Delete role',
              onPressed: () => _change(() => drafts.remove(draft)),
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
                        onChanged: (v) =>
                            _change(() => draft.fields[field] = v),
                        validator: (v) =>
                            parseCastingRange(field, v ?? '') == null
                            ? '${ru ? 'Укажите значения' : 'Enter values'}: ${field.low}–${field.high}'
                            : null,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      tooltip: ru ? 'Убрать параметр' : 'Remove condition',
                      onPressed: () => _change(() {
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
                  onChanged: (value) => _change(() {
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
                  onPressed: () => _change(() => draft.fields[field] = ''),
                ),
          ],
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final hasText = widget.description.trim().isNotEmpty;
    final formContent = Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasText) ...[
            if (inline)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  widget.description,
                  style: AppText.small.copyWith(color: context.studio.muted),
                ),
              )
            else
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  ru ? 'Посмотреть описание' : 'View description',
                  style: AppText.small.copyWith(color: context.studio.ink),
                ),
                children: [SelectableText(widget.description)],
              ),
            OutlinedButton.icon(
              onPressed: extract,
              icon: const Icon(Icons.text_snippet_outlined, size: 18),
              label: Text(ru ? 'Разобрать на устройстве' : 'Parse locally'),
            ),
          ],
          if (notice != null)
            Text(
              notice!,
              style: AppText.smallStrong.copyWith(color: context.studio.ink),
            ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(ru ? 'Без ограничений' : 'No restrictions'),
            value: unrestricted,
            onChanged: (v) => _change(() {
              unrestricted = v == true;
              error = null;
            }),
          ),
          if (!unrestricted) ...[
            Text(
              ru
                  ? 'Укажите точное число, диапазон или список: 170, 170–175, от 170, до 175, 38 / 40. Возраст — в полных годах на дату отклика.'
                  : 'Enter a value, range or list: 170, 170–175, from 170, up to 175, 38 / 40. Age in years on the application date.',
              style: AppText.small.copyWith(color: context.studio.ink),
            ),
            for (final draft in drafts)
              if (inline) _inlineRole(draft) else _roleEditor(draft),
            if (drafts.length < 12)
              TextButton.icon(
                onPressed: () => _change(() {
                  drafts.add(
                    _Draft(drafts.isEmpty ? (ru ? 'Модель' : 'Model') : ''),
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
    );
    if (inline) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          formContent,
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                error!,
                style: AppText.small.copyWith(color: context.studio.accent),
              ),
            ),
        ],
      );
    }
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 20),
      contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      title: Text(
        ru ? 'Требования к участникам' : 'Participant requirements',
        style: AppText.bodyStrong.copyWith(color: context.studio.ink),
      ),
      scrollable: true,
      content: SizedBox(width: 520, child: formContent),
      actions: [
        if (error != null)
          Text(
            error!,
            style: AppText.small.copyWith(color: context.studio.accent),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(ru ? 'Отмена' : 'Cancel'),
        ),
        FilledButton(
          onPressed: confirm,
          child: Text(ru ? 'Подтвердить' : 'Confirm'),
        ),
      ],
    );
  }
}
