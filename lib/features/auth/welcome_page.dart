import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/locale_provider.dart';
import '../../core/router.dart';
import '../../gen_l10n/app_localizations.dart';
import '../../ui/brand/appearance_button.dart';
import '../../ui/brand/ui_constants.dart';

/// Public entry only. /login opens its own sheet above this page, including
/// when reached directly from a shared link.
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  static const _backdrop = Color(0xff101010);

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final inset = MediaQuery.paddingOf(context);
    final compact =
        size.width > size.height && size.height < 500 && size.width >= 640;
    final wide = size.width >= kAuthDesktopBreakpoint || compact;
    final side = wide && !compact
        ? size.width * .054
        : size.width < 390
        ? 18.0
        : 22.0;
    final photoTop = wide ? 0.0 : inset.top + 8;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: _backdrop,
        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: photoTop,
              left: 0,
              right: wide ? size.width * .24 : 0,
              bottom: wide ? 0 : (size.height * .1).clamp(0, 68),
              child: Image.asset(
                'assets/images/auth-hero.jpg',
                fit: BoxFit.cover,
                alignment: wide
                    ? const Alignment(0, -.78)
                    : const Alignment(-.25, -1),
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
            if (wide)
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0x00101010), Color(0xd9101010), _backdrop],
                    stops: [.41, .57, .76],
                  ),
                ),
              ),
            SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: size.height),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: const [
                            _backdrop,
                            _backdrop,
                            Color(0xa6101010),
                            Color(0x00101010),
                          ],
                          stops: [
                            0,
                            wide
                                ? 0
                                : (photoTop / (inset.top + 90)).clamp(0, .70),
                            .74,
                            1,
                          ],
                        ),
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          side + inset.left,
                          inset.top +
                              (compact
                                  ? 6
                                  : wide
                                  ? 28
                                  : 10),
                          side + inset.right,
                          compact
                              ? 10
                              : wide
                              ? 48
                              : 32,
                        ),
                        child: _WelcomeHeader(wide: wide && !compact),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: wide
                            ? null
                            : const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color(0x00101010),
                                  Color(0xd4101010),
                                  _backdrop,
                                ],
                                stops: [0, .21, .76],
                              ),
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          wide ? size.width * .57 : side + inset.left,
                          compact
                              ? 0
                              : wide
                              ? 20
                              : size.height < 750
                              ? 68
                              : 106,
                          side + inset.right,
                          inset.bottom +
                              (compact
                                  ? 0
                                  : wide
                                  ? 66
                                  : 12),
                        ),
                        child: _WelcomeActions(
                          wide: wide && !compact,
                          compact: compact,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WelcomeHeader extends ConsumerWidget {
  const _WelcomeHeader({required this.wide});
  final bool wide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = AppLocalizations.of(context)!;
    final ru = t.localeName.startsWith('ru');
    final markSize = wide ? 54.0 : 40.0;
    final narrow =
        MediaQuery.sizeOf(context).width < 380 ||
        MediaQuery.textScalerOf(context).scale(13) > 16;
    return Row(
      children: [
        ClipOval(
          child: ColoredBox(
            color: Tokens.bg,
            child: Image.asset(
              'assets/images/pk-logo-red-512.png',
              width: markSize,
              height: markSize,
              excludeFromSemantics: true,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'PK MANAGEMENT',
                style: AppText.smallStrong.copyWith(
                  color: Tokens.textOnDark,
                  letterSpacing: wide ? 1.6 : 1.04,
                  fontSize: wide ? 17 : 12.5,
                ),
              ),
            ),
          ),
        ),
        Tooltip(
          message: ru ? 'English' : 'Русский',
          child: TextButton.icon(
            onPressed: () => ref
                .read(localeProvider.notifier)
                .setLocale(Locale(ru ? 'en' : 'ru')),
            style: TextButton.styleFrom(
              foregroundColor: Tokens.textOnDark,
              padding: EdgeInsets.symmetric(horizontal: narrow ? 4 : 8),
              minimumSize: const Size(44, 44),
              textStyle: AppText.smallStrong.copyWith(fontSize: wide ? 15 : 13),
            ),
            icon: narrow ? null : const Icon(Icons.language_rounded, size: 17),
            label: Text(ru ? 'RU' : 'EN'),
          ),
        ),
        if (ModalRoute.isCurrentOf(context) ?? true)
          const AppearanceButton(color: Tokens.textOnDark)
        else
          const SizedBox.square(dimension: 48),
        const SizedBox(width: 4),
        FilledButton(
          onPressed: () => context.go(Routes.login),
          style: FilledButton.styleFrom(
            foregroundColor: Tokens.text,
            backgroundColor: Tokens.bg,
            minimumSize: Size(0, wide ? 44 : 36),
            padding: EdgeInsets.symmetric(
              horizontal: wide
                  ? 22
                  : narrow
                  ? 10
                  : 16,
            ),
            textStyle: wide ? AppText.bodyStrong : AppText.smallStrong,
            shape: const StadiumBorder(),
          ),
          child: Text(t.signInTitle),
        ),
      ],
    );
  }
}

class _WelcomeActions extends StatelessWidget {
  const _WelcomeActions({required this.wide, required this.compact});
  final bool wide;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final width = MediaQuery.sizeOf(context).width;
    final titleSize = compact
        ? 22.0
        : wide
        ? (width * .032).clamp(29.0, 56.0)
        : width < 385
        ? 27.0
        : 30.5;
    final buttonText = AppText.button.copyWith(
      fontSize: wide ? 18 : 16,
      letterSpacing: -.2,
    );
    final padding = EdgeInsets.symmetric(
      horizontal: wide ? 24 : 18,
      vertical: 12,
    );
    final minimum = Size(
      0,
      compact
          ? 46
          : wide
          ? 62
          : 54,
    );

    Widget label(String value) => Row(
      children: [
        Expanded(child: Text(value)),
        const SizedBox(width: 8),
        const Icon(Icons.arrow_forward_rounded, size: 21),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t.welcomeHeadline,
          style: AppText.h1.copyWith(
            color: Tokens.textOnDark,
            fontSize: titleSize,
            height: 1.04,
            letterSpacing: -titleSize * .04,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          t.welcomeGuestHint,
          style: AppText.small.copyWith(
            color: const Color(0xffececec),
            fontSize: wide ? 18 : 14,
            letterSpacing: -.2,
            height: 1.32,
          ),
        ),
        SizedBox(
          height: compact
              ? 12
              : wide
              ? 32
              : 22,
        ),
        FilledButton(
          onPressed: () => context.go(Routes.castings),
          style: FilledButton.styleFrom(
            foregroundColor: Tokens.text,
            backgroundColor: Tokens.bg,
            textStyle: buttonText,
            minimumSize: minimum,
            padding: padding,
          ),
          child: label(t.welcomeCastings),
        ),
        const SizedBox(height: 11),
        OutlinedButton(
          onPressed: () => context.go(Routes.search),
          style: OutlinedButton.styleFrom(
            foregroundColor: Tokens.textOnDark,
            side: const BorderSide(color: Colors.white60),
            textStyle: buttonText,
            minimumSize: minimum,
            padding: padding,
          ),
          child: label(t.welcomeTalent),
        ),
        const SizedBox(height: 5),
        TextButton.icon(
          onPressed: () => context.go(Routes.register),
          style: TextButton.styleFrom(
            foregroundColor: Tokens.textOnDark,
            textStyle: AppText.button.copyWith(fontSize: wide ? 17 : 15),
          ),
          icon: const Icon(Icons.add_rounded, size: 19),
          label: Text(t.welcomePortfolio),
        ),
      ],
    );
  }
}
