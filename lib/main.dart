import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/account_profile_service.dart';
import 'core/app_logger.dart';
import 'core/auth_providers.dart';
import 'core/go_router_provider.dart';
import 'core/push_notifications_service.dart';
import 'core/error_reporting.dart';
import 'core/release_update.dart';
import 'gen_l10n/app_localizations.dart';
import 'core/locale_provider.dart';
import 'core/appearance_provider.dart';
import 'ui/brand/studio_theme.dart';
import 'ui/brand/startup_screen.dart';

Widget _buildBaseApp(
  BuildContext context, {
  required Locale? locale,
  required ThemeMode mode,
  Widget? home,
  RouterConfig<Object>? routerConfig,
  String Function(BuildContext)? onGenerateTitle,
}) {
  assert(
    (routerConfig != null) ^ (home != null),
    'Provide either routerConfig or home (exactly one).',
  );
  if (routerConfig != null) {
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      locale: locale,
      supportedLocales: _kSupportedLocales,
      localizationsDelegates: _kLocalizationsDelegates,
      onGenerateTitle: onGenerateTitle,
      theme: StudioPalette.lightTheme,
      darkTheme: StudioPalette.darkTheme,
      themeMode: mode,
      themeAnimationDuration: StudioPalette.transitionDuration(context),
      themeAnimationCurve: StudioPalette.transitionCurve,
      builder: (context, child) => _WebAppFrame(child: child),
      routerConfig: routerConfig,
    );
  }

  return MaterialApp(
    debugShowCheckedModeBanner: false,
    locale: locale,
    supportedLocales: _kSupportedLocales,
    localizationsDelegates: _kLocalizationsDelegates,
    onGenerateTitle: onGenerateTitle,
    theme: StudioPalette.lightTheme,
    darkTheme: StudioPalette.darkTheme,
    themeMode: mode,
    themeAnimationDuration: StudioPalette.transitionDuration(context),
    themeAnimationCurve: StudioPalette.transitionCurve,
    builder: (context, child) => _WebAppFrame(child: child),
    home: home,
  );
}

const _kSupportedLocales = AppLocalizations.supportedLocales;
const _kLocalizationsDelegates = AppLocalizations.localizationsDelegates;

const double _kBootstrapErrorMaxWidth = 520.0;
const EdgeInsets _kBootstrapErrorPadding = EdgeInsets.all(24);
const double _kBootstrapErrorGap = 12.0;
const int _kWebImageCacheCount = 450;
const int _kMobileImageCacheCount = 280;
const int _kWebImageCacheMb = 180;
const int _kMobileImageCacheMb = 96;

void _configureImageCache() {
  final imageCache = PaintingBinding.instance.imageCache;
  imageCache.maximumSize = kIsWeb
      ? _kWebImageCacheCount
      : _kMobileImageCacheCount;
  imageCache.maximumSizeBytes =
      (kIsWeb ? _kWebImageCacheMb : _kMobileImageCacheMb) * 1024 * 1024;
}

class _WebAppFrame extends StatelessWidget {
  const _WebAppFrame({required this.child});
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final body = child ?? const SizedBox.shrink();
    final app = kIsWeb
        ? body
        : GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: body,
          );
    // Web renders edge to edge; individual pages own their content widths.
    // The release banner is a no-op outside web builds with APP_RELEASE_SHA.
    return ReleaseUpdateBanner(child: app);
  }
}

class AppConfig {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static bool get isValid =>
      supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;
}

enum _BootstrapErrorKind { config, init }

void _runBootstrap(
  _BootstrapErrorKind kind,
  ThemeMode mode, {
  String? details,
}) {
  runApp(
    ProviderScope(
      overrides: [initialAppearanceProvider.overrideWithValue(mode)],
      child: _BootstrapErrorApp(kind: kind, details: details),
    ),
  );
}

({String title, String message}) _resolveBootstrapTexts({
  required AppLocalizations t,
  required _BootstrapErrorKind kind,
  String? details,
}) {
  switch (kind) {
    case _BootstrapErrorKind.config:
      return (
        title: t.bootstrapConfigErrorTitle,
        message: t.bootstrapConfigErrorMessage,
      );
    case _BootstrapErrorKind.init:
      final d = (details ?? '').trim();
      return (
        title: t.bootstrapInitErrorTitle,
        message: d.isEmpty
            ? t.bootstrapInitErrorMessage
            : '${t.bootstrapInitErrorMessage}\n'
                  '${t.localeName == 'ru' ? 'Код' : 'Code'}: $d',
      );
  }
}

