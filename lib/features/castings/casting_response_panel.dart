import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics_goals.dart';
import '../../core/app_logger.dart';
import '../../core/auth_providers.dart';
import '../../core/router.dart';
import '../../core/roles_provider.dart';
import '../../core/session_dialog.dart';
import '../../gen_l10n/app_localizations.dart';
import '../../ui/brand/ui_constants.dart';
import '../../ui/brand/studio_theme.dart';
import '../profile/my_profile_controller.dart';
import '../profile/profile_type_selection_page.dart';
import 'casting_model.dart';
import 'casting_participation.dart';
import 'casting_requirements_editor.dart';
import 'casting_project_stage.dart';
import 'casting_response_status.dart';
import 'castings_provider.dart';
import 'castings_service.dart';

Color studioStatusColor(BuildContext context, CastingResponseStatus? status) {
  final colors = context.studio;
  return switch (status) {
    CastingResponseStatus.callback ||
    CastingResponseStatus.invited => colors.accent,
    CastingResponseStatus.reserve => colors.reserve,
    CastingResponseStatus.approved => colors.success,
    CastingResponseStatus.submitted => colors.ink,
    _ => colors.muted,
  };
}

bool _isInvitation(CastingResponseStatus? status) =>
    status == CastingResponseStatus.callback ||
    status == CastingResponseStatus.invited;

class CastingResponsePanel extends ConsumerStatefulWidget {
  const CastingResponsePanel({
    super.key,
    required this.casting,
    this.target,
    this.focusProfile,
    this.fromFeed = false,
    this.compact = false,
  });

  final CastingModel casting;
  final String? target;
  final String? focusProfile;
  final bool fromFeed;
  final bool compact;

  @override
  ConsumerState<CastingResponsePanel> createState() =>
      _CastingResponsePanelState();
}

class _CastingResponsePanelState extends ConsumerState<CastingResponsePanel> {
  bool _confirming = false;
  bool? _expanded;
  final _hints = <String>{};

