import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/foundation.dart';

import 'account_suspension.dart';
import 'locale_provider.dart';
import 'page_titles.dart';
import 'roles_provider.dart';
import 'router.dart';
import 'supabase_provider.dart';
import '../ui/brand/ui_mode.dart';

const _authPaths = <String>{
  if (uiV2) Routes.welcome,
  Routes.login,
  Routes.register,
  Routes.emailVerification,
};

const _publicPaths = <String>{
  Routes.landingPreview,
  if (uiV2) Routes.welcome,
  Routes.login,
  Routes.register,
  Routes.emailVerification,
  Routes.privacyPolicy,
  Routes.termsOfService,
  Routes.childSafety,
  Routes.cookiePolicy,
  Routes.processingNotice,
  Routes.requisites,
  Routes.accountDeletion,
  Routes.search,
  Routes.castings,
  Routes.authRequired,
};

const _adminPaths = <String>{
  Routes.admin,
  Routes.catalogAdmin,
  Routes.moderationAdmin,
  Routes.castingAgentApplicationsAdmin,
  Routes.accountMergeRequestsAdmin,
  Routes.profileSlotRequestsAdmin,
  Routes.adminUsers,
  Routes.adminProfiles,
  Routes.adminSupport,
  Routes.adminCastings,
  Routes.adminSelectionsTable,
  Routes.createCastingAdmin,
  Routes.adminSelection,
  Routes.safetyAdmin,
  Routes.profileActionAuditAdmin,
  Routes.adminSelectionProject,
};

/// Step 44: on the web a signed-in user lands on the feed; native apps keep
/// the catalogue as the first screen.
const String _homeAfterLogin = uiV2 ? Routes.feed : Routes.search;

/// Whether a visitor without a session may open this path.
///
/// A post page is open (decision of 20.12.2026): the server shows a guest
/// only posts published for everyone; a post for followers only, a deleted
/// one or one by a suspended author stays hidden there, not here.
bool guestMayOpen(String path) =>
    _publicPaths.contains(path) ||
    path.startsWith(Routes.modelPrefix) ||
    path.startsWith(Routes.publicModelPrefix) ||
    path.startsWith(Routes.publicSelectionPrefix) ||
    path.startsWith(Routes.publicAccountPrefix) ||
    path.startsWith(Routes.postPrefix);

/// Where a visitor without a session is sent from a page that needs one.
///
/// A link to an account opened by id is remembered so that signing in leads
/// to it. Who may see the page is still decided by the server, not here.
String loginForGuest(Uri uri) {
  if (uri.path.startsWith(Routes.publicAccountByIdPrefix)) {
    return '${Routes.login}?next=${Uri.encodeComponent(uri.toString())}';
  }
  return Routes.login;
}

final goRouterProvider = Provider<GoRouter>((ref) {
  final supabase = ref.watch(supabaseProvider);

  bool? isAdminCached;
  Future<bool> getIsAdmin() async {
    final cached = isAdminCached;
    if (cached != null) return cached;
    final isAdmin = await ref.read(isAdminProvider.future);
    isAdminCached = isAdmin;
    return isAdmin;
  }

  // Since go_router 9, imperative push() no longer updates the browser URL
  // by default; the cabinet needs shareable URLs and a working Back button.
  GoRouter.optionURLReflectsImperativeAPIs = true;
  final router = GoRouter(
    initialLocation: uiV2 ? Routes.welcome : Routes.login,
    refreshListenable: GoRouterRefreshStream(
      supabase.auth.onAuthStateChange,
      onEvent: () {
        isAdminCached = null;
        unawaited(checkAccountSuspension(ref));
        ref.invalidate(accountRoleProvider);
        ref.invalidate(isAdminProvider);
        ref.invalidate(canCreateSelectionsProvider);
      },
    ),
    redirect: (context, state) async {
      final loggedIn = supabase.auth.currentSession != null;
      final path = state.uri.path;
      final user = supabase.auth.currentUser;
      final email = user?.email?.trim() ?? '';
      final emailConfirmedAt = user?.emailConfirmedAt?.trim() ?? '';
      final emailNeedsConfirmation =
          email.isNotEmpty && emailConfirmedAt.isEmpty;

      final goingToAuth = _authPaths.contains(path);
      final goingToEmailVerification = path == Routes.emailVerification;
      final isAdminSelectionRoute = path.startsWith(Routes.adminSelection);

      final isPublic = guestMayOpen(path);
      final isAdminRoute = _adminPaths.contains(path) || isAdminSelectionRoute;

      if (!loggedIn) {
        if (path == Routes.welcome && ref.read(suspendedNoticeProvider)) {
          return Routes.login;
        }
        if (path == Routes.me ||
            path == Routes.chats ||
            path.startsWith(Routes.chatsChatPrefix) ||
            path == Routes.following ||
            path == Routes.blockedUsers ||
            path == Routes.feed ||
            path == Routes.invitations) {
          return Routes.authRequired;
        }
        if (!isPublic) return loginForGuest(state.uri);
        return null;
      }

      if (emailNeedsConfirmation && !goingToEmailVerification) {
        return '${Routes.emailVerification}?email=${Uri.encodeComponent(email)}';
      }

      if (!emailNeedsConfirmation && goingToEmailVerification) {
        return _homeAfterLogin;
      }

      if (goingToAuth) {
        // «Войти, чтобы написать» on a public page: come back there.
        final next = state.uri.queryParameters['next']?.trim() ?? '';
        if (next.startsWith('/') && !next.startsWith('//')) return next;
        final isAdmin = await getIsAdmin();
        return isAdmin ? Routes.admin : _homeAfterLogin;
      }

      if (isAdminRoute) {
        final isAdmin = await getIsAdmin();
        if (!isAdmin) return Routes.search;
      }

      return null;
    },
    routes: appRoutes,
  );

  final titles = PageTitleSync(
    router,
    () => (ref.read(localeProvider)?.languageCode ?? 'ru') != 'en',
  );
  ref.onDispose(titles.dispose);
  return router;
});

class GoRouterRefreshStream extends ChangeNotifier {
  GoRouterRefreshStream(Stream<Object?> stream, {VoidCallback? onEvent}) {
    _sub = stream.asBroadcastStream().listen((_) {
      onEvent?.call();
      notifyListeners();
    });
  }

  late final StreamSubscription<Object?> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}
