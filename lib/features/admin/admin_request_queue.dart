import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../core/router.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import 'admin_shell_v2.dart';

enum RequestKind { role, transfer, slot }

/// Display snapshot. Decisions stay bound to the source record, never its
/// position in a list that may refresh while the confirmation is open.
class RequestSummary {
  const RequestSummary({
    required this.id,
    required this.userId,
    required this.name,
    required this.date,
    required this.value,
    required this.fields,
    required this.decide,
    this.subtitle = '',
    this.recipient = '',
  });

  final String id, userId, name, value, subtitle, recipient;
  final DateTime? date;
  final List<(String, String)> fields;
  final Future<bool> Function(bool) decide;
}

bool _ru(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ru';

/// The server's answer when a request no longer waits: another admin decided
/// it, or it was withdrawn, after this list was loaded. All three decision
/// functions give the same answer.
bool requestAlreadyDecided(Object error) =>
    error is PostgrestException &&
    error.message.toLowerCase().contains('pending request not found');

String requestAlreadyDecidedText({required bool ru}) => ru
    ? 'Решение по этой заявке уже принято. Список обновлён.'
    : 'This request has already been decided. The list is refreshed.';

class AdminRequestQueue extends StatefulWidget {
  const AdminRequestQueue({
    super.key,
    required this.kind,
    required this.requests,
    required this.retry,
  });

  final RequestKind kind;
  final AsyncValue<List<RequestSummary>> requests;
  final VoidCallback retry;

  @override
  State<AdminRequestQueue> createState() => _AdminRequestQueueState();
}

class _AdminRequestQueueState extends State<AdminRequestQueue> {
  String? _selected;
  String? _initial;
  bool _busy = false;
  bool get _transfer => widget.kind == RequestKind.transfer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final routeId = GoRouterState.of(context).uri.queryParameters['request'];
    if (_initial != routeId) {
      _initial = routeId;
      _selected = routeId;
    }
  }

  void _select(String? id) => setState(() => _selected = id);

  Future<void> _review(RequestSummary item, bool approve) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) =>
            _Confirmation(kind: widget.kind, item: item, approve: approve),
      );
      if (!mounted || confirmed != true) return;
      final current = widget.requests.asData?.value
          .where((row) => row.id == item.id)
          .firstOrNull;
      if (current == null ||
          current.userId != item.userId ||
          current.value != item.value ||
          current.name != item.name ||
          current.recipient != item.recipient ||
          !listEquals(current.fields, item.fields)) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _ru(context)
                  ? 'Заявка изменилась. Проверьте данные ещё раз.'
                  : 'Request changed. Review the details again.',
            ),
          ),
        );
        return;
      }
      final applied = await current.decide(approve);
      if (mounted && applied) _selected = null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ru = _ru(context);
    final title = switch (widget.kind) {
      RequestKind.role => ru ? 'Заявки на статус' : 'Status requests',
      RequestKind.transfer => ru ? 'Объединение аккаунтов' : 'Account merges',
      RequestKind.slot => ru ? 'Дополнительные анкеты' : 'Extra profiles',
    };
    final data = widget.requests;
    final rows = data.asData?.value;
    // A task opened from the dashboard can be far below the fold.
    final items = rows == null || _initial == null || _transfer
        ? rows
        : [
            ...rows.where((r) => r.id == _initial),
            ...rows.where((r) => r.id != _initial),
          ];
    final Widget body;
    if (data.hasError || (items != null && items.isEmpty)) {
      body = StudioListMessage(
        title: data.hasError
            ? (ru ? 'Не удалось загрузить заявки' : 'Could not load requests')
            : (ru ? 'Новых заявок нет' : 'No new requests'),
        hint: '',
        icon: data.hasError ? Icons.cloud_off_outlined : Icons.inbox_outlined,
        actionLabel: data.hasError
            ? (ru ? 'Повторить' : 'Retry')
            : (ru ? 'Обновить' : 'Refresh'),
        onAction: widget.retry,
      );
    } else if (items == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_selected != null && !items.any((row) => row.id == _selected)) {
      body = StudioListMessage(
        title: ru
            ? 'Заявки больше нет в очереди'
            : 'Request no longer in queue',
        hint: '',
        icon: Icons.inbox_outlined,
        actionLabel: ru ? 'К остальным заявкам' : 'View other requests',
        onAction: () => _select(null),
      );
    } else {
      body = LayoutBuilder(
        builder: (_, box) {
          final split =
              box.maxWidth >= 740 && MediaQuery.sizeOf(context).width >= 900;
          final index = _selected == null
              ? 0
              : items.indexWhere((r) => r.id == _selected);
          final current = items[index];
          final label = ru ? 'На рассмотрении' : 'Pending';
          final count = Text(
            '$label · ${items.length}',
            style: AppText.small.copyWith(color: context.studio.muted),
          );
          Widget card(RequestSummary item, {bool detail = false}) {
            final active = split ? item == current : _selected == item.id;
            return _RequestCard(
              key: ValueKey('request-${item.id}'),
              kind: widget.kind,
              item: item,
              detail: detail,
              active: active,
              split: split,
              busy: _busy,
              onTap: () => _select(!split && active ? null : item.id),
              onReview: (yes) => _review(item, yes),
            );
          }

          Widget list() => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(padding: const EdgeInsets.only(bottom: 12), child: count),
              Expanded(
                child: ListView.separated(
                  primary: false,
                  padding: const EdgeInsets.only(bottom: 18),
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => card(items[i]),
                ),
              ),
            ],
          );
          Widget detail() => SingleChildScrollView(
            key: ValueKey('review-${current.id}'),
            primary: false,
            padding: const EdgeInsets.only(bottom: 18),
            child: card(current, detail: true),
          );
          if (split) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: (box.maxWidth * .4).clamp(308.0, 430.0),
                  child: list(),
                ),
                VerticalDivider(
                  width: 36,
                  thickness: 1,
                  color: context.studio.line,
                ),
                Expanded(child: detail()),
              ],
            );
          }
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: !_transfer
                  ? list()
                  : Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                label,
                                style: AppText.small.copyWith(
                                  color: context.studio.muted,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: ru
                                  ? 'Предыдущая заявка'
                                  : 'Previous request',
                              onPressed: index > 0 && !_busy
                                  ? () => _select(items[index - 1].id)
                                  : null,
                              icon: const Icon(Icons.chevron_left_rounded),
                            ),
                            Text(
                              ru
                                  ? '${index + 1} из ${items.length}'
                                  : '${index + 1} of ${items.length}',
                              style: AppText.smallStrong.copyWith(
                                color: context.studio.ink,
                              ),
                            ),
                            IconButton(
                              tooltip: ru ? 'Следующая заявка' : 'Next request',
                              onPressed: index + 1 < items.length && !_busy
                                  ? () => _select(items[index + 1].id)
                                  : null,
                              icon: const Icon(Icons.chevron_right_rounded),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Expanded(child: detail()),
                      ],
                    ),
            ),
          );
        },
      );
    }
    return AdminPageScaffold(
      title: title,
      onBack: () => context.go(Routes.admin),
      children: [Expanded(child: body)],
    );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required super.key,
    required this.item,
    required this.kind,
    required this.detail,
    required this.split,
    required this.active,
    required this.busy,
    required this.onTap,
    required this.onReview,
  });
  final RequestSummary item;
  final RequestKind kind;
  final bool detail, split, active, busy;
  final VoidCallback onTap;
  final ValueChanged<bool> onReview;

  @override
  Widget build(BuildContext context) {
    final ru = _ru(context);
    final c = context.studio;
    final label = switch (kind) {
      RequestKind.role => ru ? 'Статус заказчика' : 'Client role',
      RequestKind.transfer => ru ? 'Перенос номера' : 'Phone transfer',
      RequestKind.slot => ru ? 'Лимит анкет' : 'Profile limit',
    };
    final expanded = detail || (active && !split);
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 10,
          runSpacing: 4,
          children: [
            Text(
              label,
              style: AppText.caption.copyWith(
                color: c.accent,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (item.date != null)
              Text(
                MaterialLocalizations.of(
                  context,
                ).formatShortDate(item.date!.toLocal()),
                style: AppText.caption.copyWith(color: c.muted),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          item.name,
          style: AppText.h2.copyWith(
            color: c.ink,
            fontSize: detail ? 22 : 18,
            letterSpacing: -.45,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          item.value,
          style: AppText.bodyStrong.copyWith(
            color: c.ink,
            fontSize: detail ? 19 : 15,
          ),
        ),

        if (!detail) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Wrap(
              alignment: expanded
                  ? WrapAlignment.end
                  : WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: [
                if (!expanded && item.subtitle.isNotEmpty)
                  Text(
                    item.subtitle,
                    style: AppText.caption.copyWith(color: c.muted),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        split
                            ? (active
                                  ? (ru ? 'Открыто' : 'Selected')
                                  : (ru ? 'Открыть' : 'Open'))
                            : (expanded
                                  ? (ru ? 'Свернуть' : 'Collapse')
                                  : (ru ? 'Подробнее' : 'Details')),
                        style: AppText.smallStrong.copyWith(color: c.accent),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      split
                          ? (active
                                ? Icons.check_rounded
                                : Icons.north_east_rounded)
                          : (expanded
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded),
                      size: 18,
                      color: c.accent,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
    final approveLabel = switch (kind) {
      RequestKind.role => ru ? 'Одобрить' : 'Approve',
      RequestKind.transfer => ru ? 'Проверить' : 'Review',
      RequestKind.slot => ru ? 'Разрешить' : 'Allow',
    };
    return Material(
      color: c.dark ? c.veil : c.paper,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: active && !detail ? c.accent : c.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (detail)
            Padding(
              padding: const EdgeInsets.fromLTRB(17, 17, 17, 0),
              child: info,
            )
          else
            Semantics(
              selected: split ? active : null,
              expanded: split ? null : expanded,
              button: true,
              child: InkWell(
                key: ValueKey('open-${item.id}'),
                onTap: busy ? null : onTap,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(15, 14, 15, 4),
                  child: info,
                ),
              ),
            ),
          if (expanded)
            Padding(
              padding: EdgeInsets.fromLTRB(16, detail ? 14 : 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Divider(height: 1, color: c.line),
                  for (final (label, value) in item.fields)
                    if (value.trim().isNotEmpty) _Field(label, value),
                  if (kind == RequestKind.transfer) const _TransferWarning(),
                  const SizedBox(height: 16),
                  _DecisionButtons(
                    secondary: OutlinedButton(
                      key: const ValueKey('reject-request'),
                      onPressed: busy ? null : () => onReview(false),
                      child: Text(ru ? 'Отклонить' : 'Reject'),
                    ),
                    primary: FilledButton(
                      key: const ValueKey('approve-request'),
                      onPressed:
                          busy ||
                              (kind == RequestKind.transfer &&
                                  (item.value.trim().isEmpty ||
                                      item.userId.trim().isEmpty))
                          ? null
                          : () => onReview(true),
                      child: Text(approveLabel),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppText.caption.copyWith(color: context.studio.muted),
        ),
        const SizedBox(height: 3),
        Text(value, style: AppText.small.copyWith(color: context.studio.ink)),
      ],
    ),
  );
}

class _TransferWarning extends StatelessWidget {
  const _TransferWarning();
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Color.alphaBlend(
          c.accent.withValues(alpha: c.dark ? .12 : .08),
          c.paper,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: c.accent, size: 19),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _ru(context)
                  ? 'Если номер уже привязан к другому аккаунту, его анкеты, чаты подбора и уведомления перейдут получателю. Прежний аккаунт будет удалён.'
                  : 'If the number belongs to another account, its profiles, selection chats and notifications will move to the recipient. The previous account will be deleted.',
              style: AppText.small.copyWith(color: c.accent, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

class _DecisionButtons extends StatelessWidget {
  const _DecisionButtons({
    required this.secondary,
    required this.primary,
    this.stack = false,
  });
  final Widget secondary, primary;
  final bool stack;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      if (stack || box.maxWidth < MediaQuery.textScalerOf(context).scale(270)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [secondary, const SizedBox(height: 8), primary],
        );
      }
      return Row(
        children: [
          Expanded(child: secondary),
          const SizedBox(width: 8),
          Expanded(child: primary),
        ],
      );
    },
  );
}

class _Confirmation extends StatelessWidget {
  const _Confirmation({
    required this.item,
    required this.kind,
    required this.approve,
  });
  final RequestSummary item;
  final RequestKind kind;
  final bool approve;
  @override
  Widget build(BuildContext context) {
    final ru = _ru(context);
    final c = context.studio;
    final transfer = kind == RequestKind.transfer;
    final risk = approve && transfer;
    void finish(bool confirmed) {
      if (ModalRoute.isCurrentOf(context) == true) {
        Navigator.of(context).pop(confirmed);
      }
    }

    final title = !approve
        ? (ru ? 'Отклонить заявку?' : 'Reject request?')
        : switch (kind) {
            RequestKind.role => ru ? 'Одобрить статус?' : 'Approve role?',
            RequestKind.transfer =>
              ru ? 'Подтвердить перенос?' : 'Confirm transfer?',
            RequestKind.slot =>
              ru ? 'Разрешить ещё одну анкету?' : 'Allow one more profile?',
          };
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: AppText.h2.copyWith(color: c.ink, letterSpacing: -.4),
              ),
              _Field(ru ? 'Заявитель' : 'Applicant', item.name),
              _Field(
                transfer
                    ? (ru ? 'Номер для переноса' : 'Number to transfer')
                    : (ru ? 'Запрос' : 'Request'),
                item.value,
              ),
              if (item.recipient.isNotEmpty)
                _Field(
                  ru ? 'Аккаунт получателя' : 'Recipient account',
                  item.recipient,
                ),
              if (risk) const _TransferWarning(),
              const SizedBox(height: 18),
              _DecisionButtons(
                stack: risk,
                secondary: OutlinedButton(
                  onPressed: () => finish(false),
                  child: Text(ru ? 'Отмена' : 'Cancel'),
                ),
                primary: FilledButton(
                  key: const ValueKey('confirm-request'),
                  style: risk
                      ? FilledButton.styleFrom(
                          backgroundColor: c.accent,
                          foregroundColor: c.paper,
                        )
                      : null,
                  onPressed: () => finish(true),
                  child: Text(
                    risk
                        ? (ru ? 'Подтвердить перенос' : 'Confirm transfer')
                        : approve
                        ? (ru ? 'Подтвердить' : 'Confirm')
                        : (ru ? 'Отклонить' : 'Reject'),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