  bool get ru => Localizations.localeOf(context).languageCode == 'ru';

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final userId = ref.watch(currentUserIdProvider);
    final state = ref.watch(participationProvider(widget.target));
    final casting = widget.casting;
    final sending = ref
        .watch(respondingCastingsProvider(userId))
        .contains(casting.id);
    final mine = state.valueOrNull?[casting.id];
    final remaining = mine?.available ?? const <Candidate>[];
    final focus = widget.focusProfile;
    final expanded =
        _expanded ??
        (focus != null ||
            casting.roles.isNotEmpty ||
            mine?.entries.any((e) => _isInvitation(e.status)) == true);
    final open = casting.acceptsResponses;
    final colors = context.studio;
    final collapsedMobile =
        widget.compact &&
        !expanded &&
        mine != null &&
        mine.entries.length > 1 &&
        mine.count > 0;
    final ready = mine != null && !state.isLoading && !state.hasError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (casting.roles.isNotEmpty)
          CastingRequirementsView(roles: casting.roles),
        if (ref.watch(isAdminProvider).valueOrNull == true) ...[
          OutlinedButton.icon(
            icon: const Icon(Icons.tune_rounded),
            label: Text(ru ? 'Настроить условия' : 'Set requirements'),
            onPressed: () => _editRequirements(casting),
          ),
          const SizedBox(height: 8),
        ],
        if (open && casting.awaitingReview)
          _note(
            ru
                ? 'Организатор уточняет требования. Отклик пока недоступен.'
                : 'The organizer is reviewing requirements. Applications are paused.',
          ),
        if (open && casting.invalidRequirements) ...[
          _note(
            ru
                ? 'Не удалось проверить требования'
                : 'Could not verify requirements',
          ),
          OutlinedButton(
            onPressed: () => ref.invalidate(castingsProvider),
            child: Text(ru ? 'Повторить' : 'Retry'),
          ),
        ],
        if (!open)
          _note(
            casting.projectStage == CastingProjectStage.intake
                ? (ru ? 'Приём ещё не открыт' : 'Applications not open yet')
                : (ru ? 'Приём завершён' : 'Applications closed'),
          ),
        if (userId == null) ...[
          if ((open &&
                  !casting.awaitingReview &&
                  !casting.invalidRequirements) ||
              focus != null)
            FilledButton(
              onPressed: () {
                final next = Uri(
                  path: Routes.castings,
                  queryParameters: {
                    'casting': casting.id,
                    if (focus != null) 'profile': focus,
                    if (widget.fromFeed) 'from': 'feed',
                  },
                );
                context.go(
                  Uri(
                    path: Routes.login,
                    queryParameters: {'next': next.toString()},
                  ).toString(),
                );
              },
              child: Text(
                focus != null
                    ? (ru
                          ? 'Войти и посмотреть отклик'
                          : 'Sign in to view response')
                    : (ru ? 'Войти для отклика' : 'Sign in to apply'),
              ),
            ),
        ] else if (state.hasError) ...[
          _note(
            ru
                ? 'Не удалось загрузить анкеты и отклики'
                : 'Could not load profiles and responses',
          ),
          OutlinedButton.icon(
            icon: const Icon(Icons.refresh_rounded),
            label: Text(ru ? 'Повторить' : 'Retry'),
            onPressed: () {
              if (ref.read(castingProfilesProvider).hasError) {
                ref.invalidate(myProfileProvider);
              }
              ref.invalidate(myCastingResponseStatusesProvider(widget.target));
            },
          ),
        ] else if (!ready || sending)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Center(
              child: SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: t.loadingDots,
                ),
              ),
            ),
          )
        else ...[
          if (focus != null &&
              !mine.entries.any((e) => e.id == focus && e.status != null))
            _note(
              ru
                  ? 'Отклик недоступен. Проверьте аккаунт или наличие анкеты.'
                  : 'Response unavailable. Check your account and profile.',
            ),
          if (mine.entries.length == 1)
            _decision(mine, mine.entries.single)
          else if (mine.entries.isNotEmpty) ...[
            Semantics(
              button: true,
              expanded: expanded,
              child: Material(
                color: colors.paper,
                borderRadius: BorderRadius.circular(Tokens.radiusMd),
                child: InkWell(
                  borderRadius: BorderRadius.circular(Tokens.radiusMd),
                  onTap: () => setState(() => _expanded = !expanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            mine.count == 0 && casting.roles.isNotEmpty && open
                                ? (ru
                                      ? 'Подходит анкет: ${remaining.length} из ${mine.entries.length}'
                                      : 'Eligible: ${remaining.length} of ${mine.entries.length}')
                                : mine.summary(ru),
                            style: AppText.smallStrong.copyWith(
                              color: colors.ink,
                              fontSize: 13,
                              height: 1.35,
                              fontWeight: expanded
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        Icon(
                          expanded ? Icons.expand_less : Icons.expand_more,
                          size: 21,
                          color: colors.ink,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (expanded) ...[
              for (final (index, entry) in mine.entries.indexed) ...[
                if (colors.porcelain && index > 0)
                  Divider(color: colors.separator, height: 1, thickness: 1),
                _decision(mine, entry),
              ],
            ],
          ],
          if (open && !mine.blocked && mine.entries.isEmpty)
            FilledButton(
              onPressed: () async {
                final type = await ProfileTypeSelectionPage.pick(context);
                if (!context.mounted ||
                    type == null ||
                    ref.read(currentUserIdProvider) != userId) {
                  return;
                }
                await context.push(
                  '${Routes.myProfileNew}?type=${type.storageValue}',
                );
              },
              child: Text(ru ? 'Создать анкету' : 'Create a profile'),
            ),
          if (open && remaining.isNotEmpty && !collapsedMobile) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => _respond(userId, mine),
              icon: mine.count > 0
                  ? const Icon(Icons.add_rounded, size: 18)
                  : null,
              label: Text(
                mine.count > 0
                    ? t.addParticipant
                    : remaining.length == 1
                    ? '${t.respond} · ${mine.name(remaining.single, ru)}'
                    : (ru ? 'Выбрать участников' : 'Choose participants'),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ],
      ],
    );
  }

  Future<void> _editRequirements(CastingModel casting) async {
    final roles = await editCastingRequirements(
      context,
      description: [casting.description, casting.extraInfo].join('\n').trim(),
      initial: casting.roles,
    );
    if (!mounted || roles == null) return;
    try {
      await ref
          .read(castingsServiceProvider)
          .updateRequirements(casting, roles);
      if (mounted) ref.invalidate(castingsProvider);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ru
                ? 'Не удалось сохранить условия. Обновите кастинг и проверьте настройки сервера.'
                : 'Could not save. Refresh casting and check server setup.',
          ),
        ),
      );
      ref.invalidate(castingsProvider);
    }
  }

  Widget _note(String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      label,
      style: AppText.smallStrong.copyWith(color: context.studio.muted),
    ),
  );

  Widget _decision(CastingParticipation mine, Candidate entry) {
    final status = entry.status;
    if (status == null && entry.matches.isNotEmpty) {
      return _EligibilityRow(name: mine.name(entry, ru), entry: entry);
    }
    final nextStep =
        widget.casting.projectStage == CastingProjectStage.completed
        ? null
        : switch (status) {
            CastingResponseStatus.callback =>
              ru
                  ? 'Уточните у организатора время и место проб.'
                  : 'Confirm the time and place with the organizer.',
            CastingResponseStatus.reserve =>
              ru
                  ? 'Дождитесь решения. Повторный отклик не нужен.'
                  : 'Wait for a decision. No need to reapply.',
            _ => null,
          };
    final colors = context.studio;
    final invited = _isInvitation(status);
    final focused = status != null && widget.focusProfile == entry.id;
    final highlight = invited || focused;
    final tintRow = colors.porcelain ? focused && !invited : highlight;
    final visible = nextStep != null && _hints.contains(entry.id);
    return Material(
      key: ValueKey(entry.id),
      borderRadius: BorderRadius.circular(9),
      color: tintRow ? colors.highlight : Colors.transparent,
      child: MergeSemantics(
        child: Semantics(
          button: nextStep != null ? true : null,
          expanded: nextStep == null ? null : visible,
          label: visible ? null : nextStep,
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: nextStep == null
                ? null
                : () => setState(() {
                    if (!_hints.add(entry.id)) _hints.remove(entry.id);
                  }),
            child: Padding(
              padding: colors.porcelain
                  ? const EdgeInsets.symmetric(horizontal: 1, vertical: 9)
                  : const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ParticipantLine(
                    name: mine.name(entry, ru),
                    label: decisionLabel(status, ru),
                    highlight: colors.porcelain ? invited : highlight,
                    reserve: status == CastingResponseStatus.reserve,
                    color: studioStatusColor(context, status),
                  ),
                  if (visible) ...[
                    const SizedBox(height: 6),
                    Text(
                      nextStep,
                      style: AppText.small.copyWith(color: colors.muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _respond(String userId, CastingParticipation mine) async {
    final casting = widget.casting;
    final target = widget.target;
    final container = ProviderScope.containerOf(context, listen: false);
    final busy = container.read(respondingCastingsProvider(userId).notifier);
    if (_confirming || busy.state.contains(casting.id)) return;
    _confirming = true;
    final messenger = ScaffoldMessenger.of(context);
    final russian = ru;
    final fromFeed = widget.fromFeed;
    bool sameUser() => container.read(currentUserIdProvider) == userId;
    void message(String text) {
      if (!messenger.mounted || !sameUser()) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));
    }

    var sending = false;
    try {
      final selection = await _confirmProfiles(context, casting.title, mine);
      if (selection == null ||
          selection.isEmpty ||
          !mounted ||
          !sameUser() ||
          busy.state.contains(casting.id)) {
        return;
      }
      sending = true;
      busy.state = {...busy.state, casting.id};
      final latest = container
          .read(participationProvider(target))
          .valueOrNull?[casting.id];
      final ids = selection.keys.toList();
      if (latest == null ||
          !ids.every(latest.available.map((e) => e.id).toSet().contains)) {
        throw ResponseUnavailable(
          requirementsChanged: casting.roles.isNotEmpty,
        );
      }
      final count = await container
          .read(castingsServiceProvider)
          .respondMany(
            castingId: casting.id,
            profileIds: ids,
            userId: userId,
            roles: {
              for (final e in selection.entries)
                if (e.value != null) e.key: e.value!,
            },
            requirementsVersion: casting.requirementsVersion,
          );
      if (!sameUser()) return;
      if (fromFeed && count > 0) {
        reachGoal(Goals.feedCastingRespond, {'casting_id': casting.id});
      }
      message(
        count == 0
            ? (russian
                  ? 'Анкеты уже участвуют в кастинге'
                  : 'Profiles already participating')
            : count == 1
            ? (russian ? 'Отклик отправлен' : 'Response sent')
            : (russian
                  ? 'Отправлено откликов: $count'
                  : 'Responses sent: $count'),
      );
      container.invalidate(myCastingResponseStatusesProvider);
    } on ResponseUnavailable catch (e) {
      message(
        e.requirementsChanged
            ? (russian
                  ? 'Условия или анкеты изменились. Проверьте соответствие и подтвердите заново.'
                  : 'Requirements or profiles changed. Review and confirm again.')
            : e.closed
            ? (russian
                  ? 'Приём заявок недоступен'
                  : 'Applications are not open')
            : (russian
                  ? 'Список анкет изменился. Проверьте отклики.'
                  : 'Profiles changed. Check your responses.'),
      );
      if (sameUser()) {
        container.invalidate(castingsProvider);
        if (!e.closed) container.invalidate(myProfileProvider);
      }
    } catch (e, stack) {
      AppLogger.error('Casting response failed', error: e, stackTrace: stack);
      message(
        russian
            ? 'Не удалось подтвердить отправку. Проверьте статус перед повторной попыткой.'
            : 'Could not confirm submission. Check the status before trying again.',
      );
      if (sameUser()) container.invalidate(myCastingResponseStatusesProvider);
    } finally {
      _confirming = false;
      if (sending && busy.mounted) {
        busy.state = {...busy.state}..remove(casting.id);
      }
    }
  }
}

class _ParticipantLine extends StatelessWidget {
  const _ParticipantLine({
    required this.name,
    required this.label,
    required this.color,
    this.highlight = false,
    this.reserve = false,
  });

  final String name;
  final String label;
  final Color color;
  final bool highlight;
  final bool reserve;

  @override
  Widget build(BuildContext context) {
    final colors = context.studio;
    final wineInitial = colors.porcelain && highlight;
    final status = Text(
      label,
      style: AppText.small.copyWith(
        fontSize: MediaQuery.sizeOf(context).width <= 370 ? 12 : 13,
        height: 1.2,
        fontWeight: wineInitial ? FontWeight.w600 : FontWeight.w500,
        color: color,
      ),
    );
    return Row(
      children: [
        ExcludeSemantics(
          child: Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: wineInitial
                  ? colors.accent
                  : highlight
                  ? colors.paper
                  : colors.veil,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                name.characters.first.toUpperCase(),
                style: AppText.smallStrong.copyWith(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: wineInitial
                      ? colors.paper
                      : highlight
                      ? colors.accent
                      : colors.ink,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(
                name,
                style: AppText.smallStrong.copyWith(
                  color: context.studio.ink,
                  height: 1.35,
                ),
              ),
              if (colors.porcelain && reserve)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colors.reserveDot,
                      ),
                      child: const SizedBox.square(dimension: 6),
                    ),
                    const SizedBox(width: 6),
                    Flexible(child: status),
                  ],
                )
              else
                status,
            ],
          ),
        ),
      ],
    );
  }
}

