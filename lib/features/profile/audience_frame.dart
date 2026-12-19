import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/pop_or.dart';
import '../../core/router.dart';
import '../../ui/brand/appearance_button.dart';
import '../../ui/brand/design_tokens.dart';
import '../../ui/brand/studio_theme.dart';

enum AudienceTab {
  following(Routes.following, 'Подписки', 'Following'),
  followers('${Routes.following}?tab=followers', 'Подписчики', 'Followers'),
  publications(Routes.publications, 'Публикации', 'Posts');

  const AudienceTab(this.location, this.ru, this.en);
  final String location, ru, en;
}

/// One review surface for publication, disclosure and unfollow confirmations.
class AudienceDialog extends StatelessWidget {
  const AudienceDialog({
    super.key,
    required this.title,
    required this.action,
    required this.child,
    this.enabled = true,
  });
  final String title, action;
  final Widget child;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    final mobile = MediaQuery.sizeOf(context).width < 600;
    final radius = Radius.circular(mobile ? 24 : 18);
    return Dialog(
      backgroundColor: c.paper,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      alignment: mobile ? Alignment.bottomCenter : Alignment.center,
      insetPadding: mobile ? EdgeInsets.zero : const EdgeInsets.all(32),
      shape: RoundedRectangleBorder(
        borderRadius: mobile
            ? BorderRadius.vertical(top: radius)
            : BorderRadius.all(radius),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: AppText.h2.copyWith(
                          color: c.ink,
                          letterSpacing: -.55,
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    onPressed: () => Navigator.pop(context),
                    icon: Icon(Icons.close, color: c.muted, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              DefaultTextStyle(
                style: AppText.small.copyWith(color: c.muted),
                child: child,
              ),
              const SizedBox(height: 18),
              FilledButton(
                onPressed: enabled ? () => Navigator.pop(context, true) : null,
                child: Text(action, textAlign: TextAlign.center),
              ),
              const SizedBox(height: 8),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: c.veil,
                  foregroundColor: c.ink,
                ),
                onPressed: () => Navigator.pop(context),
                child: Text(ru ? 'Отмена' : 'Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keep account links independently addressable. Only the current tab loads.
class AudienceFrame extends StatelessWidget {
  const AudienceFrame({super.key, required this.tab, required this.body});
  final AudienceTab tab;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width >= 900;
    final compact =
        width < 410 || MediaQuery.textScalerOf(context).scale(14) > 16;
    final title = ru ? 'Мой аккаунт' : 'My account';
    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                width < 360 ? 12 : 16,
                desktop ? 24 : 8,
                width < 360 ? 12 : 16,
                0,
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: title,
                        onPressed: () =>
                            popOr(context, () => context.go(Routes.me)),
                        icon: const Icon(Icons.arrow_back_rounded, size: 21),
                      ),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: FittedBox(
                            alignment: Alignment.centerLeft,
                            fit: BoxFit.scaleDown,
                            child: Text(
                              title,
                              style: AppText.h1.copyWith(
                                fontSize: desktop ? 32 : 26,
                                letterSpacing: -1.1,
                                color: c.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (!desktop) ...[
                        const SizedBox(width: 8),
                        Text.rich(
                          TextSpan(
                            children: [
                              TextSpan(
                                text: 'PK',
                                style: TextStyle(
                                  fontSize: 22,
                                  color: c.accent,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1.6,
                                ),
                              ),
                              if (!compact)
                                const TextSpan(text: '  MANAGEMENT'),
                            ],
                          ),
                          textScaler: TextScaler.noScaling,
                          style: AppText.label.copyWith(
                            color: c.ink,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.15,
                          ),
                        ),
                        const AppearanceButton(),
                      ],
                    ],
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: desktop
                          ? WrapAlignment.start
                          : WrapAlignment.spaceBetween,
                      spacing: desktop ? 36 : 8,
                      children: [
                        for (final item in AudienceTab.values)
                          Semantics(
                            button: true,
                            selected: item == tab,
                            child: InkWell(
                              onTap: item == tab
                                  ? null
                                  : () {
                                      if (context.canPop()) {
                                        context.pushReplacement(item.location);
                                      } else {
                                        context.go(item.location);
                                      }
                                    },
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                  minWidth: 44,
                                ),
                                decoration: BoxDecoration(
                                  border: Border(
                                    bottom: BorderSide(
                                      width: 2,
                                      color: item == tab
                                          ? c.accent
                                          : Colors.transparent,
                                    ),
                                  ),
                                ),
                                child: Center(
                                  widthFactor: 1,
                                  child: Text(
                                    ru ? item.ru : item.en,
                                    style: AppText.smallStrong.copyWith(
                                      fontSize: width < 360 ? 13 : 14,
                                      color: item == tab ? c.accent : c.muted,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: c.line),
                  Expanded(
                    child: KeyedSubtree(key: ValueKey(tab), child: body),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
