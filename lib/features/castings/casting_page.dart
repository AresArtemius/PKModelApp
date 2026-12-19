import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_error_mapper.dart';
import '../../core/admin_action_log_service.dart';
import '../../core/app_logger.dart';
import '../../core/router.dart';
import '../../core/public_links.dart';
import '../../core/roles_provider.dart';
import '../../gen_l10n/app_localizations.dart';
import '../feed/repost_dialog.dart';
import '../../ui/brand/brand_logo.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/brand_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../../core/auth_providers.dart';
import 'casting_project_stage.dart';
import 'casting_reference_media.dart';
import 'casting_response_panel.dart';
import 'casting_participation.dart';
import 'casting_dates.dart';
import 'casting_model.dart';
import 'castings_service.dart';
import 'castings_provider.dart';
import 'casting_card.dart';

const double _castingsDesktopBreakpoint = 900;

// Keep the upper part of portrait references in the wide preview.
const _castingPhotoAlignment = Alignment(0, -0.80);

/// Left column with the list on desktop.
const double _castingsListWidth = 420;

/// Detail panel width from which the text and the side card sit side by side.
const double _castingDetailTwoColumnWidth = 980;
const double _castingSideCardWidth = 380;
const EdgeInsets _castingsDesktopPadding = EdgeInsets.fromLTRB(32, 24, 32, 28);

/// The same Studio layout on mobile web and native apps.
const bool _castingsV2 = uiV2;

typedef _ReferenceMediaChanged =
    Future<void> Function(
      CastingModel casting,
      List<CastingReferenceMedia> next,
    );

String _castingLocaleText(BuildContext context, String ru, String en) {
  return Localizations.localeOf(context).languageCode == 'ru' ? ru : en;
}

String _castingAdminErrorText(Object error, AppLocalizations t) {
  final source = error is CastingsException ? error.original : error;
  return AppErrorMapper.message(error, t, original: source);
}

void _showSnack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// v2 dialog: title in sentence case, body text, actions right-aligned.
Future<T?> _showCastingDialog<T>(
  BuildContext context, {
  required String title,
  String? body,
  Widget? content,
  required List<Widget> Function(BuildContext ctx) actions,
  bool barrierDismissible = true,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child:
            content ??
            (body == null
                ? const SizedBox.shrink()
                : Text(
                    body,
                    style: AppText.small.copyWith(color: context.studio.muted),
                  )),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
      actions: actions(ctx),
    ),
  );
}

Future<bool> _showDeleteCastingConfirm(
  BuildContext context,
  AppLocalizations t,
) async {
  final result = await _showCastingDialog<bool>(
    context,
    title: _castingLocaleText(context, 'Удалить кастинг?', 'Delete casting?'),
    body: _castingLocaleText(
      context,
      'Кастинг, отклики и связанные чаты будут удалены.',
      'The casting, responses, and related chats will be deleted.',
    ),
    actions: (ctx) => [
      TextButton(
        onPressed: () => Navigator.of(ctx).pop(false),
        child: Text(t.cancel),
      ),
      FilledButton(
        onPressed: () => Navigator.of(ctx).pop(true),
        style: FilledButton.styleFrom(
          backgroundColor: Tokens.danger,
          foregroundColor: Colors.white,
        ),
        child: Text(_castingLocaleText(context, 'Удалить', 'Delete')),
      ),
    ],
  );
  return result ?? false;
}

Future<void> _onDeleteCastingTap({
  required WidgetRef ref,
  required BuildContext context,
  required AppLocalizations t,
  required String castingId,
}) async {
  final confirmed = await _showDeleteCastingConfirm(context, t);
  if (!context.mounted || !confirmed) return;

  try {
    await ref.read(castingsServiceProvider).deleteCasting(castingId);
    await AdminActionLogService(Supabase.instance.client).log(
      actionType: 'casting_deleted',
      title: 'Кастинг удален',
      targetTable: 'castings',
      targetId: castingId,
      targetText: castingId,
      status: 'deleted',
    );
    ref.invalidate(castingsProvider);
    ref.invalidate(myCastingResponseStatusesProvider);
    if (!context.mounted) return;
    _showSnack(
      context,
      Localizations.localeOf(context).languageCode == 'ru'
          ? 'Кастинг удален'
          : 'Casting deleted',
    );
  } on CastingsException catch (e, st) {
    AppLogger.error(
      'Casting delete failed',
      error: e.original ?? e,
      stackTrace: st,
    );
    if (!context.mounted) return;
    _showSnack(context, _castingAdminErrorText(e, t));
  } catch (e, st) {
    AppLogger.error('Casting delete failed', error: e, stackTrace: st);
    if (!context.mounted) return;
    _showSnack(context, _castingAdminErrorText(e, t));
  }
}

Future<CastingProjectStage?> _showCastingStagePicker({
  required BuildContext context,
  required CastingProjectStage current,
}) async {
  final t = AppLocalizations.of(context)!;
  return _showCastingDialog<CastingProjectStage>(
    context,
    title: t.castingProjectStageLabel,
    content: SizedBox(
      width: 360,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final stage in CastingProjectStage.values) ...[
            Builder(
              builder: (ctx) => _CastingStagePickerTile(
                stage: stage,
                selected: stage == current,
                onTap: () => Navigator.of(ctx).pop(stage),
              ),
            ),
            if (stage != CastingProjectStage.values.last)
              const SizedBox(height: 6),
          ],
        ],
      ),
    ),
    actions: (ctx) => [
      TextButton(
        onPressed: () => Navigator.of(ctx).pop(),
        child: Text(t.cancel),
      ),
    ],
  );
}

Future<void> _onSetCastingProjectStage({
  required WidgetRef ref,
  required BuildContext context,
  required AppLocalizations t,
  required CastingModel casting,
}) async {
  final next = await _showCastingStagePicker(
    context: context,
    current: casting.projectStage,
  );
  if (!context.mounted || next == null || next == casting.projectStage) return;

  try {
    await ref
        .read(castingsServiceProvider)
        .setProjectStage(castingId: casting.id, stage: next);
    await AdminActionLogService(Supabase.instance.client).log(
      actionType: 'casting_stage_updated',
      title: 'Этап кастинга изменен',
      targetTable: 'castings',
      targetId: casting.id,
      targetText: casting.title,
      status: castingProjectStageToString(next),
    );
    ref.invalidate(castingsProvider);
    if (!context.mounted) return;
    _showSnack(
      context,
      _castingLocaleText(
        context,
        'Этап кастинга обновлен',
        'Casting stage updated',
      ),
    );
  } on CastingsException catch (e, st) {
    AppLogger.error(
      'Casting stage update failed',
      error: e.original ?? e,
      stackTrace: st,
    );
    if (!context.mounted) return;
    _showSnack(context, _castingAdminErrorText(e, t));
  } catch (e, st) {
    AppLogger.error('Casting stage update failed', error: e, stackTrace: st);
    if (!context.mounted) return;
    _showSnack(context, _castingAdminErrorText(e, t));
  }
}