Future<void> main() async {
  var appStarted = false;
  var appearance = ThemeMode.system;
  await runZonedGuarded(
    () async {
      // Web: clean path URLs (/search, /model/:id) instead of /#/...; the
      // server serves index.html for every path (see deploy/Caddyfile).
      usePathUrlStrategy();
      WidgetsFlutterBinding.ensureInitialized();
      _configureImageCache();
      // Not awaited: on web the Sentry SDK is fetched from its CDN, which can
      // take seconds (or hang) on some networks — the first frame must not
      // wait for it. Errors raised before it is ready are simply not sent.
      unawaited(ErrorReporting.init());

      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        ErrorReporting.capture(
          details.exception,
          details.stack,
          hint: details.context?.toDescription(),
        );
      };

      ui.PlatformDispatcher.instance.onError = (error, stack) {
        ErrorReporting.capture(error, stack, hint: 'platform_dispatcher');
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stack,
            library: 'platform_dispatcher',
            context: ErrorDescription('unhandled platform error'),
          ),
        );
        return false;
      };

      appearance = await loadAppearance();
      if (!AppConfig.isValid) {
        _runBootstrap(_BootstrapErrorKind.config, appearance);
        return;
      }

      // Prepare auth and routing underneath the one-shot native intro. The web
      // loader plays its own muted copy while the Flutter engine starts.
      final app = ProviderScope(
        overrides: [initialAppearanceProvider.overrideWithValue(appearance)],
        child: const MyApp(),
      );
      final ready = Completer<void>();
      if (!kIsWeb) {
        runApp(StartupScreen(ready: ready.future, child: app));
      }
      try {
        await Supabase.initialize(
          url: AppConfig.supabaseUrl,
          anonKey: AppConfig.supabaseAnonKey,
        );
      } catch (e, stack) {
        final reference = AppLogger.report(
          'Supabase initialization failed',
          error: e,
          stackTrace: stack,
          prefix: 'INI',
        );
        _runBootstrap(_BootstrapErrorKind.init, appearance, details: reference);
        return;
      }

      if (kIsWeb) {
        runApp(app);
      } else {
        ready.complete();
      }
      appStarted = true;
    },
    (error, stack) {
      ErrorReporting.capture(error, stack, hint: 'zone');
      final reference = AppLogger.report(
        'App zone error',
        error: error,
        stackTrace: stack,
        prefix: 'APP',
      );
      if (!appStarted) {
        _runBootstrap(_BootstrapErrorKind.init, appearance, details: reference);
        return;
      }
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'app_zone',
          context: ErrorDescription('unhandled asynchronous app error'),
        ),
      );
    },
  );
}

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> {
  @override
  void initState() {
    super.initState();
    if (!kIsWeb) {
      unawaited(HapticFeedback.lightImpact());
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(goRouterProvider);
    final locale = ref.watch(localeProvider);
    ref.watch(accountProfileSyncProvider);
    ref.watch(authSessionValidatorProvider);
    ref.watch(pushRegistrationProvider);
    unawaited(
      ref.read(pushNotificationsServiceProvider).configureTapHandling(router),
    );

    return _buildBaseApp(
      context,
      locale: locale,
      mode: ref.watch(appearanceProvider),
      routerConfig: router,
      onGenerateTitle: (context) => AppLocalizations.of(context)!.appTitle,
    );
  }
}

class _BootstrapErrorApp extends ConsumerWidget {
  const _BootstrapErrorApp({required this.kind, this.details});

  final _BootstrapErrorKind kind;
  final String? details;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider);
    return _buildBaseApp(
      context,
      locale: locale,
      mode: ref.watch(appearanceProvider),
      home: Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: _kBootstrapErrorMaxWidth,
            ),
            child: Padding(
              padding: _kBootstrapErrorPadding,
              child: Builder(
                builder: (context) {
                  final t = AppLocalizations.of(context)!;
                  final texts = _resolveBootstrapTexts(
                    t: t,
                    kind: kind,
                    details: details,
                  );

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        texts.title,
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: _kBootstrapErrorGap),
                      SelectableText(
                        texts.message,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
