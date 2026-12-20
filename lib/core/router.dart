import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'app_top_bar.dart';
import 'auth_providers.dart';
import 'admin_dashboard_counts_provider.dart';
import 'roles_provider.dart';
import 'tab_alerts.dart';
import 'deferred_page.dart';
import '../features/admin/account_merge_requests_page.dart' deferred as account_merge_requests_page;
import '../features/admin/admin_castings_page.dart' deferred as admin_castings_page;
import '../features/admin/admin_profiles_page.dart' deferred as admin_profiles_page;
import '../features/admin/admin_support_page.dart' deferred as admin_support_page;
import '../features/admin/admin_selections_table_page.dart' deferred as admin_selections_table_page;
import '../features/admin/admin_users_page.dart' deferred as admin_users_page;
import '../features/admin/selection_admin_page.dart' deferred as selection_admin_page;
import '../features/admin/selection_casting_page.dart' deferred as selection_casting_page;
import '../features/admin/safety_admin_page.dart' deferred as safety_admin_page;
import '../features/admin/casting_agent_applications_page.dart' deferred as casting_agent_applications_page;
import '../features/admin/profile_slot_requests_page.dart' deferred as profile_slot_requests_page;
import '../features/analytics/profile_analytics_page.dart';
import '../features/auth/email_verification_page.dart';
import '../features/auth/login_page.dart';
import '../features/auth/welcome_page.dart';
import '../features/admin/admin_page.dart' deferred as admin_page;
import '../features/admin/catalog_admin_page.dart' deferred as catalog_admin_page;
import '../features/admin/create_casting_admin_page.dart' deferred as create_casting_admin_page;
import '../features/admin/moderation_admin_page.dart' deferred as moderation_admin_page;
import '../features/admin/profile_action_audit_page.dart' deferred as profile_action_audit_page;
import '../features/auth/auth_required_page.dart';
import '../features/auth/register_page.dart';
import '../features/billing/billing_page.dart';
import '../features/castings/casting_page.dart';
import '../features/castings/castings_provider.dart';
import '../features/castings/casting_reference_media.dart';
import '../features/chat/chat_models.dart';
import '../features/chat/chat_page.dart';
import '../features/chat/chats_page.dart';
import '../features/chat/chat_providers.dart';
import '../features/chat/invitations_page.dart';
import '../features/catalog/agent_folders_page.dart';
import '../features/catalog/catalog_page.dart';
import '../features/catalog/model_profile_page.dart';
import '../features/catalog/profile_media_viewer.dart';
import '../features/onboarding/role_onboarding_page.dart';
import '../features/notifications/app_notifications.dart';
import '../features/notifications/notifications_page.dart';
import '../features/profile/my_profile_edit_page.dart';
import '../features/profile/my_profile_page.dart';
import '../features/profile/profile_model.dart';
import '../features/profile/account_profile_edit_page.dart';
import '../features/profile/account_devices_page.dart';
import '../features/profile/account_mfa_page.dart';
import '../features/profile/data_privacy_page.dart';
import '../features/profile/publications_page.dart';
import '../features/profile/public_account_profile_page.dart';
import '../features/feed/feed_page.dart';
import '../features/feed/post_page.dart';
import '../features/feed/following_page.dart';
import '../features/safety/blocked_users_page.dart';
import '../features/support/support_page.dart';
import '../features/legal/legal_document_page.dart';
import '../features/legal/legal_documents.dart';
import '../features/legal/account_deletion_page.dart';
import '../features/landing/landing_preview_page.dart';
import '../gen_l10n/app_localizations.dart';
import '../ui/brand/command_palette.dart';
import '../ui/brand/app_theme.dart';
import '../ui/brand/design_tokens.dart';
import '../ui/brand/studio_navigation.dart';
import '../ui/brand/studio_theme.dart';
import '../features/admin/selection_project_page.dart' deferred as selection_project_page;
import '../ui/brand/ui_mode.dart';

// Also guard exits from the shell (tab switches and desktop navigation).
class CastingEditorExit {
  Future<bool> Function()? confirm;
}

final castingEditorExitProvider = Provider((ref) => CastingEditorExit());

