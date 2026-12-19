import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/auth_providers.dart';
import '../../core/pop_or.dart';
import '../../core/router.dart';
import '../../gen_l10n/app_localizations.dart';
import '../../ui/brand/appearance_button.dart';
import '../../ui/brand/design_tokens.dart';
import '../../ui/brand/studio_theme.dart';
import 'profile_analytics.dart';

enum _Metric { views, selections, chats }

class ProfileAnalyticsStudio extends ConsumerStatefulWidget {
  const ProfileAnalyticsStudio({super.key});
  @override
  ConsumerState<ProfileAnalyticsStudio> createState() => _AnalyticsState();
}

class _AnalyticsState extends ConsumerState<ProfileAnalyticsStudio> {
  _Metric metric = _Metric.views;
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final c = context.studio;
    final viewer = ref.watch(currentUserIdProvider);
    final data = viewer == null ? null : ref.watch(profileAnalyticsProvider);
    final desktop = MediaQuery.sizeOf(context).width >= 900;
    void reload() => ref.invalidate(profileAnalyticsProvider);
    void account() => context.go(Routes.me);
    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: desktop ? 1000 : 600),
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                desktop ? 32 : 20,
                desktop ? 22 : 6,
                desktop ? 32 : 20,
                32,
              ),
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: t.analyticsAccount,
                      onPressed: () => popOr(context, account),
                      icon: const Icon(Icons.arrow_back_rounded),
                    ),
                    if (!desktop)
                      Expanded(
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: 'PK',
                                    style: TextStyle(
                                      color: c.accent,
                                      fontSize: 23,
                                      letterSpacing: -1.6,
                                    ),
                                  ),
                                  const TextSpan(text: '  MANAGEMENT'),
                                ],
                              ),
                              textScaler: TextScaler.noScaling,
                              style: AppText.label.copyWith(
                                color: c.ink,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.5,
                              ),
                            ),
                          ),
                        ),
                      )
                    else
                      Expanded(
                        child: Text(
                          t.analyticsAccount,
                          style: AppText.smallStrong.copyWith(color: c.muted),
                        ),
                      ),
                    if (!desktop) const AppearanceButton(),
                  ],
                ),
                const SizedBox(height: 13),
                Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: FittedBox(
                          alignment: Alignment.centerLeft,
                          fit: BoxFit.scaleDown,
                          child: Text(
                            t.analyticsTitle,
                            maxLines: 1,
                            style: AppText.h1.copyWith(
                              color: c.ink,
                              fontWeight: FontWeight.w600,
                              fontSize: desktop ? 38 : 32,
                              letterSpacing: -.85,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (data != null)
                      IconButton(
                        tooltip: t.analyticsReload,
                        onPressed: data.isLoading ? null : reload,
                        icon: Icon(
                          Icons.refresh_rounded,
                          color: c.muted,
                          size: 22,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                if (data == null)
                  _Notice(
                    title: t.signInTitle,
                    onTap: () => context.go(Routes.login),
                    action: t.signInTitle,
                  )
                else ...[
                  if (data.isRefreshing)
                    LinearProgressIndicator(
                      color: c.accent,
                      backgroundColor: c.veil,
                    ),
                  data.when(
                    loading: () => Padding(
                      padding: const EdgeInsets.only(top: 44),
                      child: Center(
                        child: CircularProgressIndicator(color: c.accent),
                      ),
                    ),
                    error: (_, _) => _Notice(
                      title: t.analyticsUnavailable,
                      action: t.analyticsRetry,
                      onTap: reload,
                    ),
                    data: (summary) => summary.profileCount == 0
                        ? _Notice(
                            title: t.analyticsNoProfiles,
                            hint: t.analyticsNoProfilesHint,
                            action: t.analyticsGoAccount,
                            onTap: account,
                          )
                        : _Breakdown(
                            summary: summary,
                            metric: metric,
                            onChange: (m) => setState(() => metric = m),
                          ),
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

class _Breakdown extends StatelessWidget {
  const _Breakdown({
    required this.summary,
    required this.metric,
    required this.onChange,
  });
  final ProfileAnalyticsSummary summary;
  final _Metric metric;
  final ValueChanged<_Metric> onChange;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final c = context.studio;
    final fmt = NumberFormat.decimalPattern(t.localeName);
    final rows = summary.profiles;
    final (label, total, note) = switch (metric) {
      _Metric.views => (
        t.analyticsViewsTotal,
        summary.views,
        t.analyticsViewsNote,
      ),
      _Metric.selections => (
        t.analyticsSelectionsTotal,
        summary.selectionAdds,
        t.analyticsSelectionsNote,
      ),
      _Metric.chats => (
        t.analyticsChatsTotal,
        summary.invitations,
        t.analyticsChatsNote,
      ),
    };
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    final caption = AppText.small.copyWith(
      color: c.muted,
      fontWeight: FontWeight.w500,
    );
    final overview = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 14,
          runSpacing: 6,
          children: [
            Text.rich(
              TextSpan(
                text: t.analyticsAllProfiles,
                children: [
                  TextSpan(
                    text: '  ${fmt.format(summary.profileCount)}',
                    style: TextStyle(
                      color: c.accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              style: caption,
            ),
            Text(t.analyticsAllTime, style: caption),
          ],
        ),
        const SizedBox(height: 22),
        _Selector(selected: metric, onChange: onChange),
        const SizedBox(height: 23),
        Semantics(
          liveRegion: true,
          label: '$label: ${fmt.format(total)}',
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  fmt.format(total),
                  key: const ValueKey('analytics-total'),
                  maxLines: 1,
                  style: AppText.h1.copyWith(
                    color: c.accent,
                    fontSize: 62,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -1.7,
                    height: 1.04,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(label, style: caption),
            ],
          ),
        ),
        if (summary.views == 0 &&
            summary.selectionAdds == 0 &&
            summary.invitations == 0)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              t.analyticsNoActivity,
              style: AppText.smallStrong.copyWith(color: c.ink),
            ),
          ),
      ],
    );
    final hint = Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(Icons.info_outline_rounded, color: c.muted, size: 17),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              note,
              style: AppText.small.copyWith(color: c.muted, fontSize: 13),
            ),
          ),
        ],
      ),
    );
    final details = rows == null
        ? Text(
            t.analyticsTotalsOnly,
            style: AppText.body.copyWith(color: c.ink),
          )
        : Column(
            children: [
              for (final row in rows)
                _ProfileLine(
                  key: ValueKey(row.id),
                  name: row.name.isEmpty ? t.profileNoName : row.name,
                  value: fmt.format(switch (metric) {
                    _Metric.views => row.views,
                    _Metric.selections => row.selectionAdds,
                    _Metric.chats => row.chats,
                  }),
                ),
            ],
          );
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= 810 && !largeText) {
          return Padding(
            padding: const EdgeInsets.only(top: 18),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: Column(children: [overview, hint])),
                const SizedBox(width: 64),
                Expanded(flex: 6, child: details),
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [overview, const SizedBox(height: 16), details, hint],
        );
      },
    );
  }
}

