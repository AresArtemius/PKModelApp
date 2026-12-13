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
import '../profile/my_profile_controller.dart';
import '../profile/profile_type_selection_page.dart';
import 'casting_model.dart';
import 'casting_participation.dart';
import 'casting_requirements_editor.dart';
import 'casting_project_stage.dart';
import 'casting_response_status.dart';
import 'castings_provider.dart';
import 'castings_service.dart';

class CastingResponsePanel extends ConsumerStatefulWidget {
  const CastingResponsePanel({
    super.key,
    required this.casting,
    this.target,
    this.focusProfile,
    this.fromFeed = false,
  });

  final CastingModel casting;
  final String? target;
  final String? focusProfile;
  final bool fromFeed;

  @override
  ConsumerState<CastingResponsePanel> createState() =>
      _CastingResponsePanelState();
}

class _CastingResponsePanelState extends ConsumerState<CastingResponsePanel> {
  bool _confirming = false;
  late bool _expanded =
      widget.focusProfile != null || widget.casting.roles.isNotEmpty;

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
    final open = casting.acceptsResponses;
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
              expanded: _expanded,
              child: Material(
                color: Tokens.surface,
                borderRadius: BorderRadius.circular(Tokens.radiusMd),
                child: InkWell(
                  borderRadius: BorderRadius.circular(Tokens.radiusMd),
                  onTap: () => setState(() => _expanded = !_expanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            mine.count == 0 && casting.roles.isNotEmpty && open
                                ? (ru
                                      ? 'Подходит анкет: ${remaining.length} из ${mine.entries.length}'
                                      : 'Eligible: ${remaining.length} of ${mine.entries.length}')
                                : mine.summary(ru),
                            style: AppText.smallStrong,
                          ),
                        ),
                        Icon(
                          _expanded ? Icons.expand_less : Icons.expand_more,
                          size: 22,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (_expanded) ...[
              const SizedBox(height: 6),
              for (final entry in mine.entries) _decision(mine, entry),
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
          if (open && remaining.isNotEmpty) ...[
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => _respond(userId, mine),
              child: Text(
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
      style: AppText.smallStrong.copyWith(color: Tokens.textSecondary),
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
    final highlight = status != null && widget.focusProfile == entry.id;
    return Container(
      key: ValueKey(entry.id),
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Tokens.radiusMd),
        color: highlight ? Tokens.accentSoft : null,
      ),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Text(mine.name(entry, ru), style: AppText.smallStrong),
                ),
                const SizedBox(width: 8),
                Expanded(
                  flex: 3,
                  child: Text(
                    decisionLabel(status, ru),
                    textAlign: TextAlign.end,
                    style: AppText.smallStrong.copyWith(
                      color: status == null
                          ? Tokens.textSecondary
                          : castingResponseStatusColor(status),
                    ),
                  ),
                ),
              ],
            ),
            if (nextStep != null) ...[
              const SizedBox(height: 4),
              Text(
                nextStep,
                style: AppText.small.copyWith(color: Tokens.textSecondary),
              ),
            ],
          ],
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
        ? const Color(0xFF176846)
        : mismatch
        ? Tokens.accent
        : const Color(0xFF855100);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(name, style: AppText.smallStrong)),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  style: AppText.smallStrong.copyWith(color: color),
                ),
              ),
            ],
          ),
          for (final m in entry.matches) ...[
            if (entry.matches.length > 1 || m.mismatch) ...[
              const SizedBox(height: 4),
              Text(
                m.eligible
                    ? m.role
                    : entry.matches.length == 1
                    ? m.reason(ru)
                    : '${m.role} · ${m.reason(ru)}',
                style: AppText.small.copyWith(color: Tokens.textSecondary),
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
                style: AppText.small.copyWith(color: Tokens.textSecondary),
              ),
              const SizedBox(height: 12),
              for (final entry in available) ...[
                if (single)
                  Text(mine.name(entry, ru), style: AppText.bodyStrong)
                else
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(mine.name(entry, ru), style: AppText.body),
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
                      style: AppText.small,
                    )
                  else
                    DropdownButtonFormField<String>(
                      key: ValueKey(entry.id),
                      isExpanded: true,
                      initialValue: chosen[entry.id],
                      hint: Text(ru ? 'Выберите роль' : 'Choose a role'),
                      items: [
                        for (final name in entry.roles)
                          DropdownMenuItem(
                            value: name,
                            child: Text(name, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) => update(() => chosen[entry.id] = v),
                    ),
              ],
              const SizedBox(height: 12),
              Text(
                ru
                    ? 'Организатор получит выбранные анкеты.'
                    : 'The organizer will receive the selected profiles.',
                style: AppText.caption,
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