abstract class Routes {
  static const welcome = '/';
  static const landingPreview = '/landing-preview';
  static const login = '/login';
  static const register = '/register';
  static const emailVerification = '/verify-email';
  static const authRequired = '/auth-required';

  /// The sign-in prompt that comes back to [location] once the person has
  /// signed in.
  static String authRequiredReturning(String location) =>
      '$authRequired?next=${Uri.encodeComponent(location)}';
  static const onboarding = '/onboarding';
  static const privacyPolicy = '/privacy';
  static const termsOfService = '/terms';
  static const childSafety = '/child-safety';
  static const cookiePolicy = '/cookies';
  static const processingNotice = '/processing-notice';
  static const requisites = '/requisites';
  static const accountDeletion = '/account-deletion';

  static const castings = '/castings';
  static const search = '/search';
  static const agentFolders = '/agent_folders';
  static const chats = '/chats';
  static const invitations = '/invitations';
  static const me = '/me';
  static const myProfileEdit = '/me/edit';
  static const myProfileNew = '/me/new';
  static const billing = '/billing';
  static const notifications = '/notifications';
  static const profileAnalytics = '/profile_analytics';
  static const accountProfile = '/account_profile';
  static const accountDevices = '/account_devices';
  static const accountMfa = '/account_mfa';
  static const dataPrivacy = '/data_privacy';
  static const publications = '/me/publications';
  static const support = '/support';
  static const following = '/following';
  static const blockedUsers = '/blocked-users';

  /// Step 44: the home feed (web). Nav index 5 in [AppShell].
  static const feed = '/feed';
  static const postPrefix = '/post/';
  static const post = '/post/:id';
  /// Account page: by public @tag when there is one, else by user id.
  static String accountLocation({required String tag, required String userId}) {
    if (tag.trim().isNotEmpty) return '$publicAccountPrefix${tag.trim()}';
    return '$publicAccountByIdPrefix${userId.trim()}';
  }

  static const publicAccountByIdPrefix = '/u/';
  static const publicAccountById = '/u/:id';
  static const publicAccountPrefix = '/@';
  static const publicAccount = '/@:tag';

  static const admin = '/admin';
  static const catalogAdmin = '/catalog_admin';
  static const moderationAdmin = '/moderation_admin';
  static const castingAgentApplicationsAdmin =
      '/casting_agent_applications_admin';
  static const accountMergeRequestsAdmin = '/account_merge_requests_admin';
  static const profileSlotRequestsAdmin = '/profile_slot_requests_admin';
  static const adminUsers = '/admin_users';
  static const adminProfiles = '/admin_profiles';
  static const adminSupport = '/admin_support';
  static const adminCastings = '/admin_castings';
  static const adminSelectionsTable = '/admin_selections_table';
  static const createCastingAdmin = '/create_casting_admin';
  static String editCasting(String id, {String from = 'castings'}) =>
      Uri(path: createCastingAdmin, queryParameters: {'edit': id, 'from': from}).toString();
  static const adminSelection = '/admin_selection';
  static const safetyAdmin = '/safety_admin';
  static const profileActionAuditAdmin = '/profile_action_audit_admin';
  static const adminSelectionProject = '/admin_selection_project';
  static const modelPrefix = '/model/';
  static const model = '/model/:id';
  static const modelPhotos = '/model/:id/photos/:index';
  static const modelVideo = '/model/:id/video';
  static String modelPhotosLocation(String modelId, int index) =>
      '$modelPrefix$modelId/photos/$index';
  static String modelVideoLocation(String modelId) =>
      '$modelPrefix$modelId/video';
  static const publicModelPrefix = '/p/';
  static const publicModel = '/p/:id';
  static const publicSelectionPrefix = '/s/';
  static const publicSelection = '/s/:id';
  static const chatPrefix = '/chat/';
  static const chat = '/chat/:id';

  /// Full-screen viewers as routes, so the browser «Back» closes them:
  /// a photo / video from a chat and a casting reference.
  static const chatMedia = '/chat/:id/media/:messageId';
  static String chatMediaLocation(String chatId, String messageId) =>
      '$chatPrefix$chatId/media/$messageId';
  static const castingReference = '/castings/reference';

