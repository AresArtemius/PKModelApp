import 'package:flutter/material.dart';
import '../../ui/brand/studio_theme.dart';
import 'package:go_router/go_router.dart';

import '../../core/router.dart';
import '../../gen_l10n/app_localizations.dart';
import '../../ui/brand/brand_pill_button.dart';
import '../../ui/brand/brand_theme.dart';
import '../../ui/brand/ui_constants.dart';
import 'auth_v2_widgets.dart';

class AuthRequiredPage extends StatelessWidget {
  const AuthRequiredPage({super.key, this.next = ''});

  /// The page the person came from. Signing in leads back there; a new
  /// registration keeps its own steps. Only a path inside the app is passed
  /// on.
  final String next;

  String get _login {
    final target = next.trim();
    if (!target.startsWith('/') || target.startsWith('//')) return Routes.login;
    return '${Routes.login}?next=${Uri.encodeComponent(target)}';
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    if (uiV2) {
      final ru = Localizations.localeOf(context).languageCode == 'ru';
      return Scaffold(
        backgroundColor: context.studio.canvas,
        body: AuthPageFrame(
          topBar: Row(
            children: [
              AuthBackLink(
                label: ru ? 'На главную' : 'Home',
                onTap: () => context.go(Routes.castings),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: context.studio.veil,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.lock_outline_rounded,
                  color: context.studio.ink,
                  size: 26,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                ru ? 'Нужен аккаунт' : 'Sign in required',
                style: AppText.h1.copyWith(color: context.studio.ink),
              ),
              const SizedBox(height: 8),
              Text(
                t.notRegisteredMessage,
                style: AppText.small.copyWith(color: context.studio.muted),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => context.go(Routes.register),
                child: Text(t.signUp),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => context.go(_login),
                child: Text(t.signInTitle),
              ),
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
              padding: kAuthRequiredPagePad,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: kGap8),
                  Container(
                    padding: kAuthRequiredCardPad,
                    decoration: authRequiredCardDecoration(),
                    child: Column(
                      children: [
                        Text(
                          t.notRegisteredTitle,
                          textAlign: TextAlign.center,
                          style: kAuthRequiredTitleStyle,
                        ),
                        const SizedBox(height: kGap10),
                        Text(
                          t.notRegisteredMessage,
                          textAlign: TextAlign.center,
                          style: kAuthRequiredMessageStyle,
                        ),
                      ],
                    ),
                  ),
                  const Spacer(),
                  BrandPillButton(
                    label: t.registerUpper,
                    style: BrandPillStyle.dark,
                    onTap: () => context.go(Routes.register),
                  ),
                  const SizedBox(height: kGap12),
                  BrandPillButton(
                    label: t.signInUpper,
                    style: BrandPillStyle.light,
                    onTap: () => context.go(_login),
                  ),
                  const SizedBox(height: kGap6),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