Future<void> _onAddCastingReferences({
  required WidgetRef ref,
  required BuildContext context,
  required AppLocalizations t,
  required CastingModel casting,
}) async {
  try {
    final picked = await pickCastingReferenceMedia();
    if (!context.mounted || picked.isEmpty) return;

    _showSnack(
      context,
      _castingLocaleText(
        context,
        'Загружаю референсы...',
        'Uploading references...',
      ),
    );

    final sb = Supabase.instance.client;
    final userId = sb.auth.currentUser?.id.trim() ?? '';
    final uploaded = await uploadCastingReferenceMedia(
      supabase: sb,
      ownerId: userId,
      items: picked,
    );
    if (!context.mounted || uploaded.isEmpty) return;

    final next = <CastingReferenceMedia>[
      ...casting.referenceMedia,
      ...uploaded,
    ];
    await ref
        .read(castingsServiceProvider)
        .setReferenceMedia(castingId: casting.id, referenceMedia: next);
    await AdminActionLogService(Supabase.instance.client).log(
      actionType: 'casting_references_updated',
      title: 'Референсы кастинга обновлены',
      targetTable: 'castings',
      targetId: casting.id,
      targetText: casting.title,
      status: '${next.length}',
    );
    ref.invalidate(castingsProvider);
    if (!context.mounted) return;
    _showSnack(
      context,
      _castingLocaleText(context, 'Референсы добавлены', 'References added'),
    );
  } on CastingsException catch (e, st) {
    AppLogger.error(
      'Casting references update failed',
      error: e.original ?? e,
      stackTrace: st,
    );
    if (!context.mounted) return;
    _showSnack(context, _castingAdminErrorText(e, t));
  } catch (e, st) {
    AppLogger.error(
      'Casting references update failed',
      error: e,
      stackTrace: st,
    );
    if (!context.mounted) return;
    _showSnack(context, _castingAdminErrorText(e, t));
  }
}

class CastingPage extends ConsumerWidget {
  const CastingPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A deep link or a new account should never inherit a hidden selection.
    final uri = GoRouterState.of(context).uri;
    final page = _CastingBrowser(
      key: ValueKey((uri, ref.watch(currentUserIdProvider))),
    );
    if (!uiV2 &&
        MediaQuery.sizeOf(context).width < _castingsDesktopBreakpoint) {
      return page;
    }
    final theme = StudioPalette.resolve(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: theme.brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Theme(data: theme, child: page),
    );
  }
}

class _CastingBrowser extends ConsumerStatefulWidget {
  const _CastingBrowser({super.key});

  @override
  ConsumerState<_CastingBrowser> createState() => _CastingBrowserState();
}

class _CastingBrowserState extends ConsumerState<_CastingBrowser> {
  final _search = TextEditingController();
  String? _selectedCastingId;
  String _term = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String _normalize(String value) => value.toLowerCase().replaceAll('ё', 'е');