  /// Step 28 (web): the conversation open inside the two-column chats page
  /// lives in the URL, so a reload or a shared link lands on it.
  static const chatsChat = '/chats/:id';
  static const chatsChatPrefix = '/chats/';
  static String chatsLocation(String chatId) => '$chatsChatPrefix$chatId';

  /// Query parameter of [chats] that pre-selects a conversation (older
  /// links; redirected to [chatsLocation] on the web).
  static const chatsChatParam = 'chat';

  /// Where "write a message" should take the user: on the web the
  /// conversation opens inside the two-column chats page, on native apps it
  /// is a page of its own.
  static String chatLocation(String chatId) {
    if (kIsWeb) return chatsLocation(chatId);
    return '$chatPrefix$chatId';
  }
}

const _routeParamId = 'id';
const _routeParamTag = 'tag';

Page<void> _chatsPage(Widget child) {
  return NoTransitionPage<void>(
    key: const ValueKey<String>('chats-page'),
    child: child,
  );
}

Page<void> _fadePage(GoRouterState state, Widget child) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: const Duration(milliseconds: 160),
    reverseTransitionDuration: const Duration(milliseconds: 120),
    transitionsBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}
const double _kDesktopShellBreakpoint = 900;

/// Routes whose content is mostly text and reads better in a 1280 px column.
// Service pages own their 760 px column now (SettingsPageV2), so nothing
// is centred by the shell any more; kept for pages that may need it later.
const List<String> _kNarrowContentPrefixes = [];

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.child});
  final Widget child;

  int _indexFromLocation(String path) {
    if (path.startsWith(Routes.feed)) return 5;
    if (path.startsWith(Routes.castings)) return 0;
    if (path.startsWith(Routes.search)) return 1;
    if (path.startsWith(Routes.agentFolders)) return 1;
    if (path.startsWith(Routes.chats)) return 2;
    if (path.startsWith(Routes.invitations)) return 2;
    if (path.startsWith(Routes.billing)) return 3;
    if (path.startsWith(Routes.notifications)) return 3;
    if (path.startsWith(Routes.profileAnalytics)) return 3;
    if (path.startsWith(Routes.accountProfile)) return 3;
    if (path.startsWith(Routes.accountDevices)) return 3;
    if (path.startsWith(Routes.accountMfa)) return 3;
    if (path.startsWith(Routes.dataPrivacy)) return 3;
    if (path.startsWith(Routes.support)) return 3;
    if (path.startsWith(Routes.following)) return 3;
    if (path.startsWith(Routes.blockedUsers)) return 3;
    if (path.startsWith(Routes.me)) return 3;
    if (path.startsWith(Routes.admin)) return 4;
    if (path.startsWith(Routes.catalogAdmin)) return 4;
    if (path.startsWith(Routes.moderationAdmin)) return 4;
    if (path.startsWith(Routes.castingAgentApplicationsAdmin)) return 4;
    if (path.startsWith(Routes.accountMergeRequestsAdmin)) return 4;
    if (path.startsWith(Routes.profileSlotRequestsAdmin)) return 4;
    if (path.startsWith(Routes.adminUsers)) return 4;
    if (path.startsWith(Routes.adminProfiles)) return 4;
    if (path.startsWith(Routes.adminSupport)) return 4;
    if (path.startsWith(Routes.adminCastings)) return 4;
    if (path.startsWith(Routes.adminSelectionsTable)) return 4;
    if (path.startsWith(Routes.createCastingAdmin)) return 4;
    if (path.startsWith(Routes.adminSelection)) return 4;
    if (path.startsWith(Routes.safetyAdmin)) return 4;
    if (path.startsWith(Routes.profileActionAuditAdmin)) return 4;
    if (path.startsWith(Routes.adminSelectionProject)) return 4;
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    final path = GoRouterState.of(context).uri.path;
    final currentIndex = _indexFromLocation(path);
    final width = MediaQuery.sizeOf(context).width;
    final isDesktop = width >= _kDesktopShellBreakpoint;
    // On web, text behaves like on any site: names and parameters can be
    // selected with the mouse and copied. Mobile apps keep native behaviour.
    // Step 39: ⌘K / Ctrl+K and «/» open the command palette on web.
    final page = kIsWeb
        ? CommandPaletteHost(child: SelectionArea(child: child))
        : child;
    // Keep legacy hard-coded surfaces and their controls in one palette
    // until each section passes the Studio contrast check.
    final studioPage = path == Routes.castings ||
        path == Routes.me ||
        path == Routes.following ||
        path == Routes.publications ||
        (uiV2 &&
            (path == Routes.admin ||
                path == Routes.catalogAdmin ||
                path == Routes.adminUsers ||
                path == Routes.adminProfiles ||
                path == Routes.moderationAdmin ||
                path == Routes.adminSupport ||
                path == Routes.safetyAdmin ||
                path == Routes.profileActionAuditAdmin ||
                path == Routes.adminSelection ||
                path.startsWith('${Routes.adminSelection}/') ||
                path.startsWith('${Routes.adminSelectionProject}/') ||
                path == Routes.castingAgentApplicationsAdmin ||
                path == Routes.accountMergeRequestsAdmin ||
                path == Routes.profileSlotRequestsAdmin ||
                path == Routes.adminCastings ||
                path == Routes.createCastingAdmin ||
                path == Routes.adminSelectionsTable ||
                path == Routes.search ||
                path == Routes.chats ||
                path.startsWith(Routes.chatsChatPrefix) ||
                path == Routes.invitations ||
                path == Routes.notifications ||
                path == Routes.support ||
                path == Routes.accountProfile ||
                path == Routes.accountDevices ||
                path == Routes.accountMfa ||
                path == Routes.dataPrivacy ||
                path == Routes.billing ||
                path == Routes.blockedUsers ||
                path == Routes.feed ||
                path == Routes.profileAnalytics ||
                path == Routes.agentFolders ||
                path == Routes.myProfileEdit ||
                path == Routes.myProfileNew));
    final content = Theme(
      data: studioPage ? Theme.of(context) : legacyScreenTheme,
      child: page,
    );

    if (isDesktop) {
      // v2 shell: white top bar; catalogue/castings/chats use the full
      // width (pages own their paddings), text-like pages stay in a column.
      final narrow = _kNarrowContentPrefixes.any(path.startsWith);
      return Scaffold(
        body: Column(
          children: [
            AppTopBar(currentIndex: currentIndex),
            Expanded(
              child: ColoredBox(
                color: studioPage ? context.studio.canvas : Tokens.bg,
                child: narrow
                    ? Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            maxWidth: Tokens.contentMaxWidth,
                          ),
                          child: content,
                        ),
                      )
                    : content,
              ),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: studioPage ? StudioPalette.resolve(context).scaffoldBackgroundColor : Tokens.bg,
      // The bottom bar handles its own safe area.
      body: SafeArea(bottom: false, child: content),
      bottomNavigationBar: AppBottomNav(currentIndex: currentIndex),
    );
  }
}

