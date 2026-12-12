import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/analytics_goals.dart';
import '../../core/app_logger.dart';
import '../../core/auth_providers.dart';
import '../../core/router.dart';
import '../../gen_l10n/app_localizations.dart';
import '../../ui/brand/ui_constants.dart';
import '../profile/my_profile_controller.dart';
import '../profile/profile_type_selection_page.dart';
import 'casting_model.dart';
import 'casting_participation.dart';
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
  late bool _expanded = widget.focusProfile != null;

  bool get ru => Localizations.localeOf(context).languageCode == 'ru';

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final userId = ref.watch(currentUserIdProvider);
    final state = ref.watch(participationProvider(widget.target));
    final casting = widget.casting;
    final sending = ref.watch(respondingCastingsProvider).contains(casting.id);
    final mine = state.valueOrNull?[casting.id];
    final remaining = mine?.available ?? const <Candidate>[];
    final focus = widget.focusProfile;
    final open = casting.acceptsResponses;
    final ready = mine != null && !state.isLoading && !state.hasError;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!open)
          _note(
            casting.projectStage == CastingProjectStage.intake
                ? (ru ? 'Приём ещё не открыт' : 'Applications not open yet')
                : (ru ? 'Приём завершён' : 'Applications closed'),
          ),
        if (userId == null) ...[
          if (open || focus != null)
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
            Material(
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
                          mine.summary(ru),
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
            if (_expanded) ...[
              const SizedBox(height: 6),
              for (final entry in mine.entries) _decision(mine, entry),
            ],
          ],
          if (open && mine.entries.isEmpty)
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

  Widget _note(String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      label,
      style: AppText.smallStrong.copyWith(color: Tokens.textSecondary),
    ),
  );

  Widget _decision(CastingParticipation mine, Candidate entry) {
    final status = entry.status;
    final highlight = status != null && widget.focusProfile == entry.id;
    return Container(
      key: ValueKey(entry.id),
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(Tokens.radiusMd),
        color: highlight ? Tokens.accentSoft : null,
      ),
      child: Row(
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
    );
  }

  Future<void> _respond(String userId, CastingParticipation mine) async {
    final casting = widget.casting;
    final target = widget.target;
    final container = ProviderScope.containerOf(context, listen: false);
    final busy = container.read(respondingCastingsProvider.notifier);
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
      final ids = await _confirmProfiles(context, casting.title, mine);
      if (ids == null ||
          ids.isEmpty ||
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
      if (latest == null ||
          !ids.every(latest.available.map((e) => e.id).toSet().contains)) {
        throw const ResponseUnavailable();
      }
      final count = await container
          .read(castingsServiceProvider)
          .respondMany(castingId: casting.id, profileIds: ids, userId: userId);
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
        e.closed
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
            ? 'Не удалось подтвердить отправку. Проверьте отклики и повторите попытку.'
            : 'Could not confirm submission. Check responses and try again.',
      );
      container.invalidate(myCastingResponseStatusesProvider);
    } finally {
      _confirming = false;
      if (sending && busy.mounted) {
        busy.state = {...busy.state}..remove(casting.id);
      }
    }
  }
}

Future<List<String>?> _confirmProfiles(
  BuildContext context,
  String title,
  CastingParticipation mine,
) {
  final ru = Localizations.localeOf(context).languageCode == 'ru';
  final t = AppLocalizations.of(context)!;
  final available = mine.available;
  final single = available.length == 1;
  final selected = <String>{if (single) available.single.id};
  return showDialog<List<String>>(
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
              if (single)
                Text(mine.name(available.single, ru), style: AppText.bodyStrong)
              else
                for (final entry in available)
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
            onPressed: () => Navigator.pop(dialog),
            child: Text(t.cancel),
          ),
          FilledButton(
            onPressed: selected.isEmpty
                ? null
                : () => Navigator.pop(dialog, selected.toList()),
            child: Text(
              '${ru ? 'Отправить' : 'Send'}${single ? '' : ' (${selected.length})'}',
            ),
          ),
        ],
      ),
    ),
  );
}