  void _filter(String value) {
    final next = _normalize(value.trim());
    if (next != _term) setState(() => _term = next);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;

    final query = GoRouterState.of(context).uri.queryParameters;
    final target = query['casting']?.trim();
    final queryCasting = target == null || target.isEmpty ? null : target;
    final profile = query['profile']?.trim();
    final castings = ref.watch(castingPageItemsProvider(queryCasting));
    final userId = ref.watch(currentUserIdProvider);
    final responding = ref.watch(respondingCastingsProvider(userId));
    final participation = ref.watch(participationProvider(queryCasting));
    final responseStatusMap = {
      for (final entry
          in (participation.valueOrNull ??
                  const <String, CastingParticipation>{})
              .entries)
        if (entry.value.count > 0) entry.key: entry.value,
    };
    Widget panelFor(CastingModel casting) {
      final focus =
          casting.id == queryCasting && profile != null && profile.isNotEmpty
          ? profile
          : null;
      return CastingResponsePanel(
        key: ValueKey((casting.id, focus, userId)),
        casting: casting,
        target: queryCasting,
        compact:
            _castingsV2 &&
            MediaQuery.sizeOf(context).width < _castingsDesktopBreakpoint,
        focusProfile: focus,
        fromFeed: query['from'] == 'feed' && casting.id == queryCasting,
      );
    }

    Future<void> refresh() async {
      ref.invalidate(castingsProvider);
      try {
        await ref.read(castingPageItemsProvider(queryCasting).future);
        if (mounted) {
          await ref.read(
            myCastingResponseStatusesProvider(queryCasting).future,
          );
        }
      } catch (_) {
        // The list and the response panel render their provider's retry UI.
      }
    }

    final isAdmin = ref
        .watch(isAdminProvider)
        .maybeWhen(data: (value) => value, orElse: () => false);

    final isDesktop =
        MediaQuery.sizeOf(context).width >= _castingsDesktopBreakpoint;
    final v2 = isDesktop || _castingsV2;
    final gutter = MediaQuery.sizeOf(context).width <= 370 ? 12.0 : 18.0;

    void deleteCasting(String castingId) {
      _onDeleteCastingTap(
        ref: ref,
        context: context,
        t: t,
        castingId: castingId,
      );
    }

    void setCastingStage(CastingModel casting) {
      _onSetCastingProjectStage(
        ref: ref,
        context: context,
        t: t,
        casting: casting,
      );
    }

    void addCastingReferences(CastingModel casting) {
      _onAddCastingReferences(
        ref: ref,
        context: context,
        t: t,
        casting: casting,
      );
    }

    Future<void> updateCastingReferences(
      CastingModel casting,
      List<CastingReferenceMedia> next,
    ) async {
      try {
        await ref
            .read(castingsServiceProvider)
            .setReferenceMedia(castingId: casting.id, referenceMedia: next);
        await AdminActionLogService(Supabase.instance.client).log(
          actionType: 'casting_references_updated',
          title: 'Референсы кастинга обновлены',
          targetTable: 'castings',
          targetId: casting.id,
          targetText: casting.title,
          status: '${next.length}',
        );
        if (!context.mounted) return;
        ref.invalidate(castingsProvider);
        _showSnack(
          context,
          _castingLocaleText(
            context,
            'Референсы обновлены',
            'References updated',
          ),
        );
      } on CastingsException catch (e, st) {
        AppLogger.error(
          'Casting references update failed',
          error: e.original ?? e,
          stackTrace: st,
        );
        if (!context.mounted) return;
        _showSnack(context, _castingAdminErrorText(e, t));
      } catch (e, st) {
        AppLogger.error(
          'Casting references update failed',
          error: e,
          stackTrace: st,
        );
        if (!context.mounted) return;
        _showSnack(context, _castingAdminErrorText(e, t));
      }
    }

    void openCreateCasting() {
      // push → «назад» returns here with the reverse slide.
      context.push('${Routes.createCastingAdmin}?from=castings');
    }

    // States other than the loaded list sit inside the page paddings; the
    // desktop list/detail layout owns the whole area itself.
    Widget padded(Widget child) => Padding(
      padding: isDesktop
          ? _castingsDesktopPadding
          : const EdgeInsets.fromLTRB(
              kPagePadH,
              kPagePadTop,
              kPagePadH,
              kPagePadBottom,
            ),
      child: child,
    );

    final body = castings.when(
      loading: () => padded(const SkeletonList(rows: 5, leadingSize: 72)),
      error: (err, st) {
        AppLogger.error('Castings load failed', error: err, stackTrace: st);
        final errorText = AppErrorMapper.message(
          err,
          t,
          original: err is CastingsException ? err.original : null,
        );
        return padded(
          StudioListMessage(
            icon: Icons.cloud_off_rounded,
            title: errorText,
            hint: '',
            actionLabel: _castingLocaleText(context, 'Повторить', 'Retry'),
            onAction: () => ref.invalidate(castingsProvider),
          ),
        );
      },
      data: (loaded) {
        if (queryCasting != null &&
            !loaded.any((item) => item.id == queryCasting)) {
          return padded(
            StudioListMessage(
              icon: Icons.videocam_off_outlined,
              title: _castingLocaleText(
                context,
                'Кастинг недоступен',
                'Casting unavailable',
              ),
              hint: _castingLocaleText(
                context,
                'Кастинг удалён или у вас нет доступа.',
                'The casting was removed or you do not have access.',
              ),
              actionLabel: t.castingsTab,
              onAction: () => context.go(Routes.castings),
            ),
          );
        }
        final all = queryCasting == null
            ? loaded
            : [
                loaded.firstWhere((item) => item.id == queryCasting),
                ...loaded.where((item) => item.id != queryCasting),
              ];
        if (all.isEmpty) {
          final signedIn = ref.watch(isAuthenticatedProvider);
          return padded(
            StudioListMessage(
              icon: Icons.videocam_outlined,
              title: t.castingsEmptyTitle,
              hint: t.castingsEmptyHint,
              actionLabel: signedIn
                  ? t.castingsEmptyNotifyAction
                  : t.castingsEmptySignInAction,
              onAction: () =>
                  context.push(signedIn ? Routes.notifications : Routes.login),
            ),
          );
        }

        // Filter only visible data, never the source of statuses or counters.
        final items = _term.isEmpty || !v2
            ? all
            : all
                  .where(
                    (c) =>
                        _normalize(c.title).contains(_term) ||
                        _normalize(c.description).contains(_term),
                  )
                  .toList(growable: false);
        final selected =
            items.where((item) => item.id == _selectedCastingId).firstOrNull ??
            items.firstOrNull;
        final search = StudioSearchField(
          controller: _search,
          onChanged: _filter,
          hint: _castingLocaleText(
            context,
            'Название или город',
            'Title or city',
          ),
        );
        final noResults = StudioListMessage(
          title: _castingLocaleText(
            context,
            'Кастинги не найдены',
            'No castings found',
          ),
          hint: '',
          actionLabel: _castingLocaleText(
            context,
            'Сбросить поиск',
            'Clear search',
          ),
          onAction: () {
            _search.clear();
            _filter('');
          },
        );

        if (isDesktop) {
          return _CastingsDesktopLayout(
            search: search,
            noResults: noResults,
            items: items,
            selected: selected,
            respondingIds: responding,
            responseStatusMap: responseStatusMap,
            panelFor: panelFor,
            isAdmin: isAdmin,
            onSelect: (casting) {
              setState(() => _selectedCastingId = casting.id);
            },
            onCreateTap: isAdmin ? openCreateCasting : null,
            onDeleteTap: isAdmin ? deleteCasting : null,
            onStageTap: isAdmin ? setCastingStage : null,
            onReferencesTap: isAdmin ? addCastingReferences : null,
            onReferenceMediaChanged: isAdmin ? updateCastingReferences : null,
            onRefresh: refresh,
          );
        }

        final list = RefreshIndicator(
          color: context.studio.accent,
          backgroundColor: context.studio.paper,
          onRefresh: refresh,
          child: ListView.separated(
            key: ValueKey(_term),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: v2
                ? EdgeInsets.fromLTRB(gutter, 0, gutter, 24)
                : EdgeInsets.zero,
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: kGap12),
            itemBuilder: (context, index) {
              final casting = items[index];
              if (v2) {
                return _CastingMobileCard(
                  key: ValueKey(casting.id),
                  casting: casting,
                  panel: panelFor(casting),
                  onDeleteTap: isAdmin ? () => deleteCasting(casting.id) : null,
                );
              }
              return CastingCard(
                casting: casting,
                panel: panelFor(casting),
                onDeleteTap: isAdmin ? deleteCasting : null,
              );
            },
          ),
        );
        if (!v2) return list;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 18),
              child: search,
            ),
            Expanded(child: items.isEmpty ? noResults : list),
          ],
        );
      },
    );

    if (isDesktop) {
      // The shell's top bar already names the section; the page starts
      // straight with the list and the detail.
      return Scaffold(body: body);
    }

    if (v2) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CastingsMobileHeader(
                count: castings.valueOrNull?.length,
                onCreateTap: isAdmin ? openCreateCasting : null,
                onNotifyTap: ref.watch(isAuthenticatedProvider)
                    ? () => context.push(Routes.notifications)
                    : null,
              ),
              Expanded(child: body),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          const BrandBackground(),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                kPagePadH,
                kPagePadTop,
                kPagePadH,
                kPagePadBottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: kTopBarH,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        const SizedBox(
                          width: kTopBarIconBoxW,
                          child: Center(child: BrandLogo(height: kBrandLogoH)),
                        ),
                        const SizedBox(width: kGap10),
                        Expanded(
                          child: Container(
                            height: kTopBarH,
                            alignment: Alignment.center,
                            padding: kAccountPad,
                            decoration: pillDecoration(
                              isDark: true,
                              radius: BrandTheme.pillRadius,
                            ),
                            child: Text(
                              t.castingsUpper,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: BrandTheme.pillText.copyWith(
                                color: Colors.white.withValues(alpha: 0.95),
                                fontSize: 16,
                                letterSpacing: 1.45,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: kGap14),
                  Expanded(child: body),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Keep the section actions available even when search returns no matches.
class _CastingsMobileHeader extends StatelessWidget {
  const _CastingsMobileHeader({
    required this.count,
    required this.onCreateTap,
    this.onNotifyTap,
  });

  final int? count;
  final VoidCallback? onCreateTap;
  final VoidCallback? onNotifyTap;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final colors = context.studio;
    final narrow = MediaQuery.sizeOf(context).width <= 370;
    final gutter = narrow ? 12.0 : 18.0;
    final title = Semantics(
      header: true,
      label: count == null
          ? null
          : '${t.castingsTab}, ${t.castingsCount(count!)}',
      excludeSemantics: count != null,
      child: Text(
        t.castingsTab,
        style: AppText.h1.copyWith(
          fontSize: narrow ? 27 : 31,
          height: 1.14,
          letterSpacing: -1.3,
          color: colors.ink,
        ),
      ),
    );
    final wordmark = Semantics(
      label: 'PK Management',
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: MediaQuery.withNoTextScaling(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'PK',
                style: AppText.h2.copyWith(
                  fontSize: 21,
                  letterSpacing: -1.5,
                  color: colors.accent,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'MANAGEMENT',
                style: AppText.label.copyWith(
                  letterSpacing: narrow ? .5 : 1,
                  color: colors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onNotifyTap != null)
          IconButton(
            tooltip: t.castingsEmptyNotifyAction,
            onPressed: onNotifyTap,
            icon: const Icon(Icons.notifications_none_rounded, size: 21),
            color: colors.muted,
          ),
        if (onCreateTap != null)
          IconButton.filled(
            tooltip: t.createCasting,
            onPressed: onCreateTap,
            icon: Icon(Icons.add_rounded, color: colors.paper),
            style: IconButton.styleFrom(
              fixedSize: const Size(44, 44),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(Tokens.radiusMd),
              ),
            ),
          ),
      ],
    );
    final stack =
        MediaQuery.textScalerOf(context).scale(31) > 36 ||
        (onCreateTap != null && MediaQuery.sizeOf(context).width < 420);
    return Padding(
      padding: EdgeInsets.fromLTRB(gutter, 18, gutter, 12),
      child: stack
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: wordmark,
                      ),
                    ),
                    actions,
                  ],
                ),
                title,
              ],
            )
          : ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  title,
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: wordmark,
                    ),
                  ),
                  actions,
                ],
              ),
            ),
    );
  }
}