class AppBottomNav extends ConsumerWidget {
  const AppBottomNav({super.key, this.currentIndex});

  final int? currentIndex;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(appNotificationsRealtimeProvider);
    ref.watch(presenceHeartbeatProvider);
    ref.watch(onlineUsersProvider);
    ref.watch(chatListRealtimeProvider);
    ref.watch(tabAlertsSyncProvider);
    final t = AppLocalizations.of(context)!;
    final isAdmin = ref
        .watch(isAdminProvider)
        .maybeWhen(data: (value) => value, orElse: () => false);
    final unreadChats = ref
        .watch(unreadChatCountProvider)
        .maybeWhen(data: (value) => value, orElse: () => 0);
    final unreadNotifications = ref
        .watch(unreadNotificationsCountProvider)
        .maybeWhen(data: (value) => value, orElse: () => 0);
    final adminBadge = ref
        .watch(adminDashboardCountsProvider)
        .maybeWhen(data: (value) => value.total, orElse: () => 0);
    final castingsBadge = ref
        .watch(actionableCastingsCountProvider)
        .maybeWhen(data: (value) => value, orElse: () => 0);
    final signedIn = ref.watch(isAuthenticatedProvider);
    final items = [
      if (uiV2 && signedIn)
        (
          icon: CupertinoIcons.rectangle_stack,
          label: t.feedTab,
          route: Routes.feed,
          badge: 0,
          index: 5,
        ),
      (
        icon: Icons.movie_creation_outlined,
        label: t.castingsTab,
        route: Routes.castings,
        badge: castingsBadge,
        index: 0,
      ),
      (
        icon: CupertinoIcons.search,
        label: t.catalogTab,
        route: Routes.search,
        badge: 0,
        index: 1,
      ),
      (
        icon: CupertinoIcons.chat_bubble_2,
        label: t.chatsTab,
        route: Routes.chats,
        badge: unreadChats,
        index: 2,
      ),
      (
        icon: CupertinoIcons.person_crop_circle,
        label: t.myProfileTab,
        route: Routes.me,
        badge: unreadNotifications,
        index: 3,
      ),
      if (isAdmin)
        (
          icon: CupertinoIcons.shield,
          label: t.adminTab,
          route: Routes.admin,
          badge: adminBadge,
          index: 4,
        ),
    ];