class _EligibilityRow extends ConsumerWidget {
  const _EligibilityRow({required this.entry, required this.name});
  final Candidate entry;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final mismatch = entry.matches.every((m) => m.mismatch);
    final label = entry.eligible
        ? (ru ? 'Подходит' : 'Eligible')
        : mismatch
        ? (ru ? 'Не подходит' : 'Not eligible')
        : (ru ? 'Нет данных' : 'Details needed');
    final color = entry.eligible
        ? context.studio.success
        : mismatch
        ? context.studio.accent
        : context.studio.amber;
    return Padding(
      padding: context.studio.porcelain
          ? const EdgeInsets.symmetric(horizontal: 1, vertical: 9)
          : const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ParticipantLine(name: name, label: label, color: color),
          for (final m in entry.matches) ...[
            if (entry.matches.length > 1 || m.mismatch) ...[
              const SizedBox(height: 4),
              Text(
                m.eligible
                    ? m.role
                    : entry.matches.length == 1
                    ? m.reason(ru)
                    : '${m.role} · ${m.reason(ru)}',
                style: AppText.small.copyWith(color: context.studio.muted),
              ),
            ],
            if (!m.mismatch)
              for (final failure in m.failures)
                TextButton.icon(
                  icon: const Icon(Icons.edit_outlined, size: 16),
                  label: Text(failure.rule.field.completeLabel(ru)),
                  onPressed: () async {
                    final owner = ref.read(currentUserIdProvider);
                    final profile = ref
                        .read(castingProfilesProvider)
                        .valueOrNull
                        ?.where((p) => p.id == entry.id && p.userId == owner)
                        .firstOrNull;
                    if (profile == null) return;
                    final field = profile.usesPhysicalBasics
                        ? failure.rule.field.key
                        : 'roles';
                    await context.push(
                      '${Routes.myProfileEdit}?field=$field',
                      extra: profile,
                    );
                    if (context.mounted &&
                        ref.read(currentUserIdProvider) == owner) {
                      ref.invalidate(myProfileProvider);
                    }
                  },
                ),
          ],
        ],
      ),
    );
  }
}