Color _stageColor(BuildContext context, CastingProjectStage stage) {
  final colors = context.studio;
  if (stage == CastingProjectStage.acceptingApplications) return colors.accent;
  if (!colors.dark) return castingProjectStageColor(stage);
  return switch (stage) {
    CastingProjectStage.acceptingApplications => colors.accent,
    CastingProjectStage.callback => const Color(0xffc6afff),
    CastingProjectStage.approval => colors.success,
    CastingProjectStage.shoot => colors.amber,
    _ => colors.muted,
  };
}

/// Mobile Studio card: stage and fee first, then the brief and responses.
class _CastingMobileCard extends StatelessWidget {
  const _CastingMobileCard({
    super.key,
    required this.casting,
    required this.panel,
    required this.onDeleteTap,
  });

  final CastingModel casting;
  final Widget panel;
  final VoidCallback? onDeleteTap;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final cover = _firstImageReference(casting);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: context.studio.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cover != null)
            AspectRatio(
              aspectRatio: 16 / 9,
              child: GestureDetector(
                onTap: () => _openReference(context, cover),
                child: CachedNetworkImage(
                  imageUrl: cover.url,
                  fit: BoxFit.cover,
                  alignment: _castingPhotoAlignment,
                  memCacheWidth: 900,
                  placeholder: (_, _) => ColoredBox(color: context.studio.veil),
                  errorWidget: (_, _, _) => ColoredBox(
                    color: context.studio.veil,
                    child: Icon(
                      Icons.broken_image_outlined,
                      color: context.studio.muted,
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: MediaQuery.sizeOf(context).width <= 370 ? 10 : 15,
              vertical: 14,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _stageColor(context, casting.projectStage),
                      ),
                      child: const SizedBox.square(dimension: 7),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        castingProjectStageLabel(context, casting.projectStage),
                        style: AppText.caption.copyWith(
                          color: context.studio.muted,
                          height: 1.35,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (casting.fee.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Semantics(
                          label: t.fee,
                          child: Text(
                            casting.fee,
                            textAlign: TextAlign.end,
                            style: AppText.bodyStrong.copyWith(
                              color: context.studio.ink,
                              height: 1.35,
                              letterSpacing: -.4,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: _CastingBrief(casting: casting)),
                    if (onDeleteTap != null)
                      PopupMenuButton<String>(
                        tooltip: _castingLocaleText(
                          context,
                          'Действия с кастингом',
                          'Casting actions',
                        ),
                        icon: const Icon(Icons.more_vert_rounded),
                        onSelected: (action) {
                          if (action == 'edit') {
                            context.push(Routes.editCasting(casting.id));
                          } else if (action == 'delete') {
                            onDeleteTap?.call();
                          }
                        },
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            value: 'edit',
                            child: Text(_castingLocaleText(
                              context, 'Редактировать кастинг', 'Edit casting',
                            )),
                          ),
                          PopupMenuItem(
                            value: 'delete',
                            child: Text(
                              _castingLocaleText(
                                context,
                                'Удалить кастинг',
                                'Delete casting',
                              ),
                              style: TextStyle(color: context.studio.accent),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                if (casting.rights.isNotEmpty ||
                    casting.extraInfo.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  if (casting.rights.isNotEmpty)
                    _CastingInlineFact(label: t.rights, value: casting.rights),
                  if (casting.extraInfo.isNotEmpty) ...[
                    if (casting.rights.isNotEmpty) const SizedBox(height: 6),
                    _CastingInlineFact(
                      label: _castingLocaleText(
                        context,
                        'Дополнительно',
                        'More',
                      ),
                      value: casting.extraInfo,
                    ),
                  ],
                ],
                if (casting.referenceMedia.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _CastingReferenceGallery(casting: casting, compact: true),
                ],
                if (casting.referenceMedia.isNotEmpty ||
                    casting.rights.isNotEmpty ||
                    casting.extraInfo.isNotEmpty)
                  const SizedBox(height: 12),
                SizedBox(width: double.infinity, child: panel),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Keep a preview of free-form text. Only split a short “place · brief”
/// prefix, without interpreting a sentence as a location.
class _CastingBrief extends StatefulWidget {
  const _CastingBrief({required this.casting});
  final CastingModel casting;

  @override
  State<_CastingBrief> createState() => _CastingBriefState();
}

class _CastingBriefState extends State<_CastingBrief> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.studio;
    final casting = widget.casting;
    final brief = casting.description.trim();
    final separator = brief.indexOf(' · ');
    final prefix =
        separator > 0 &&
            separator <= 40 &&
            !brief.substring(0, separator).contains('\n')
        ? brief.substring(0, separator).trim()
        : '';
    final dates = formatCastingDates(context, casting.datesText);
    final meta = [
      if (prefix.isNotEmpty) prefix,
      if (dates.isNotEmpty) dates,
    ].join(' · ');
    final details = _castingLocaleText(
      context,
      'Описание кастинга',
      'Casting description',
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          casting.title,
          style: AppText.h2.copyWith(
            fontSize: 21,
            height: 1.2,
            letterSpacing: -.65,
            color: colors.ink,
          ),
        ),
        if (meta.isNotEmpty || brief.isNotEmpty) ...[
          const SizedBox(height: 5),
          Row(
            children: [
              Expanded(
                child: Text(
                  meta.isEmpty ? details : meta,
                  style: AppText.small.copyWith(
                    color: colors.muted,
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ),
              if (brief.isNotEmpty) ...[
                const SizedBox(width: 6),
                Icon(
                  _open ? Icons.close_rounded : Icons.info_outline_rounded,
                  size: 16,
                  color: colors.muted,
                ),
              ],
            ],
          ),
        ],
        if (brief.isNotEmpty && (_open || prefix.isEmpty)) ...[
          const SizedBox(height: 8),
          Text(
            brief,
            maxLines: _open ? null : 2,
            overflow: _open ? TextOverflow.visible : TextOverflow.ellipsis,
            style: AppText.small.copyWith(color: colors.ink),
          ),
          const SizedBox(height: 4),
        ],
      ],
    );
    if (brief.isEmpty) return content;
    return Semantics(
      button: true,
      expanded: _open,
      hint: _open
          ? _castingLocaleText(
              context,
              'Свернуть описание',
              'Collapse description',
            )
          : _castingLocaleText(
              context,
              'Показать описание',
              'Show description',
            ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => setState(() => _open = !_open),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: content,
        ),
      ),
    );
  }
}

/// «Label: value» line for secondary facts (rights) on compact cards.
class _CastingInlineFact extends StatelessWidget {
  const _CastingInlineFact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label: ',
            style: AppText.small.copyWith(color: context.studio.muted),
          ),
          TextSpan(
            text: value,
            style: AppText.small.copyWith(color: context.studio.ink),
          ),
        ],
      ),
    );
  }
}

class _CastingsDesktopLayout extends StatelessWidget {
  const _CastingsDesktopLayout({
    required this.search,
    required this.noResults,
    required this.items,
    required this.selected,
    required this.respondingIds,
    required this.responseStatusMap,
    required this.panelFor,
    required this.isAdmin,
    required this.onSelect,
    required this.onCreateTap,
    required this.onDeleteTap,
    required this.onStageTap,
    required this.onReferencesTap,
    required this.onReferenceMediaChanged,
    required this.onRefresh,
  });

  final List<CastingModel> items;
  final CastingModel? selected;
  final Widget search;
  final Widget noResults;
  final Set<String> respondingIds;
  final Map<String, CastingParticipation> responseStatusMap;
  final Widget Function(CastingModel) panelFor;
  final bool isAdmin;
  final ValueChanged<CastingModel> onSelect;
  final VoidCallback? onCreateTap;
  final ValueChanged<String>? onDeleteTap;
  final ValueChanged<CastingModel>? onStageTap;
  final ValueChanged<CastingModel>? onReferencesTap;
  final _ReferenceMediaChanged? onReferenceMediaChanged;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final deleteTap = onDeleteTap;
    final selected = this.selected;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: _castingsListWidth,
          child: _CastingsDesktopQueuePanel(
            search: search,
            items: items,
            selected: selected,
            respondingIds: respondingIds,
            responseStatusMap: responseStatusMap,
            onCreateTap: onCreateTap,
            onSelect: onSelect,
            onRefresh: onRefresh,
          ),
        ),
        VerticalDivider(width: 1, thickness: 1, color: context.studio.line),
        Expanded(
          child: selected == null
              ? noResults
              : _CastingDesktopDetailPanel(
                  casting: selected,
                  key: ValueKey(selected.id),
                  panel: panelFor(selected),
                  isAdmin: isAdmin,
                  onStageTap: onStageTap == null
                      ? null
                      : () => onStageTap!(selected),
                  onReferencesTap: onReferencesTap == null
                      ? null
                      : () => onReferencesTap!(selected),
                  onReferenceMediaChanged: onReferenceMediaChanged,
                  onDeleteTap: deleteTap == null
                      ? null
                      : () => deleteTap(selected.id),
                ),
        ),
      ],
    );
  }
}