class _Selector extends StatelessWidget {
  const _Selector({required this.selected, required this.onChange});
  final _Metric selected;
  final ValueChanged<_Metric> onChange;
  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final c = context.studio;
    Widget tab(_Metric m) {
      final active = m == selected;
      return Semantics(
        selected: active,
        child: TextButton(
          key: ValueKey('analytics-${m.name}'),
          onPressed: () => onChange(m),
          style: TextButton.styleFrom(
            backgroundColor: active
                ? (c.dark ? c.line : c.paper)
                : Colors.transparent,
            foregroundColor: active ? c.ink : c.muted,
            minimumSize: const Size(0, 44),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: const StadiumBorder(),
            textStyle: AppText.smallStrong.copyWith(
              fontSize: 13,
              letterSpacing: -.2,
            ),
          ),
          child: Text(switch (m) {
            _Metric.views => t.analyticsViewsTab,
            _Metric.selections => t.analyticsSelectionsTab,
            _Metric.chats => t.chatsTab,
          }, textAlign: TextAlign.center),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final stacked =
            box.maxWidth <
            274 * MediaQuery.textScalerOf(context).scale(13) / 13;
        return Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: c.veil,
            borderRadius: BorderRadius.circular(26),
          ),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _Metric.values.map(tab).toList(),
                )
              : Row(
                  children: [
                    Expanded(flex: 13, child: tab(_Metric.views)),
                    Expanded(flex: 12, child: tab(_Metric.selections)),
                    Expanded(flex: 8, child: tab(_Metric.chats)),
                  ],
                ),
        );
      },
    );
  }
}

class _ProfileLine extends StatelessWidget {
  const _ProfileLine({super.key, required this.name, required this.value});
  final String name;
  final String value;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final initials = name
        .split(RegExp(r'\s+'))
        .take(2)
        .map((w) => w.characters.first)
        .join()
        .toUpperCase();
    final title = Text(
      name,
      style: AppText.bodyStrong.copyWith(color: c.ink, fontSize: 15),
    );
    final number = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        value,
        maxLines: 1,
        style: AppText.h2.copyWith(
          fontSize: 21,
          color: c.ink,
          letterSpacing: -.35,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    return Semantics(
      label: '$name: $value',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.line)),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 46,
              alignment: Alignment.center,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: c.veil,
                borderRadius: BorderRadius.circular(12),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  initials,
                  style: AppText.smallStrong.copyWith(color: c.accent),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final stacked =
                      MediaQuery.textScalerOf(context).scale(15) > 19 ||
                      value.length >= 8;
                  if (stacked) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [title, number],
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: title),
                      const SizedBox(width: 10),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: box.maxWidth * .46,
                        ),
                        child: number,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.title,
    required this.action,
    required this.onTap,
    this.hint,
  });
  final String title;
  final String? hint;
  final String action;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Padding(
      padding: const EdgeInsets.only(top: 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(title, style: AppText.h2.copyWith(color: c.ink)),
          ),
          if (hint != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(hint!, style: AppText.small.copyWith(color: c.muted)),
            ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: onTap,
            child: Text(action, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}