Future<Map<String, String?>?> _confirmProfiles(
  BuildContext context,
  String title,
  CastingParticipation mine,
) {
  final ru = Localizations.localeOf(context).languageCode == 'ru';
  final t = AppLocalizations.of(context)!;
  final available = mine.available;
  final single = available.length == 1;
  final selected = <String>{if (single) available.single.id};
  final chosen = {for (final e in available) e.id: e.roles.singleOrNull};
  return showSessionDialog<Map<String, String?>>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (ctx, update) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
        contentPadding: const EdgeInsets.fromLTRB(20, 6, 20, 16),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tokens.radiusLg),
          side: BorderSide(color: ctx.studio.line),
        ),
        title: Text(
          single
              ? (ru ? 'Отправить отклик?' : 'Send response?')
              : (ru ? 'Выберите участников' : 'Choose participants'),
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: AppText.small.copyWith(color: ctx.studio.muted),
              ),
              const SizedBox(height: 12),
              for (final entry in available) ...[
                if (single)
                  Text(
                    mine.name(entry, ru),
                    style: AppText.bodyStrong.copyWith(color: ctx.studio.ink),
                  )
                else
                  CheckboxListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(Tokens.radiusMd),
                    ),
                    tileColor: selected.contains(entry.id)
                        ? ctx.studio.veil
                        : Colors.transparent,
                    activeColor: ctx.studio.accent,
                    checkColor: ctx.studio.paper,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(
                      mine.name(entry, ru),
                      style: AppText.body.copyWith(color: ctx.studio.ink),
                    ),
                    value: selected.contains(entry.id),
                    onChanged: (value) => update(() {
                      if (value == true) {
                        selected.add(entry.id);
                      } else {
                        selected.remove(entry.id);
                      }
                    }),
                  ),
                if (selected.contains(entry.id) && entry.roles.isNotEmpty)
                  if (entry.roles.length == 1)
                    Text(
                      '${ru ? 'Роль' : 'Role'}: ${entry.roles.single}',
                      style: AppText.small.copyWith(color: ctx.studio.ink),
                    )
                  else
                    DropdownButtonFormField<String>(
                      key: ValueKey(entry.id),
                      isExpanded: true,
                      isDense: false,
                      itemHeight: null,
                      dropdownColor: ctx.studio.paper,
                      borderRadius: BorderRadius.circular(Tokens.radiusMd),
                      style: AppText.small.copyWith(color: ctx.studio.ink),
                      decoration: InputDecoration(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(Tokens.radiusMd),
                          borderSide: BorderSide(color: ctx.studio.line),
                        ),
                      ),
                      initialValue: chosen[entry.id],
                      hint: Text(
                        ru ? 'Выберите роль' : 'Choose a role',
                        style: AppText.small.copyWith(color: ctx.studio.muted),
                      ),
                      items: [
                        for (final name in entry.roles)
                          DropdownMenuItem(value: name, child: Text(name)),
                      ],
                      onChanged: (v) => update(() => chosen[entry.id] = v),
                    ),
              ],
              const SizedBox(height: 12),
              Text(
                ru
                    ? 'Организатор получит выбранные анкеты.'
                    : 'The organizer will receive the selected profiles.',
                style: AppText.caption.copyWith(color: ctx.studio.muted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              if (ModalRoute.of(dialog)?.isCurrent == true) {
                Navigator.pop(dialog);
              }
            },
            child: Text(t.cancel),
          ),
          FilledButton(
            onPressed:
                selected.isEmpty ||
                    available.any(
                      (e) =>
                          selected.contains(e.id) &&
                          e.roles.isNotEmpty &&
                          chosen[e.id] == null,
                    )
                ? null
                : () {
                    if (ModalRoute.of(dialog)?.isCurrent != true) return;
                    Navigator.pop(dialog, {
                      for (final id in selected) id: chosen[id],
                    });
                  },
            child: Text(
              '${ru ? 'Отправить' : 'Send'}${single ? '' : ' (${selected.length})'}',
            ),
          ),
        ],
      ),
    ),
  );
}