class _CastingsDesktopQueuePanel extends StatelessWidget {
  const _CastingsDesktopQueuePanel({
    required this.search,
    required this.items,
    required this.selected,
    required this.respondingIds,
    required this.responseStatusMap,
    required this.onCreateTap,
    required this.onSelect,
    required this.onRefresh,
  });

  final List<CastingModel> items;
  final CastingModel? selected;
  final Widget search;
  final Set<String> respondingIds;
  final Map<String, CastingParticipation> responseStatusMap;
  final VoidCallback? onCreateTap;
  final ValueChanged<CastingModel> onSelect;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.castingsTab,
                      style: AppText.h1.copyWith(
                        color: context.studio.ink,
                        fontSize: 32,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      t.castingsCount(items.length),
                      style: AppText.small.copyWith(
                        color: context.studio.muted,
                      ),
                    ),
                  ],
                ),
              ),
              if (onCreateTap != null)
                Tooltip(
                  message: t.createCasting,
                  child: IconButton.filled(
                    onPressed: onCreateTap,
                    icon: Icon(Icons.add_rounded, color: context.studio.paper),
                    style: IconButton.styleFrom(
                      backgroundColor: context.studio.action,
                      foregroundColor: context.studio.paper,
                      fixedSize: const Size(40, 40),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(Tokens.radiusMd),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: search,
        ),
        Expanded(
          child: RefreshIndicator(
            color: context.studio.accent,
            backgroundColor: context.studio.paper,
            onRefresh: onRefresh,
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final casting = items[index];
                return _CastingListTile(
                  casting: casting,
                  selected: selected?.id == casting.id,
                  status: responseStatusMap[casting.id],
                  isResponding: respondingIds.contains(casting.id),
                  onTap: () => onSelect(casting),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// One row of the desktop list: title, a line of context and the stage.
class _CastingListTile extends StatelessWidget {
  const _CastingListTile({
    required this.casting,
    required this.selected,
    required this.status,
    required this.isResponding,
    required this.onTap,
  });

  final CastingModel casting;
  final bool selected;
  final CastingParticipation? status;
  final bool isResponding;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final colors = context.studio;
    final cover = _firstImageReference(casting);
    final radius = BorderRadius.circular(Tokens.radiusLg);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: colors.paper,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: selected ? colors.accent : colors.line),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          hoverColor: colors.veil,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _CastingStageLabel(casting.projectStage),
                    if (isResponding || status != null)
                      _CastingStatusBadge(
                        label: isResponding
                            ? t.loadingDots
                            : status!.badge(t.localeName == 'ru'),
                        color: isResponding
                            ? colors.muted
                            : status!.entries.length == 1
                            ? studioStatusColor(
                                context,
                                status!.entries.single.status,
                              )
                            : selected
                            ? colors.accent
                            : colors.ink,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (cover != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(Tokens.radiusSm),
                        child: CachedNetworkImage(
                          imageUrl: cover.url,
                          width: 58,
                          height: 64,
                          fit: BoxFit.cover,
                          alignment: _castingPhotoAlignment,
                          memCacheWidth: 200,
                          placeholder: (_, _) => ColoredBox(color: colors.veil),
                          errorWidget: (_, _, _) =>
                              Icon(Icons.image_outlined, color: colors.muted),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            casting.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.h2.copyWith(
                              color: colors.ink,
                              fontSize: 19,
                            ),
                          ),
                          if (casting.description.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              casting.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.small.copyWith(
                                color: colors.muted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (selected) ...[
                      const SizedBox(width: 8),
                      Icon(
                        Icons.chevron_right_rounded,
                        color: colors.accent,
                        size: 20,
                      ),
                    ],
                  ],
                ),
                if (casting.datesText.isNotEmpty ||
                    casting.referenceMedia.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (casting.datesText.isNotEmpty) ...[
                        Icon(
                          Icons.event_outlined,
                          size: 15,
                          color: colors.muted,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            formatCastingDates(context, casting.datesText),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(
                              color: colors.muted,
                            ),
                          ),
                        ),
                      ],
                      if (casting.referenceMedia.isNotEmpty) ...[
                        if (casting.datesText.isNotEmpty)
                          const SizedBox(width: 8),
                        Icon(
                          Icons.attach_file_rounded,
                          size: 15,
                          color: colors.muted,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          '${casting.referenceMedia.length}',
                          style: AppText.caption.copyWith(color: colors.muted),
                        ),
                      ],
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Small coloured status (my response) chip.
class _CastingStatusBadge extends StatelessWidget {
  const _CastingStatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: context.studio.dark ? .12 : .07),
        borderRadius: BorderRadius.circular(Tokens.radiusMd),
      ),
      child: Text(
        label,
        style: AppText.caption.copyWith(
          color: color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Editorial layout of one casting: cover from the first image reference,
/// a large title, the text in a readable column and a sticky-looking side
/// card with the fee, the facts and the one primary action.
class _CastingDesktopDetailPanel extends StatelessWidget {
  const _CastingDesktopDetailPanel({
    super.key,
    required this.casting,
    required this.panel,
    required this.isAdmin,
    required this.onStageTap,
    required this.onReferencesTap,
    required this.onReferenceMediaChanged,
    required this.onDeleteTap,
  });

  final CastingModel casting;
  final Widget panel;
  final bool isAdmin;
  final VoidCallback? onStageTap;
  final VoidCallback? onReferencesTap;
  final _ReferenceMediaChanged? onReferenceMediaChanged;
  final VoidCallback? onDeleteTap;

  @override
  Widget build(BuildContext context) {
    final cover = _firstImageReference(casting);
    final side = _CastingSideCard(
      casting: casting,
      panel: panel,
      isAdmin: isAdmin && onDeleteTap != null,
      onStageTap: onStageTap,
      onReferencesTap: onReferencesTap,
      onDeleteTap: onDeleteTap,
    );
    final t = AppLocalizations.of(context)!;
    final header = _CastingDetailHeader(casting: casting);
    final sections = [
      if (casting.description.isNotEmpty)
        _CastingDetailSection(
          title: t.castingDescriptionLabel,
          text: casting.description,
        ),
      if (casting.rights.isNotEmpty)
        _CastingDetailSection(title: t.rights, text: casting.rights),
      if (casting.extraInfo.isNotEmpty)
        _CastingDetailSection(
          title: _castingLocaleText(context, 'Дополнительно', 'More'),
          text: casting.extraInfo,
        ),
      if (casting.referenceMedia.isNotEmpty)
        _CastingReferenceGallery(
          casting: casting,
          onChanged: onReferenceMediaChanged,
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final twoColumns = constraints.maxWidth >= _castingDetailTwoColumnWidth;
        return ListView(
          padding: const EdgeInsets.fromLTRB(28, 28, 28, 48),
          children: [
            if (cover != null) ...[
              _CastingCover(item: cover),
              const SizedBox(height: 24),
            ],
            if (twoColumns)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _CastingBriefCard(children: [header, ...sections]),
                  ),
                  const SizedBox(width: 24),
                  SizedBox(width: _castingSideCardWidth, child: side),
                ],
              )
            else ...[
              // Keep the action before potentially long text on tablets.
              _CastingBriefCard(children: [header]),
              const SizedBox(height: 16),
              side,
              if (sections.isNotEmpty) ...[
                const SizedBox(height: 16),
                _CastingBriefCard(children: sections),
              ],
            ],
          ],
        );
      },
    );
  }
}

class _CastingBriefCard extends StatelessWidget {
  const _CastingBriefCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: context.studio.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, child) in children.indexed) ...[
            if (index > 0) ...[
              const SizedBox(height: 24),
              Divider(height: 1, thickness: 1, color: context.studio.line),
              const SizedBox(height: 20),
            ],
            child,
          ],
        ],
      ),
    );
  }
}