    return StudioNavigation(
      destinations: [
        for (final item in items)
          StudioDestination(
            icon: item.icon,
            label: item.label,
            selected: currentIndex == item.index,
            badge: item.badge,
            onTap: () => context.go(item.route),
          ),
      ],
    );
  }
}

final List<RouteBase> appRoutes = [
  GoRoute(
    path: Routes.landingPreview,
    builder: (context, state) => const LandingPreviewPage(),
  ),
  if (uiV2)
    GoRoute(
      path: Routes.welcome,
      builder: (context, state) => const WelcomePage(),
      routes: [
        GoRoute(
          path: Routes.login.substring(1),
          pageBuilder: (context, state) => LoginSheetPage(key: state.pageKey),
        ),
      ],
    )
  else
    GoRoute(path: Routes.login, builder: (context, state) => const LoginPage()),

  GoRoute(
    path: Routes.register,
    builder: (context, state) => const RegisterPage(),
  ),
  GoRoute(
    path: Routes.emailVerification,
    builder: (context, state) =>
        EmailVerificationPage(email: state.uri.queryParameters['email'] ?? ''),
  ),
  GoRoute(
    path: Routes.privacyPolicy,
    builder: (context, state) =>
        const LegalDocumentPage(kind: LegalDocumentKind.privacy),
  ),
  GoRoute(
    path: Routes.termsOfService,
    builder: (context, state) =>
        const LegalDocumentPage(kind: LegalDocumentKind.terms),
  ),
  GoRoute(
    path: Routes.childSafety,
    builder: (context, state) =>
        const LegalDocumentPage(kind: LegalDocumentKind.childSafety),
  ),
  GoRoute(
    path: Routes.cookiePolicy,
    builder: (context, state) =>
        const LegalDocumentPage(kind: LegalDocumentKind.cookies),
  ),
  GoRoute(
    path: Routes.processingNotice,
    builder: (context, state) =>
        const LegalDocumentPage(kind: LegalDocumentKind.processingNotice),
  ),
  GoRoute(
    path: Routes.requisites,
    builder: (context, state) =>
        const LegalDocumentPage(kind: LegalDocumentKind.requisites),
  ),
  GoRoute(
    path: Routes.accountDeletion,
    builder: (context, state) => const AccountDeletionPage(),
  ),

  GoRoute(
    path: Routes.authRequired,
    builder: (context, state) =>
        AuthRequiredPage(next: state.uri.queryParameters['next'] ?? ''),
  ),

  GoRoute(
    path: Routes.publicAccount,
    builder: (context, state) {
      final tag = state.pathParameters[_routeParamTag] ?? '';
      return PublicAccountProfilePage(rawTag: tag);
    },
  ),
  GoRoute(
    path: Routes.publicAccountById,
    builder: (context, state) => PublicAccountProfilePage(
      rawTag: '$publicAccountIdPrefix${state.pathParameters[_routeParamId] ?? ''}',
    ),
  ),

  GoRoute(
    path: Routes.onboarding,
    builder: (context, state) => const RoleOnboardingPage(),
  ),

  GoRoute(
    path: Routes.model,
    builder: (context, state) {
      final id = state.pathParameters[_routeParamId] ?? '';
      return ModelProfilePage(modelId: id);
    },
  ),

  // Full-screen photo gallery / video of a profile. Router pages rather than
  // imperative pushes, so the browser Back button closes them instead of
  // leaving the profile. The media list travels in `extra`; on a direct
  // open (reload, shared link) there is none, so we land on the profile.
  GoRoute(
    path: Routes.modelPhotos,
    redirect: (context, state) {
      if (state.extra case ProfilePortfolio portfolio when portfolio.photos.isNotEmpty) {
        return null;
      }
      return '${Routes.modelPrefix}${state.pathParameters[_routeParamId] ?? ''}';
    },
    pageBuilder: (context, state) {
      final index = int.tryParse(state.pathParameters['index'] ?? '') ?? 0;
      return _fadePage(
        state,
        ProfileMediaViewer(
          portfolio: state.extra as ProfilePortfolio,
          initialIndex: index,
        ),
      );
    },
  ),
  GoRoute(
    path: Routes.modelVideo,
    redirect: (context, state) {
      if (state.extra case ProfilePortfolio portfolio when portfolio.videos.isNotEmpty) {
        return null;
      }
      if (state.extra is String && (state.extra as String).isNotEmpty) {
        return null;
      }
      return '${Routes.modelPrefix}${state.pathParameters[_routeParamId] ?? ''}';
    },
    // A casting reference opens a single clip, not a portfolio. It gets the
    // same viewer: the player there follows the clip's state, shows time and
    // seeking, and can retry a failed load.
    pageBuilder: (context, state) => _fadePage(
      state,
      switch (state.extra) {
        ProfilePortfolio portfolio => ProfileMediaViewer(portfolio: portfolio),
        _ => StudioMediaGallery(
          name: '',
          initialIndex: 0,
          items: [
            (
              url: state.extra as String,
              preview: '',
              video: true,
              reel: false,
            ),
          ],
        ),
      },
    ),
  ),

  GoRoute(
    path: Routes.post,
    builder: (context, state) =>
        PostPage(postId: state.pathParameters[_routeParamId] ?? ''),
  ),

  GoRoute(
    path: Routes.publicModel,
    builder: (context, state) {
      final id = state.pathParameters[_routeParamId] ?? '';
      return ModelProfilePage(modelId: id);
    },
  ),

  GoRoute(
    path: Routes.publicSelection,
    builder: (context, state) {
      final id = state.pathParameters[_routeParamId] ?? '';
      final accessToken = state.uri.queryParameters['access'] ?? '';
      return DeferredPage(
        libraryKey: 'selection_project_page',
        load: selection_project_page.loadLibrary,
        builder: (_) => selection_project_page.SelectionProjectPage(
          selectionId: id,
          isPublic: true,
          feedbackAccessToken: accessToken,
        ),
      );
    },
  ),

  GoRoute(
    path: Routes.chat,
    builder: (context, state) {
      final id = state.pathParameters[_routeParamId] ?? '';
      return ChatPage(chatId: id);
    },
  ),
  // The message travels in `extra`; on a direct open (reload, shared link)
  // there is none, so we land on the chat.
  GoRoute(
    path: Routes.chatMedia,
    redirect: (context, state) {
      if (state.extra is ChatMessage) return null;
      return Routes.chatLocation(state.pathParameters[_routeParamId] ?? '');
    },
    pageBuilder: (context, state) => _fadePage(
      state,
      ChatMediaViewerPage(message: state.extra as ChatMessage),
    ),
  ),
  GoRoute(
    path: Routes.castingReference,
    redirect: (context, state) =>
        state.extra is CastingReferenceMedia ? null : Routes.castings,
    pageBuilder: (context, state) => _fadePage(
      state,
      CastingReferenceLightboxPage(
        item: state.extra as CastingReferenceMedia,
      ),
    ),
  ),

  ShellRoute(
    builder: (context, state, child) => AppShell(child: child),
    routes: [
      GoRoute(
        path: Routes.castings,
        builder: (context, state) => const CastingPage(),
      ),
      GoRoute(
        path: Routes.accountProfile,
        builder: (context, state) => const AccountProfileEditPage(),
      ),
      GoRoute(
        path: Routes.accountDevices,
        builder: (context, state) => const AccountDevicesPage(),
      ),
      GoRoute(
        path: Routes.accountMfa,
        builder: (context, state) => const AccountMfaPage(),
      ),
      GoRoute(
        path: Routes.dataPrivacy,
        builder: (context, state) => const DataPrivacyPage(),
      ),
      GoRoute(
        path: Routes.publications,
        builder: (context, state) => const PublicationsPage(),
      ),
      GoRoute(
        path: Routes.search,
        builder: (context, state) => const CatalogPage(),
      ),
      GoRoute(
        path: Routes.agentFolders,
        builder: (context, state) => const AgentFoldersPage(),
      ),
      // /chats and /chats/:id share one page key, so switching between
      // conversations updates the URL without rebuilding the list.
      GoRoute(
        path: Routes.chats,
        pageBuilder: (context, state) => _chatsPage(const ChatsPage()),
      ),
      GoRoute(
        path: Routes.chatsChat,
        pageBuilder: (context, state) => _chatsPage(
          ChatsPage(chatId: state.pathParameters[_routeParamId]),
        ),
      ),
      GoRoute(
        path: Routes.invitations,
        builder: (context, state) => const InvitationsPage(),
      ),
      GoRoute(
        path: Routes.me,
        builder: (context, state) => const MyProfilePage(),
      ),
      GoRoute(
        path: Routes.myProfileEdit,
        // The profile to edit travels as `extra`; a direct link has none.
        redirect: (context, state) =>
            state.extra is MyProfileState ? null : Routes.me,
        builder: (context, state) => MyProfileEditPage(
          startBlank: false,
          initial: state.extra as MyProfileState,
          focusField: state.uri.queryParameters['field'],
        ),
      ),
      GoRoute(
        path: Routes.myProfileNew,
        builder: (context, state) => MyProfileEditPage(
          startBlank: true,
          initial: null,
          initialProfileType: profileTypeFromString(
            state.uri.queryParameters['type'],
          ),
        ),
      ),
      GoRoute(
        path: Routes.billing,
        builder: (context, state) => const BillingPage(),
      ),
      GoRoute(
        path: Routes.notifications,
        builder: (context, state) => const NotificationsPage(),
      ),
      GoRoute(
        path: Routes.profileAnalytics,
        builder: (context, state) => const ProfileAnalyticsPage(),
      ),
      GoRoute(
        path: Routes.support,
        builder: (context, state) => const SupportPage(),
      ),
      GoRoute(
        path: Routes.following,
        builder: (context, state) => FollowingPage(
          followers: state.uri.queryParameters['tab'] == 'followers',
        ),
      ),
      GoRoute(
        path: Routes.blockedUsers,
        builder: (context, state) => const BlockedUsersPage(),
      ),
      GoRoute(
        path: Routes.feed,
        pageBuilder: (context, state) => const NoTransitionPage<void>(
          key: ValueKey<String>('feed-page'),
          child: FeedPage(),
        ),
      ),
      GoRoute(
        path: Routes.admin,
        builder: (context, state) => DeferredPage(
          libraryKey: 'admin_page',
          load: admin_page.loadLibrary,
          builder: (_) => admin_page.AdminPage(),
        ),
      ),
      GoRoute(
        path: Routes.catalogAdmin,
        builder: (context, state) => DeferredPage(
          libraryKey: 'catalog_admin_page',
          load: catalog_admin_page.loadLibrary,
          builder: (_) => catalog_admin_page.CatalogAdminPage(),
        ),
      ),
      GoRoute(
        path: Routes.moderationAdmin,
        builder: (context, state) => DeferredPage(
          libraryKey: 'moderation_admin_page',
          load: moderation_admin_page.loadLibrary,
          builder: (_) => moderation_admin_page.ModerationAdminPage(),
        ),
      ),
      GoRoute(
        path: Routes.castingAgentApplicationsAdmin,
        builder: (context, state) => DeferredPage(
          libraryKey: 'casting_agent_applications_page',
          load: casting_agent_applications_page.loadLibrary,
          builder: (_) => casting_agent_applications_page.CastingAgentApplicationsPage(),
        ),
      ),
      GoRoute(
        path: Routes.accountMergeRequestsAdmin,
        builder: (context, state) => DeferredPage(
          libraryKey: 'account_merge_requests_page',
          load: account_merge_requests_page.loadLibrary,
          builder: (_) => account_merge_requests_page.AccountMergeRequestsPage(),
        ),
      ),
      GoRoute(
        path: Routes.profileSlotRequestsAdmin,
        builder: (context, state) => DeferredPage(
          libraryKey: 'profile_slot_requests_page',
          load: profile_slot_requests_page.loadLibrary,
          builder: (_) => profile_slot_requests_page.ProfileSlotRequestsPage(),
        ),
      ),
      GoRoute(
        path: Routes.adminUsers,
        builder: (context, state) => DeferredPage(
          libraryKey: 'admin_users_page',
          load: admin_users_page.loadLibrary,
          builder: (_) => admin_users_page.AdminUsersPage(),
        ),
      ),
      GoRoute(
        path: Routes.adminProfiles,
        builder: (context, state) => DeferredPage(
          libraryKey: 'admin_profiles_page',
          load: admin_profiles_page.loadLibrary,
          builder: (_) => admin_profiles_page.AdminProfilesPage(),
        ),
      ),
      GoRoute(
        path: Routes.adminSupport,
        builder: (context, state) => DeferredPage(
          libraryKey: 'admin_support_page',
          load: admin_support_page.loadLibrary,
          builder: (_) => admin_support_page.AdminSupportPage(),
        ),
      ),
      GoRoute(
        path: Routes.adminCastings,
        builder: (context, state) => DeferredPage(
          libraryKey: 'admin_castings_page',
          load: admin_castings_page.loadLibrary,
          builder: (_) => admin_castings_page.AdminCastingsPage(),
        ),
      ),
      GoRoute(
        path: Routes.adminSelectionsTable,
        builder: (context, state) => DeferredPage(
          libraryKey: 'admin_selections_table_page',
          load: admin_selections_table_page.loadLibrary,
          builder: (_) => admin_selections_table_page.AdminSelectionsTablePage(),
        ),
      ),
      GoRoute(
        path: Routes.createCastingAdmin,
        onExit: (context) => ProviderScope.containerOf(context, listen: false)
                .read(castingEditorExitProvider).confirm?.call() ?? true,
        builder: (context, state) => DeferredPage(
          libraryKey: 'create_casting_admin_page',
          load: create_casting_admin_page.loadLibrary,
          builder: (_) => create_casting_admin_page.CreateCastingAdminPage(
            key: ValueKey(state.uri.queryParameters['edit']),
            castingId: state.uri.queryParameters['edit'],
          ),
        ),
      ),
      GoRoute(
        path: Routes.adminSelection,
        builder: (context, state) => DeferredPage(
          libraryKey: 'selection_admin_page',
          load: selection_admin_page.loadLibrary,
          builder: (_) => selection_admin_page.SelectionAdminPage(),
        ),
      ),
      GoRoute(
        path: Routes.safetyAdmin,
        builder: (context, state) => DeferredPage(
          libraryKey: 'safety_admin_page',
          load: safety_admin_page.loadLibrary,
          builder: (_) => safety_admin_page.SafetyAdminPage(),
        ),
      ),
      GoRoute(
        path: Routes.profileActionAuditAdmin,
        builder: (context, state) => DeferredPage(
          libraryKey: 'profile_action_audit_page',
          load: profile_action_audit_page.loadLibrary,
          builder: (_) => profile_action_audit_page.ProfileActionAuditPage(),
        ),
      ),
      GoRoute(
        path: '${Routes.adminSelection}/:$_routeParamId',
        builder: (context, state) {
          final id = state.pathParameters[_routeParamId] ?? '';
          final from = state.uri.queryParameters['from'];
          return DeferredPage(
            libraryKey: 'selection_casting_page',
            load: selection_casting_page.loadLibrary,
            builder: (_) => selection_casting_page.SelectionCastingPage(
              castingId: id,
              from: from,
            ),
          );
        },
      ),
      GoRoute(
        path: '${Routes.adminSelectionProject}/:$_routeParamId',
        builder: (context, state) {
          final id = state.pathParameters[_routeParamId] ?? '';
          final from = state.uri.queryParameters['from'];
          return DeferredPage(
            libraryKey: 'selection_project_page',
            load: selection_project_page.loadLibrary,
            builder: (_) => selection_project_page.SelectionProjectPage(
              selectionId: id,
              from: from,
            ),
          );
        },
      ),
    ],
  ),
];
