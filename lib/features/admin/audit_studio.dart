import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import 'audit_log.dart';
import 'admin_shell_v2.dart';

bool _ru(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ru';
String _day(DateTime date, bool ru) => DateFormat(
  ru ? 'd MMMM y' : 'MMM d, y',
  ru ? 'ru' : 'en',
).format(date.toLocal());
String _time(DateTime date) => DateFormat.Hm('en').format(date.toLocal());
String auditStamp(DateTime date, bool ru) =>
    '${_day(date, ru)} · ${_time(date)}';

class AuditScopes extends StatelessWidget {
  const AuditScopes({
    super.key,
    required this.data,
    required this.active,
    required this.onSelect,
  });
  final AuditLogData data;
  final AuditLogScope active;
  final ValueChanged<AuditLogScope> onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Container(
      padding: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 4,
        children: [
          for (final source in AuditLogScope.values)
            _tab(context, source, switch (source) {
              AuditLogScope.profile => data.profileLogs?.length,
              AuditLogScope.admin => data.adminLogs?.length,
              AuditLogScope.all => data.items.length,
            }),
        ],
      ),
    );
  }

  Widget _tab(BuildContext context, AuditLogScope source, int? count) {
    final c = context.studio;
    final selected = source == active;
    final color = selected ? c.accent : c.muted;
    return Semantics(
      selected: selected,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              width: 2,
              color: selected ? c.accent : Colors.transparent,
            ),
          ),
        ),
        child: TextButton(
          style: TextButton.styleFrom(
            foregroundColor: color,
            padding: const EdgeInsets.symmetric(horizontal: 3),
            minimumSize: const Size(44, 44),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          onPressed: () => onSelect(source),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                auditSource(source, _ru(context)),
                style: AppText.smallStrong.copyWith(color: color),
              ),
              const SizedBox(width: 5),
              Text(
                count?.toString() ?? '—',
                style: AppText.caption.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class AuditRow extends StatelessWidget {
  const AuditRow({
    super.key,
    required this.entry,
    required this.groupStart,
    required this.active,
    required this.checked,
    required this.onTap,
  });
  final AuditLogItem entry;
  final bool groupStart, active;
  final bool? checked;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = _ru(context);
    final date = entry.createdAt;
    final stamp = Text(
      date == null ? '—' : _time(date),
      style: AppText.caption.copyWith(
        color: c.muted,
        fontFeatures: [const FontFeature.tabularFigures()],
      ),
    );
    final compact = MediaQuery.textScalerOf(context).scale(14) > 18;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (groupStart)
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 3),
            child: Text(
              (date != null ? _day(date, ru) : (ru ? 'Без даты' : 'Undated'))
                  .toUpperCase(),
              style: AppText.caption.copyWith(
                letterSpacing: .9,
                fontWeight: FontWeight.w600,
                color: c.muted,
              ),
            ),
          )
        else
          Divider(height: 1, color: c.line),
        Semantics(
          selected: active,
          child: Material(
            color: active || checked == true ? c.highlight : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: EdgeInsets.symmetric(
                  vertical: 14,
                  horizontal: active || checked == true ? 10 : 0,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!compact)
                            Padding(
                              padding: const EdgeInsets.only(top: 3, right: 12),
                              child: stamp,
                            ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (compact) stamp,
                                Text(
                                  entry.headline(ru),
                                  style: AppText.bodyStrong.copyWith(
                                    color: c.ink,
                                    height: 1.28,
                                    letterSpacing: -.25,
                                  ),
                                ),

                                if (entry.relatedText.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Text(
                                      entry.relatedText,
                                      style: AppText.small.copyWith(
                                        color: c.ink,
                                        height: 1.32,
                                      ),
                                    ),
                                  ),
                                if (entry.displayActor.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 3),
                                    child: Text(
                                      entry.displayActor,
                                      style: AppText.small.copyWith(
                                        color: c.muted,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                if (entry.status.isNotEmpty)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: _Status(entry),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (checked != null)
                      Checkbox(
                        value: checked,
                        activeColor: c.accent,
                        checkColor: c.paper,
                        onChanged: onTap == null ? null : (_) => onTap!(),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(left: 4),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 19,
                          color: active ? c.accent : c.muted,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(this.entry);
  final AuditLogItem entry;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final (icon, color) = switch (entry.status) {
      'read' || 'delivered' => (Icons.done_all_rounded, c.success),
      'approved' ||
      'resolved' ||
      'completed' ||
      'selected' => (Icons.check_circle_outline_rounded, c.success),
      'client_viewed' || 'viewed' => (Icons.visibility_outlined, c.accent),
      'failed' ||
      'partial' ||
      'rejected' ||
      'suspended' => (Icons.error_outline_rounded, c.accent),
      _ => (Icons.circle_outlined, c.muted),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            entry.statusLabel(_ru(context)),
            style: AppText.smallStrong.copyWith(fontSize: 13, color: color),
          ),
        ),
      ],
    );
  }
}

class AuditDetails extends StatelessWidget {
  const AuditDetails({super.key, required this.entry, required this.sheet});
  final AuditLogItem entry;
  final bool sheet;
  @override
  Widget build(BuildContext context) {
    final e = entry;
    final c = context.studio;
    final ru = _ru(context);
    final status = e.statusLabel(ru);
    final steps = <(String, String)>[
      if (e.hasTransition) ...[
        (ru ? 'Было' : 'Before', e.statusLabel(ru, e.previous)),
        (ru ? 'Стало' : 'After', e.statusLabel(ru, e.next)),
      ] else if (!e.isAdminAction &&
          ['invite', 'message'].contains(e.actionType)) ...[
        if (e.createdAt != null)
          (ru ? 'Создано' : 'Created', auditStamp(e.createdAt!, ru)),
        if (e.deliveredAt != null)
          (ru ? 'Доставлено' : 'Delivered', auditStamp(e.deliveredAt!, ru)),
        if (e.readAt != null)
          (ru ? 'Прочитано' : 'Read', auditStamp(e.readAt!, ru)),
      ],
    ];
    final showStatus =
        status.isNotEmpty &&
        !(e.hasTransition && e.next == e.status) &&
        !steps.any((v) => v.$1 == status);
    Widget field(String name, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 4,
            child: Text(name, style: AppText.small.copyWith(color: c.muted)),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 8,
            child: Text(
              value,
              style: AppText.smallStrong.copyWith(color: c.ink),
            ),
          ),
        ],
      ),
    );
    Widget block(String label, String body) => Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppText.smallStrong.copyWith(color: c.ink)),
          const SizedBox(height: 6),
          Text(body, style: AppText.small.copyWith(color: c.muted)),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (sheet)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: c.accent,
                    minimumSize: const Size(0, 44),
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.chevron_left_rounded),
                  label: Text(ru ? 'Журнал' : 'Action log'),
                ),
              ),
              const SizedBox(width: 16),
              const Flexible(
                child: FittedBox(fit: BoxFit.scaleDown, child: AdminWordmark()),
              ),
            ],
          ),
        const SizedBox(height: 10),
        Text(
          [
            auditSource(e.scope, ru),
            e.createdAt == null
                ? (ru ? 'Без даты' : 'Undated')
                : auditStamp(e.createdAt!, ru),
          ].join(' · ').toUpperCase(),
          style: AppText.caption.copyWith(
            color: c.muted,
            fontWeight: FontWeight.w600,
            letterSpacing: .6,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          e.headline(ru),
          style: AppText.h1.copyWith(
            fontSize: sheet ? 26 : 29,
            letterSpacing: -.8,
            color: c.ink,
          ),
        ),
        if (e.relatedText.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              e.relatedText,
              style: AppText.body.copyWith(color: c.muted),
            ),
          ),
        const SizedBox(height: 18),
        if (steps.isNotEmpty || showStatus)
          Container(
            decoration: c.card,
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.only(bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, step) in steps.indexed)
                  _Step(
                    label: step.$1,
                    value: step.$2,
                    last: i == steps.length - 1,
                  ),
                if (showStatus)
                  Padding(
                    padding: EdgeInsets.only(top: steps.isEmpty ? 0 : 12),
                    child: _Status(e),
                  ),
              ],
            ),
          ),
        if (e.actorName.isNotEmpty) field(ru ? 'Автор' : 'Actor', e.actorName),
        if (e.actorCompany.isNotEmpty)
          field(ru ? 'Компания' : 'Company', e.actorCompany),
        if (e.displayActor.isEmpty)
          field(ru ? 'Автор' : 'Actor', ru ? 'Не указан' : 'Not specified'),
        if (e.templateBody.isNotEmpty)
          block(ru ? 'Текст шаблона' : 'Template text', e.templateBody),
        if (e.description.isNotEmpty &&
            e.description != e.title &&
            e.description != status)
          block(ru ? 'Описание' : 'Description', e.description),
        Divider(height: 18, color: c.line),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            key: ValueKey('tech-${e.id}'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            title: Text(
              ru ? 'Технические данные' : 'Technical details',
              style: AppText.smallStrong.copyWith(color: c.ink),
            ),
            children: [
              field('ID', e.id),
              if (e.actionType.isNotEmpty)
                field(ru ? 'Тип' : 'Type', e.actionType),
              if (e.status.isNotEmpty)
                field(ru ? 'Статус' : 'Status', e.status),
              if (e.actorUserId.isNotEmpty)
                field(ru ? 'ID автора' : 'Actor ID', e.actorUserId),
              if (e.profileId.isNotEmpty)
                field(ru ? 'ID анкеты' : 'Profile ID', e.profileId),
              if (e.relatedTable.isNotEmpty)
                field(ru ? 'Таблица' : 'Table', e.relatedTable),
              if (e.relatedId.isNotEmpty)
                field(ru ? 'ID объекта' : 'Target ID', e.relatedId),
              if (e.templateKey.isNotEmpty)
                field(ru ? 'Шаблон' : 'Template', e.templateKey),
              if (e.metadata.isNotEmpty)
                block(
                  ru ? 'Метаданные' : 'Metadata',
                  const JsonEncoder.withIndent('  ').convert(e.metadata),
                ),
            ],
          ),
        ),
        Text(
          ru ? 'Время на устройстве' : 'Device local time',
          style: AppText.caption.copyWith(color: c.muted),
        ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.label, required this.value, required this.last});
  final String label, value;
  final bool last;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final color = last ? c.accent : c.muted;
    return Row(
      children: [
        Icon(
          last ? Icons.check_circle_outline_rounded : Icons.circle_outlined,
          color: color,
          size: 18,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: last ? 0 : 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: AppText.caption.copyWith(color: c.muted)),
                Text(
                  value,
                  style: AppText.bodyStrong.copyWith(
                    fontSize: 15,
                    color: last ? c.accent : c.ink,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