/// Step 45: «В ленту» + «Ссылка» under the respond button.
class _CastingShareRow extends ConsumerWidget {
  const _CastingShareRow({required this.casting});

  final CastingModel casting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(isAuthenticatedProvider);
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return Row(
      children: [
        if (signedIn && casting.acceptsResponses) ...[
          Expanded(
            child: OutlinedButton.icon(
              onPressed: () async {
                final done = await showRepostDialog(
                  context,
                  title: casting.title,
                  castingId: casting.id,
                );
                if (done && context.mounted) showRepostDone(context);
              },
              icon: const Icon(Icons.repeat_rounded, size: 18),
              label: Text(ru ? 'В ленту' : 'Share'),
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () async {
              await Clipboard.setData(
                ClipboardData(text: publicCastingLink(casting.id)),
              );
              if (!context.mounted) return;
              ScaffoldMessenger.of(context)
                ..hideCurrentSnackBar()
                ..showSnackBar(
                  SnackBar(
                    content: Text(ru ? 'Ссылка скопирована' : 'Link copied'),
                  ),
                );
            },
            icon: const Icon(Icons.link_rounded, size: 18),
            label: Text(ru ? 'Ссылка' : 'Link'),
          ),
        ),
      ],
    );
  }
}

CastingReferenceMedia? _firstImageReference(CastingModel casting) {
  for (final item in casting.referenceMedia) {
    if (item.kind == CastingReferenceMediaKind.image && item.url.isNotEmpty) {
      return item;
    }
  }
  return null;
}

/// Wide cover (first image reference), 21:9, opens the lightbox.
class _CastingCover extends StatelessWidget {
  const _CastingCover({required this.item});

  final CastingReferenceMedia item;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 380),
      child: AspectRatio(
        aspectRatio: 21 / 9,
        child: Material(
          color: context.studio.veil,
          borderRadius: BorderRadius.circular(Tokens.radiusLg),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _openReference(context, item),
            child: CachedNetworkImage(
              imageUrl: item.url,
              fit: BoxFit.cover,
              alignment: _castingPhotoAlignment,
              memCacheWidth: 1600,
              placeholder: (_, _) => ColoredBox(color: context.studio.veil),
              errorWidget: (_, _, _) => Center(
                child: Icon(
                  Icons.broken_image_outlined,
                  color: context.studio.muted,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CastingDetailHeader extends StatelessWidget {
  const _CastingDetailHeader({required this.casting});

  final CastingModel casting;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CastingStageLabel(casting.projectStage),
        const SizedBox(height: 12),
        Semantics(
          header: true,
          child: Text(
            casting.title,
            style: AppText.h1.copyWith(
              color: context.studio.ink,
              fontSize: 32,
              letterSpacing: -.6,
            ),
          ),
        ),
        if (casting.datesText.isNotEmpty) ...[
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                Icons.event_outlined,
                size: 18,
                color: context.studio.accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  formatCastingDates(context, casting.datesText),
                  style: AppText.body.copyWith(color: context.studio.muted),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Side card: fee as the headline, facts, the primary action and the
/// admin tools below a hairline.
class _CastingSideCard extends StatelessWidget {
  const _CastingSideCard({
    required this.casting,
    required this.panel,
    required this.isAdmin,
    required this.onStageTap,
    required this.onReferencesTap,
    required this.onDeleteTap,
  });

  final CastingModel casting;
  final Widget panel;
  final bool isAdmin;
  final VoidCallback? onStageTap;
  final VoidCallback? onReferencesTap;
  final VoidCallback? onDeleteTap;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: context.studio.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (casting.fee.isNotEmpty) ...[
            Text(
              t.fee.toUpperCase(),
              style: AppText.label.copyWith(color: context.studio.muted),
            ),
            const SizedBox(height: 6),
            Text(
              casting.fee,
              style: AppText.h1.copyWith(
                color: context.studio.ink,
                fontSize: 30,
                height: 1.15,
              ),
            ),
            const SizedBox(height: 24),
            Divider(height: 1, thickness: 1, color: context.studio.line),
            const SizedBox(height: 20),
          ],
          _CastingFactRow(
            icon: castingProjectStageIcon(casting.projectStage),
            label: t.castingProjectStageLabel,
            value: castingProjectStageLabel(context, casting.projectStage),
          ),
          if (casting.datesText.isNotEmpty)
            _CastingFactRow(
              icon: Icons.event_outlined,
              label: t.dates,
              value: formatCastingDates(context, casting.datesText),
            ),
          _CastingFactRow(
            icon: Icons.attach_file_rounded,
            label: t.castingReferencesLabel,
            value: casting.referenceMedia.isEmpty
                ? _castingLocaleText(context, 'Нет', 'None')
                : '${casting.referenceMedia.length}',
          ),
          const SizedBox(height: 12),
          panel,
          // Step 45: share to the feed / copy the link.
          const SizedBox(height: 16),
          _CastingShareRow(casting: casting),
          if (isAdmin) ...[
            const SizedBox(height: 24),
            Divider(height: 1, thickness: 1, color: context.studio.line),
            const SizedBox(height: 20),
            Text(
              _castingLocaleText(context, 'УПРАВЛЕНИЕ', 'MANAGE'),
              style: AppText.label.copyWith(color: context.studio.muted),
            ),
            const SizedBox(height: 12),
            _CastingAdminAction(
              icon: Icons.people_outline_rounded,
              label: t.castingResponsesAction,
              onTap: () => context.go(
                '${Routes.adminSelection}/${casting.id}?from=castings',
              ),
            ),
            _CastingAdminAction(
              icon: Icons.edit_outlined,
              label: _castingLocaleText(context, 'Редактировать кастинг', 'Edit casting'),
              onTap: () => context.push(Routes.editCasting(casting.id)),
            ),
            _CastingAdminAction(
              icon: Icons.flag_outlined,
              label: _castingLocaleText(
                context,
                'Сменить этап',
                'Change stage',
              ),
              onTap: onStageTap,
            ),
            _CastingAdminAction(
              icon: Icons.add_photo_alternate_outlined,
              label: _castingLocaleText(
                context,
                'Добавить референсы',
                'Add references',
              ),
              onTap: onReferencesTap,
            ),
            _CastingAdminAction(
              icon: Icons.delete_outline_rounded,
              label: _castingLocaleText(
                context,
                'Удалить кастинг',
                'Delete casting',
              ),
              onTap: onDeleteTap,
              danger: true,
            ),
          ],
        ],
      ),
    );
  }
}

class _CastingFactRow extends StatelessWidget {
  const _CastingFactRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: context.studio.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: AppText.small.copyWith(color: context.studio.muted),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: AppText.smallStrong.copyWith(color: context.studio.ink),
            ),
          ),
        ],
      ),
    );
  }
}

/// One admin tool in the side card: icon, label, chevron.
class _CastingAdminAction extends StatelessWidget {
  const _CastingAdminAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? context.studio.accent : context.studio.ink;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(Tokens.radiusSm),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 12),
              Expanded(
                child: Text(label, style: AppText.small.copyWith(color: color)),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

class _CastingReferenceGallery extends StatefulWidget {
  const _CastingReferenceGallery({
    required this.casting,
    this.onChanged,
    this.compact = false,
  });

  final CastingModel casting;
  final _ReferenceMediaChanged? onChanged;
  final bool compact;

  @override
  State<_CastingReferenceGallery> createState() =>
      _CastingReferenceGalleryState();
}

class _CastingReferenceGalleryState extends State<_CastingReferenceGallery> {
  int? _removing;
  bool _expanded = false;

  Future<void> _remove(int index) async {
    final handler = widget.onChanged;
    if (handler == null || _removing != null) return;
    final casting = widget.casting;
    final items = casting.referenceMedia;
    final t = AppLocalizations.of(context)!;
    final confirmed = await _showCastingDialog<bool>(
      context,
      title: _castingLocaleText(
        context,
        'Убрать референс из кастинга?',
        'Remove reference from casting?',
      ),
      body: _referenceLabel(context, items[index]),
      actions: (ctx) => [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(t.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(_castingLocaleText(ctx, 'Убрать', 'Remove')),
        ),
      ],
    );
    if (!mounted ||
        confirmed != true ||
        widget.onChanged == null ||
        widget.casting != casting ||
        _removing != null) {
      return;
    }
    setState(() => _removing = index);
    try {
      await handler(casting, List.of(items)..removeAt(index));
    } finally {
      if (mounted) setState(() => _removing = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.casting.referenceMedia;
    final t = AppLocalizations.of(context)!;
    final editable = widget.onChanged != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CastingSectionLabel(t.castingReferencesLabel),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 10.0;
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final minWidth = (editable ? 240 : 212) * scale.clamp(1, 2);
            final count = ((constraints.maxWidth + gap) / (minWidth + gap))
                .floor()
                .clamp(1, 3);
            final limit = count * 2;
            final collapsible = widget.compact && items.length > limit;
            final visible = collapsible && !_expanded ? limit : items.length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var start = 0; start < visible; start += count) ...[
                  if (start > 0) const SizedBox(height: gap),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (
                          int index = start;
                          index < start + count;
                          index++
                        ) ...[
                          if (index > start) const SizedBox(width: gap),
                          Expanded(
                            child: index >= visible
                                ? const SizedBox.shrink()
                                : _CastingReferenceTile(
                                    item: items[index],
                                    editable: editable,
                                    removing: _removing == index,
                                    onRemove: _removing == null
                                        ? () => _remove(index)
                                        : null,
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                if (collapsible)
                  TextButton.icon(
                    onPressed: () => setState(() => _expanded = !_expanded),
                    icon: Icon(
                      _expanded ? Icons.expand_less : Icons.expand_more,
                    ),
                    label: Text(
                      _expanded
                          ? _castingLocaleText(context, 'Свернуть', 'Show less')
                          : _castingLocaleText(
                              context,
                              'Все референсы (${items.length})',
                              'All references (${items.length})',
                            ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

String _referenceKind(BuildContext context, CastingReferenceMedia item) =>
    castingReferenceMediaKindLabel(
      item.kind,
      isRu: Localizations.localeOf(context).languageCode == 'ru',
    );

String _referenceLabel(BuildContext context, CastingReferenceMedia item) =>
    item.name.trim().isEmpty ? _referenceKind(context, item) : item.name.trim();

Future<void> _openReference(
  BuildContext context,
  CastingReferenceMedia item,
) async {
  final uri = Uri.tryParse(item.url.trim());
  if (uri != null &&
      (uri.scheme == 'https' || uri.scheme == 'http') &&
      uri.host.isNotEmpty) {
    switch (item.kind) {
      case CastingReferenceMediaKind.image:
        _showCastingReferenceLightbox(context, item);
        return;
      case CastingReferenceMediaKind.video:
        context.push(Routes.modelVideoLocation('casting'), extra: item.url);
        return;
      case CastingReferenceMediaKind.file:
        try {
          if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
            return;
          }
        } catch (_) {
          // A platform may have no handler. Do not log signed media URLs.
        }
    }
  }
  if (!context.mounted) return;
  _showSnack(
    context,
    _castingLocaleText(
      context,
      'Не удалось открыть референс. Попробуйте ещё раз.',
      'Could not open the reference. Try again.',
    ),
  );
}

class _CastingReferenceTile extends StatelessWidget {
  const _CastingReferenceTile({
    required this.item,
    required this.editable,
    required this.removing,
    this.onRemove,
  });

  final CastingReferenceMedia item;
  final bool editable;
  final bool removing;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final colors = context.studio;
    final label = _referenceLabel(context, item);
    final kind = _referenceKind(context, item);
    final isFile = item.kind == CastingReferenceMediaKind.file;
    final isVideo = item.kind == CastingReferenceMediaKind.video;
    final preview = isVideo ? item.previewUrl.trim() : item.url.trim();
    final hasPhoto = !isFile && preview.isNotEmpty;
    final icon = isFile ? Icons.description_outlined : Icons.play_arrow_rounded;
    final radius = BorderRadius.circular(Tokens.radiusMd);
    final thumbnail = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: colors.veil,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Icon(icon, size: 23, color: colors.accent),
    );
    return Material(
      color: colors.paper,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: colors.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              label: label == kind ? kind : '$kind: $label',
              excludeSemantics: true,
              onTap: () => _openReference(context, item),
              child: Tooltip(
                message: label,
                child: InkWell(
                  onTap: () => _openReference(context, item),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        if (hasPhoto)
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox.square(
                              dimension: 54,
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  CachedNetworkImage(
                                    imageUrl: preview,
                                    fit: BoxFit.cover,
                                    alignment: _castingPhotoAlignment,
                                    memCacheWidth: 216,
                                    maxWidthDiskCache: 432,
                                    placeholder: (_, _) =>
                                        ColoredBox(color: colors.veil),
                                    errorWidget: (_, _, _) => ColoredBox(
                                      color: colors.veil,
                                      child: isVideo
                                          ? null
                                          : Icon(
                                              Icons.broken_image_outlined,
                                              color: colors.muted,
                                            ),
                                    ),
                                  ),
                                  if (isVideo)
                                    const Center(
                                      child: CircleAvatar(
                                        radius: 14,
                                        backgroundColor: Colors.black87,
                                        child: Icon(
                                          Icons.play_arrow_rounded,
                                          size: 21,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          )
                        else
                          thumbnail,
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (label != kind)
                                Text(
                                  kind,
                                  style: AppText.caption.copyWith(
                                    color: colors.muted,
                                  ),
                                ),
                              Text(
                                label,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: AppText.smallStrong.copyWith(
                                  color: colors.ink,
                                  height: 1.3,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (isFile && !editable) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.open_in_new_rounded,
                            color: colors.muted,
                            size: 16,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (editable)
            IconButton(
              tooltip: _castingLocaleText(
                context,
                'Убрать референс: $label',
                'Remove reference: $label',
              ),
              onPressed: onRemove,
              color: colors.muted,
              icon: removing
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.close_rounded, size: 18),
            ),
        ],
      ),
    );
  }
}

void _showCastingReferenceLightbox(
  BuildContext context,
  CastingReferenceMedia item,
) {
  // A route rather than a dialog, so the browser «Back» closes it.
  context.push(Routes.castingReference, extra: item);
}

/// Full-screen casting reference (`/castings/reference`, item in `extra`).
class CastingReferenceLightboxPage extends StatelessWidget {
  const CastingReferenceLightboxPage({super.key, required this.item});

  final CastingReferenceMedia item;

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: const Color(0xDD000000),
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
              child: const ColoredBox(color: Colors.transparent),
            ),
          ),
          Positioned.fill(
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(Tokens.radiusLg),
                      child: CachedNetworkImage(
                        imageUrl: item.url,
                        fit: BoxFit.contain,
                        placeholder: (_, _) =>
                            const ColoredBox(color: Color(0x22000000)),
                        errorWidget: (_, _, _) => const Icon(
                          Icons.broken_image_rounded,
                          color: Colors.white,
                          size: 44,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 18,
            right: 18,
            child: SafeArea(
              child: IconButton.filled(
                tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.92),
                  foregroundColor: Tokens.text,
                ),
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Section label paired with the fee and management labels in the side card.
class _CastingSectionLabel extends StatelessWidget {
  const _CastingSectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: AppText.label.copyWith(color: context.studio.muted),
    );
  }
}

class _CastingDetailSection extends StatelessWidget {
  const _CastingDetailSection({required this.title, required this.text});

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _CastingSectionLabel(title),
        const SizedBox(height: 10),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Text(
            text,
            style: AppText.body.copyWith(color: context.studio.ink),
          ),
        ),
      ],
    );
  }
}

class _CastingStageLabel extends StatelessWidget {
  const _CastingStageLabel(this.stage);

  final CastingProjectStage stage;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: _stageColor(context, stage),
            shape: BoxShape.circle,
          ),
          child: const SizedBox.square(dimension: 8),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            castingProjectStageLabel(context, stage),
            style: AppText.smallStrong.copyWith(
              color: context.studio.muted,
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}

class _CastingStagePickerTile extends StatelessWidget {
  const _CastingStagePickerTile({
    required this.stage,
    required this.selected,
    required this.onTap,
  });

  final CastingProjectStage stage;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? context.studio.action : context.studio.veil,
      borderRadius: BorderRadius.circular(Tokens.radiusMd),
      child: InkWell(
        borderRadius: BorderRadius.circular(Tokens.radiusMd),
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: Tokens.controlHeight),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            children: [
              Icon(
                castingProjectStageIcon(stage),
                color: selected
                    ? context.studio.paper
                    : _stageColor(context, stage),
                size: 18,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  castingProjectStageLabel(context, stage),
                  style: AppText.smallStrong.copyWith(
                    color: selected ? context.studio.paper : context.studio.ink,
                  ),
                ),
              ),
              if (selected)
                Icon(
                  Icons.check_rounded,
                  color: context.studio.paper,
                  size: 18,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
