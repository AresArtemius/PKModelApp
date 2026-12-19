import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/account_deletion_service.dart';
import '../../ui/brand/appearance_button.dart';
import '../../ui/brand/studio_theme.dart';
import '../../core/account_profile_service.dart';
import '../../core/app_error_mapper.dart';
import '../../core/auth_providers.dart';
import '../../core/entitlements_provider.dart';
import '../../core/roles_provider.dart';
import '../../core/router.dart';
import '../../core/supabase_provider.dart';
import '../../gen_l10n/app_localizations.dart';
import '../../core/storage_image_variant.dart';
import '../../ui/brand/brand_pill_button.dart';
import '../../ui/brand/brand_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../notifications/app_notifications.dart';
import '../support/support_unread_provider.dart';
import 'account_profile_edit_page.dart';
import 'my_profile_controller.dart';
import 'my_profile_edit_page.dart';
import 'profile_media_upload_queue.dart';
import 'profile_capacity_provider.dart';
import 'profile_model.dart';
import 'profile_type_selection_page.dart';

/// v2 (web): a "settings" page — header with the account avatar and name,
/// a section menu on the left, profile cards on the right; no cards with
/// shadows or pills.
const bool _accountV2 = uiV2;
const double _kAccountV2NavWidth = 280;

String _sentenceCaseAccount(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return trimmed;
  // Keep acronyms such as 2FA / JSON readable: only lowercase words that
  // are fully uppercase and longer than three letters.
  final words = trimmed.split(' ').map((word) {
    final isUpper =
        word == word.toUpperCase() && (word.length > 3 || word.length == 1);
    return isUpper ? word.toLowerCase() : word;
  }).toList();
  final joined = words.join(' ');
  return joined[0].toUpperCase() + joined.substring(1);
}

const EdgeInsets _kProfileCardPad = kLoginCardPad;
const double _kAccountLogoutButtonWidth = 112.0;
const double _kAccountDesktopBreakpoint = 900.0;
const double _kAccountDesktopMaxWidth = 1360.0;
const EdgeInsets _kAccountDesktopPad = EdgeInsets.fromLTRB(32, 28, 32, 32);

final _accountProfilePlacementProvider = FutureProvider.autoDispose
    .family<DateTime?, String>((ref, profileId) async {
      final data = await ref
          .read(supabaseProvider)
          .rpc(
            'my_profile_billing_summary',
            params: {'p_profile_id': profileId},
          );
      final rows = data is List ? data : const [];
      if (rows.isEmpty || rows.first is! Map) return null;
      final row = Map<String, dynamic>.from(rows.first as Map);
      if (row['is_active'] != true) return null;
      return DateTime.tryParse(
        (row['current_period_end'] ?? '').toString(),
      )?.toLocal();
    });

TextStyle _accountCommandStyle({
  Color color = kTextDark,
  double size = 16,
  double spacing = 1.6,
  FontWeight weight = FontWeight.w600,
}) {
  return BrandTheme.pillText.copyWith(
    color: color,
    fontSize: size,
    letterSpacing: spacing,
    fontWeight: weight,
  );
}

TextStyle _accountBodyStyle({
  Color color = kTextMuted,
  double size = 15,
  double spacing = 0.2,
  FontWeight weight = FontWeight.w500,
  double height = 1.18,
}) {
  return TextStyle(
    color: color,
    fontSize: size,
    letterSpacing: spacing,
    fontWeight: weight,
    height: height,
  );
}

String _accountLocaleText(BuildContext context, String ru, String en) {
  return Localizations.localeOf(context).languageCode.toLowerCase() == 'ru'
      ? ru
      : en;
}

class _LoadingView extends StatelessWidget {
  const _LoadingView();

  @override
  Widget build(BuildContext context) {
    return const Center(child: CircularProgressIndicator());
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: kProfileErrorPad,
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: _accountBodyStyle(
            color: kTextDanger,
            weight: FontWeight.w600,
            height: 1.35,
          ),
        ),
      ),
    );
  }
}

class MyProfilePage extends ConsumerWidget {
  const MyProfilePage({super.key});

  void _openEditor(
    BuildContext context, {
    required bool startBlank,
    MyProfileState? initial,
    ProfessionalProfileType? initialProfileType,
  }) {
    if (uiV2) {
      // Web: the editor is a page of its own, so the URL and the browser's
      // Back button work; the profile travels as `extra`.
      if (startBlank) {
        final type = initialProfileType?.storageValue ?? '';
        context.push(
          type.isEmpty ? Routes.myProfileNew : '${Routes.myProfileNew}?type=$type',
        );
      } else {
        context.push(Routes.myProfileEdit, extra: initial);
      }
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MyProfileEditPage(
          startBlank: startBlank,
          initial: initial,
          initialProfileType: initialProfileType,
        ),
      ),
    );
  }

  Future<void> _openTypeSelector(BuildContext context, WidgetRef ref) async {
    final isAdmin = await ref.read(isAdminProvider.future);
    if (!context.mounted) return;
    if (!isAdmin) {
      final capacity = await ref.read(profileCreationCapacityProvider.future);
      if (!context.mounted) return;
      if (!capacity.canCreate) {
        await _showProfileLimitDialog(context, ref, capacity);
        return;
      }
    }
    if (uiV2) {
      _openEditor(context, startBlank: true);
      return;
    }
    final selected = await ProfileTypeSelectionPage.pick(context);
    if (!context.mounted || selected == null) return;
    _openEditor(
      context,
      startBlank: true,
      initial: null,
      initialProfileType: selected,
    );
  }

  Future<void> _showProfileLimitDialog(
    BuildContext context,
    WidgetRef ref,
    ProfileCreationCapacity capacity,
  ) async {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(ru ? 'Лимит анкет' : 'Profile limit'),
        content: Text(
          capacity.pendingRequest
              ? (ru
                    ? 'Запрос на дополнительное место уже отправлен администратору.'
                    : 'Your request for an extra slot is already pending.')
              : (ru
                    ? 'Можно создать до ${capacity.limit} анкет. Отправьте запрос администратору, чтобы добавить ещё одну.'
                    : 'You can create up to ${capacity.limit} profiles. Ask an administrator for one more slot.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(ru ? 'ЗАКРЫТЬ' : 'CLOSE'),
          ),
          if (!capacity.pendingRequest)
            FilledButton(
              onPressed: () async {
                try {
                  await requestExtraProfileSlot(ref);
                  if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          ru
                              ? 'Запрос отправлен администратору.'
                              : 'Request sent to the administrator.',
                        ),
                      ),
                    );
                  }
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          ru
                              ? 'Не удалось отправить запрос. Попробуйте позже.'
                              : 'Could not send the request. Try again later.',
                        ),
                      ),
                    );
                  }
                }
              },
              child: Text(ru ? 'ОТПРАВИТЬ ЗАПРОС' : 'SEND REQUEST'),
            ),
        ],
      ),
    );
  }

  List<Widget> _accountTools(BuildContext context, WidgetRef ref) {
    ref.watch(appNotificationsRealtimeProvider);
    final unreadNotifications = ref
        .watch(unreadNotificationsCountProvider)
        .maybeWhen(data: (value) => value, orElse: () => 0);
    final unreadSupport = ref.watch(supportUnreadTotalProvider);
    final isAdmin = ref
        .watch(isAdminProvider)
        .maybeWhen(data: (value) => value, orElse: () => false);
    final isRu = Localizations.localeOf(context).languageCode == 'ru';
    return [
      if (!isAdmin) ...[
        _BillingEntryCard(onTap: () => context.go(Routes.billing)),
        if (!_accountV2) const SizedBox(height: kGap14),
      ],
      _AccountEntryCard(
        icon: Icons.notifications_rounded,
        title: AppLocalizations.of(context)!.notificationsUpper,
        subtitle: AppLocalizations.of(
          context,
        )!.notificationsAccountEntrySubtitle,
        badge: unreadNotifications,
        onTap: () => context.go(Routes.notifications),
      ),
      if (!_accountV2) const SizedBox(height: kGap14),
      _AccountEntryCard(
        icon: Icons.lock_outline_rounded,
        title: isRu ? 'Приватность и публикации' : 'Privacy and posting',
        subtitle: isRu
            ? 'Фото и новости об утверждении'
            : 'Photos and booking announcements',
        onTap: () => context.push(Routes.publications),
      ),
      if (kIsWeb ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android) ...[
        if (!_accountV2) const SizedBox(height: kGap14),
        _AccountEntryCard(
          icon: Icons.analytics_rounded,
          title: AppLocalizations.of(context)!.analyticsUpper,
          subtitle: AppLocalizations.of(context)!.analyticsAccountEntrySubtitle,
          onTap: () {
            if (kIsWeb) {
              context.go(Routes.profileAnalytics);
            } else {
              context.push(Routes.profileAnalytics);
            }
          },
        ),
      ],
      if (!_accountV2) const SizedBox(height: kGap14),
      _AccountEntryCard(
        icon: Icons.people_outline_rounded,
        title: isRu ? 'ПОДПИСКИ' : 'FOLLOWS',
        subtitle: isRu
            ? 'На кого вы подписаны и кто подписан на вас'
            : 'Who you follow and who follows you',
        onTap: () => context.go(Routes.following),
      ),
      if (!_accountV2) const SizedBox(height: kGap14),
      _AccountEntryCard(
        icon: Icons.block_rounded,
        title: isRu ? 'ЗАБЛОКИРОВАННЫЕ' : 'BLOCKED USERS',
        subtitle: isRu
            ? 'Кого вы заблокировали; разблокировать можно здесь'
            : 'Who you blocked; unblock them here',
        onTap: () => context.go(Routes.blockedUsers),
      ),
      if (!_accountV2) const SizedBox(height: kGap14),
      _AccountEntryCard(
        icon: Icons.support_agent_rounded,
        title: isRu ? 'ПОМОЩЬ И ПОДДЕРЖКА' : 'HELP & SUPPORT',
        subtitle: isRu
            ? 'Ответы на вопросы и связь с администратором'
            : 'Answers and contact with an administrator',
        badge: unreadSupport,
        onTap: () => context.go(Routes.support),
      ),
      if (!_accountV2) const SizedBox(height: kGap14),
      const _OwnerProfileEntryCard(),
      if (!_accountV2) const SizedBox(height: kGap14),
      _AccountEntryCard(
        icon: Icons.privacy_tip_rounded,
        title: _accountV2
            ? (isRu ? 'ДАННЫЕ И ДОКУМЕНТЫ' : 'DATA AND DOCUMENTS')
            : (isRu ? 'ЭКСПОРТ ДАННЫХ' : 'DATA EXPORT'),
        subtitle: _accountV2
            ? (isRu
                ? 'Конфиденциальность, условия и экспорт данных'
                : 'Privacy, terms and data export')
            : (isRu
                ? 'Скопировать данные аккаунта в JSON'
                : 'Copy account data as JSON'),
        onTap: () => context.go(Routes.dataPrivacy),
      ),
      if (!_accountV2) const SizedBox(height: kGap14),
      _AccountEntryCard(
        icon: Icons.security_rounded,
        title: isRu ? 'БЕЗОПАСНОСТЬ' : 'SECURITY',
        subtitle: isAdmin
            ? (isRu
                  ? '2FA для защиты входа и админ-доступа'
                  : '2FA for sign-in and admin access')
            : (isRu
                  ? '2FA, коды восстановления и журнал входов'
                  : '2FA, recovery codes and sign-in history'),
        onTap: () => context.go(Routes.accountMfa),
      ),
      if (!_accountV2) const SizedBox(height: kGap14),
      const _AccountStatusEntryCard(),
      if (!_accountV2) const SizedBox(height: kGap14),
      const _DeleteAccountEntryCard(),
    ];
  }

  List<Widget> _profileCards(
    BuildContext context,
    List<MyProfileState> profiles,
    List<ProfileMediaUploadTask> uploads,
    WidgetRef ref,
  ) {
    ProfileMediaUploadTask? latestUpload(String profileId) {
      for (final task in uploads.reversed) {
        if (task.profileId != profileId) continue;
        // Finished uploads need no status line on the card.
        if (task.status == ProfileMediaUploadStatus.completed) return null;
        return task;
      }
      return null;
    }

    return [
      for (final p in profiles)
        Padding(
          padding: const EdgeInsets.only(bottom: kProfileItemBottomGap),
          child: _ProfileSummaryCard(
            profileId: p.id,
            fullName: p.fullName.trim(),
            status: p.status,
            moderationComment: p.moderationComment ?? '',
            photoUrl: p.effectiveCoverPhotoUrl.isEmpty
                ? null
                : p.effectiveCoverPhotoUrl,
            uploadTask: latestUpload(p.id),
            onRetryUpload: (task) => ref
                .read(profileMediaUploadQueueProvider.notifier)
                .retry(task.id),
            onPauseUpload: (task) => ref
                .read(profileMediaUploadQueueProvider.notifier)
                .pause(task.id),
            onResumeUpload: (task) => ref
                .read(profileMediaUploadQueueProvider.notifier)
                .resume(task.id),
            onDismissUpload: (task) => ref
                .read(profileMediaUploadQueueProvider.notifier)
                .dismiss(task.id),
            onTap: () => _openEditor(context, startBlank: false, initial: p),
          ),
        ),
    ];
  }

  Widget _mobileLayout(
    BuildContext context,
    List<MyProfileState> profiles,
    Future<void> Function() logout,
    AppLocalizations t,
    WidgetRef ref,
  ) {
    final uploads = ref.watch(profileMediaUploadQueueProvider);
    return ListView(
      padding: kMyProfilePagePad,
      children: [
        _AddProfileAction(
          label: profiles.isEmpty ? t.profileCreateUpper : t.addProfileUpper,
          onTap: () => _openTypeSelector(context, ref),
          onLogout: logout,
          logoutLabel: t.logoutUpper,
        ),
        const SizedBox(height: kGap14),
        ..._profileCards(context, profiles, uploads, ref),
        if (profiles.isNotEmpty) const SizedBox(height: kGap14),
        ..._accountTools(context, ref),
      ],
    );
  }

  Widget _desktopLayout(
    BuildContext context,
    List<MyProfileState> profiles,
    Future<void> Function() logout,
    AppLocalizations t,
    WidgetRef ref,
  ) {
    final uploads = ref.watch(profileMediaUploadQueueProvider);
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _kAccountDesktopMaxWidth),
        child: ListView(
          padding: _kAccountDesktopPad,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 6,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _DesktopSectionTitle(
                        title: _accountLocaleText(
                          context,
                          'МОИ АНКЕТЫ',
                          'MY PROFILES',
                        ),
                        subtitle: profiles.isEmpty
                            ? t.profileCreateUpper
                            : t.addProfileUpper,
                      ),
                      const SizedBox(height: 14),
                      _AddProfileAction(
                        label: profiles.isEmpty
                            ? t.profileCreateUpper
                            : t.addProfileUpper,
                        onTap: () => _openTypeSelector(context, ref),
                        onLogout: logout,
                        logoutLabel: t.logoutUpper,
                      ),
                      const SizedBox(height: kGap14),
                      if (profiles.isEmpty)
                        _DesktopEmptyProfilesCard(
                          title: t.profileCreateUpper,
                          onTap: () => _openTypeSelector(context, ref),
                        )
                      else
                        ..._profileCards(context, profiles, uploads, ref),
                    ],
                  ),
                ),
                const SizedBox(width: 22),
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _DesktopSectionTitle(
                        title: t.accountUpper,
                        subtitle: _accountLocaleText(
                          context,
                          'Тарифы, уведомления, аналитика и статус',
                          'Billing, notifications, analytics, and status',
                        ),
                      ),
                      const SizedBox(height: 14),
                      ..._accountTools(context, ref),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(myProfileProvider);
    final t = AppLocalizations.of(context)!;

    Future<void> logout() async {
      final sb = ref.read(supabaseProvider);
      context.go(Routes.login);
      await sb.auth.signOut();
    }

    if (_accountV2) {
      return Scaffold(
        backgroundColor: context.studio.canvas,
        body: async.when(
          loading: () => const _LoadingView(),
          error: (e, _) => _ErrorView(
            message: t.profileLoadError(AppErrorMapper.message(e, t)),
          ),
          data: (profiles) => _buildV2(context, profiles, logout, t, ref),
        ),
      );
    }

    return Scaffold(
      body: Stack(
        children: [
          const BrandBackground(),
          SafeArea(
            child: async.when(
              loading: () => const _LoadingView(),
              error: (e, _) => _ErrorView(
                message: t.profileLoadError(AppErrorMapper.message(e, t)),
              ),
              data: (profiles) {
                final isDesktop =
                    MediaQuery.sizeOf(context).width >=
                    _kAccountDesktopBreakpoint;
                return isDesktop
                    ? _desktopLayout(context, profiles, logout, t, ref)
                    : _mobileLayout(context, profiles, logout, t, ref);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildV2(
    BuildContext context,
    List<MyProfileState> profiles,
    Future<void> Function() logout,
    AppLocalizations t,
    WidgetRef ref,
  ) {
    final isDesktop =
        MediaQuery.sizeOf(context).width >= _kAccountDesktopBreakpoint;
    final uploads = ref.watch(profileMediaUploadQueueProvider);
    final ru = Localizations.localeOf(context).languageCode == 'ru';

    ProfileMediaUploadTask? latestUpload(String profileId) {
      for (final task in uploads.reversed) {
        if (task.profileId != profileId) continue;
        // Finished uploads need no status line on the card.
        if (task.status == ProfileMediaUploadStatus.completed) return null;
        return task;
      }
      return null;
    }

    final profilesSection = _ProfilesSectionV2(
      profiles: profiles,
      isDesktop: isDesktop,
      uploadFor: latestUpload,
      onAdd: () => _openTypeSelector(context, ref),
      onOpen: (p) => _openEditor(context, startBlank: false, initial: p),
      onRetryUpload: (task) =>
          ref.read(profileMediaUploadQueueProvider.notifier).retry(task.id),
      onPauseUpload: (task) =>
          ref.read(profileMediaUploadQueueProvider.notifier).pause(task.id),
      onResumeUpload: (task) =>
          ref.read(profileMediaUploadQueueProvider.notifier).resume(task.id),
      onDismissUpload: (task) =>
          ref.read(profileMediaUploadQueueProvider.notifier).dismiss(task.id),
    );

    final nav = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _NavRowV2(
          icon: Icons.people_alt_outlined,
          title: ru ? 'Мои анкеты' : 'My profiles',
          selected: true,
          onTap: null,
        ),
        ..._accountTools(context, ref),
        const SizedBox(height: 8),
        _NavRowV2(
          icon: Icons.logout_rounded,
          title: t.logoutUpper,
          onTap: logout,
        ),
      ],
    );

    if (!isDesktop) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const _AccountHeaderV2(compact: true),
          Divider(height: 1, thickness: 1, color: context.studio.line),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: profilesSection,
          ),
          Divider(height: 1, thickness: 1, color: context.studio.line),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: nav,
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _AccountHeaderV2(compact: false),
        Divider(height: 1, thickness: 1, color: context.studio.line),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: _kAccountV2NavWidth,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(12, 16, 12, 24),
                  child: nav,
                ),
              ),
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: context.studio.line,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(32, 24, 32, 40),
                  child: profilesSection,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Account avatar, name, contacts and the "edit profile" action.
class _AccountHeaderV2 extends ConsumerWidget {
  const _AccountHeaderV2({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final user = ref.watch(currentUserProvider);
    final profile = ref.watch(accountOwnerProfileProvider).valueOrNull;
    final status = ref.watch(accountStatusProvider).valueOrNull;
    final name = (profile?.displayName ?? '').trim();
    final title = name.isNotEmpty
        ? name
        : AppLocalizations.of(context)!.myProfileTab;
    final contact = [
      if ((user?.email ?? '').trim().isNotEmpty) user!.email!.trim(),
      if ((user?.phone ?? '').trim().isNotEmpty) user!.phone!.trim(),
    ].join(' · ');
    final tag = (profile?.accountTag ?? '').trim();
    final roleLabel = status == null
        ? ''
        : _accountStatusTitle(status.current, ru);
    final meta = [
      if (tag.isNotEmpty) '@$tag',
      if (contact.isNotEmpty) contact,
      if (roleLabel.isNotEmpty) roleLabel,
    ].join('  ·  ');
    final avatar = (profile?.avatarUrl ?? '').trim();
    final initials = title.isEmpty ? '' : title.characters.first.toUpperCase();
    final size = compact ? 56.0 : 72.0;

    final avatarWidget = ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: avatar.isEmpty
            ? ColoredBox(
                color: context.studio.veil,
                child: Center(
                  child: Text(
                    initials,
                    style: AppText.h2.copyWith(color: context.studio.muted),
                  ),
                ),
              )
            : CachedNetworkImage(
                // The original, as in the top bar: the render variant crops
                // avatars unpredictably.
                imageUrl: avatar,
                fit: BoxFit.cover,
                placeholder: (_, _) =>
                    ColoredBox(color: context.studio.veil),
                errorWidget: (_, _, _) =>
                    ColoredBox(color: context.studio.veil),
              ),
      ),
    );

    final editButton = OutlinedButton.icon(
      onPressed: () => context.go(Routes.accountProfile),
      style: OutlinedButton.styleFrom(
        foregroundColor: context.studio.ink,
        side: BorderSide(color: context.studio.muted),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tokens.radiusMd),
        ),
      ),
      icon: const Icon(Icons.edit_outlined, size: 18),
      label: Text(
        ru ? 'Редактировать профиль' : 'Edit profile',
        style: AppText.button,
      ),
    );

    return Padding(
      padding: compact
          ? const EdgeInsets.fromLTRB(16, 20, 16, 20)
          : const EdgeInsets.fromLTRB(32, 28, 32, 28),
      child: Row(
        children: [
          avatarWidget,
          SizedBox(width: compact ? 14 : 20),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: compact
                      ? AppText.h2.copyWith(color: context.studio.ink)
                      : AppText.h1.copyWith(fontSize: 32, color: context.studio.ink),
                ),
                if (meta.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.small.copyWith(color: context.studio.muted),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(width: compact ? 4 : 16),
          if (compact) ...[
            const AppearanceButton(),
            IconButton(
              tooltip: ru ? 'Редактировать профиль' : 'Edit profile',
              onPressed: () => context.go(Routes.accountProfile),
              style: IconButton.styleFrom(foregroundColor: context.studio.ink),
              icon: const Icon(Icons.edit_outlined),
            ),
          ] else
            editButton,
        ],
      ),
    );
  }
}

String _accountStatusTitle(RegistrationAccountType type, bool ru) {
  return switch (type) {
    RegistrationAccountType.user => ru ? 'Личный аккаунт' : 'Personal account',
    RegistrationAccountType.castingDirector =>
      ru ? 'Кастинг-директор' : 'Casting director',
    RegistrationAccountType.castingAgent =>
      ru ? 'Кастинг-агент' : 'Casting agent',
    RegistrationAccountType.directorProducer =>
      ru ? 'Режиссёр / продюсер' : 'Director / producer',
    RegistrationAccountType.brandClient =>
      ru ? 'Бренд / заказчик' : 'Brand / client',
    RegistrationAccountType.agency => ru ? 'Агентство' : 'Agency',
    RegistrationAccountType.productionAgency =>
      ru ? 'Продакшн / рекламное агентство' : 'Production / ad agency',
    RegistrationAccountType.photoVideo =>
      ru ? 'Фотограф / видеограф' : 'Photographer / videographer',
    RegistrationAccountType.scoutBooker => ru ? 'Скаут / буккер' : 'Scout / booker',
  };
}

/// One row of the account section menu.
class _NavRowV2 extends StatefulWidget {
  const _NavRowV2({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle = '',
    this.badge = 0,
    this.selected = false,
    this.danger = false,
    this.avatarUrl = '',
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final int badge;
  final bool selected;
  final bool danger;
  final String avatarUrl;
  final VoidCallback? onTap;

  @override
  State<_NavRowV2> createState() => _NavRowV2State();
}

class _NavRowV2State extends State<_NavRowV2> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.danger ? context.studio.accent : context.studio.ink;
    final iconColor = widget.danger
        ? context.studio.accent
        : widget.selected
        ? context.studio.ink
        : context.studio.muted;
    final subtitle = widget.subtitle.trim();
    final avatar = widget.avatarUrl.trim();
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Material(
        color: widget.selected
            ? context.studio.veil
            : _hovered && widget.onTap != null
            ? context.studio.veil
            : Colors.transparent,
        borderRadius: BorderRadius.circular(Tokens.radiusSm),
        child: InkWell(
          borderRadius: BorderRadius.circular(Tokens.radiusSm),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            child: Row(
              children: [
                if (avatar.isNotEmpty)
                  ClipOval(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CachedNetworkImage(
                        imageUrl: avatar,
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) =>
                            Icon(widget.icon, size: 20, color: iconColor),
                      ),
                    ),
                  )
                else
                  Icon(widget.icon, size: 20, color: iconColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _sentenceCaseAccount(widget.title),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.small.copyWith(
                          fontSize: 15,
                          color: color,
                          fontWeight: widget.selected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption.copyWith(
                            color: widget.danger
                                ? context.studio.accent.withValues(alpha: 0.8)
                                : context.studio.muted,
                          ),
                        ),
                    ],
                  ),
                ),
                if (widget.badge > 0) ...[
                  const SizedBox(width: 8),
                  Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    height: 20,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: Tokens.accent,
                      borderRadius: BorderRadius.all(Radius.circular(999)),
                    ),
                    child: Text(
                      widget.badge > 99 ? '99+' : '${widget.badge}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        height: 1,
                      ),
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

/// "Мои анкеты": title, count, add button and the cards grid.
class _ProfilesSectionV2 extends StatelessWidget {
  const _ProfilesSectionV2({
    required this.profiles,
    required this.isDesktop,
    required this.uploadFor,
    required this.onAdd,
    required this.onOpen,
    required this.onRetryUpload,
    required this.onPauseUpload,
    required this.onResumeUpload,
    required this.onDismissUpload,
  });

  final List<MyProfileState> profiles;
  final bool isDesktop;
  final ProfileMediaUploadTask? Function(String profileId) uploadFor;
  final VoidCallback onAdd;
  final ValueChanged<MyProfileState> onOpen;
  final ValueChanged<ProfileMediaUploadTask> onRetryUpload;
  final ValueChanged<ProfileMediaUploadTask> onPauseUpload;
  final ValueChanged<ProfileMediaUploadTask> onResumeUpload;
  final ValueChanged<ProfileMediaUploadTask> onDismissUpload;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final count = profiles.length;
    final countLabel = ru
        ? _pluralRuAccount(count, '$count анкета', '$count анкеты', '$count анкет')
        : '$count ${count == 1 ? 'profile' : 'profiles'}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(ru ? 'Мои анкеты' : 'My profiles', style: AppText.h2.copyWith(color: context.studio.ink)),
                  if (count > 0) ...[
                    const SizedBox(height: 2),
                    Text(countLabel, style: AppText.caption.copyWith(color: context.studio.muted)),
                  ],
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: onAdd,
              style: FilledButton.styleFrom(
                backgroundColor: context.studio.action,
                foregroundColor: context.studio.paper,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Tokens.radiusMd),
                ),
              ),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: Text(
                ru ? 'Добавить анкету' : 'Add profile',
                style: AppText.button,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        if (profiles.isEmpty)
          Container(
            padding: const EdgeInsets.fromLTRB(24, 40, 24, 40),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(Tokens.radiusLg),
              border: Border.all(color: context.studio.line),
            ),
            child: Column(
              children: [
                Text(
                  ru ? 'У вас пока нет анкет' : 'No profiles yet',
                  style: AppText.h2.copyWith(color: context.studio.muted),
                ),
                const SizedBox(height: 6),
                Text(
                  ru
                      ? 'Создайте анкету — она попадёт в каталог после проверки.'
                      : 'Create a profile — it appears in the catalogue after review.',
                  textAlign: TextAlign.center,
                  style: AppText.small.copyWith(color: context.studio.muted),
                ),
              ],
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = isDesktop
                  ? (constraints.maxWidth / 260).floor().clamp(2, 5)
                  : 2;
              const gap = 20.0;
              final width =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (final p in profiles)
                    SizedBox(
                      width: width,
                      child: _ProfileCardV2(
                        profile: p,
                        uploadTask: uploadFor(p.id),
                        onTap: () => onOpen(p),
                        onRetryUpload: onRetryUpload,
                        onPauseUpload: onPauseUpload,
                        onResumeUpload: onResumeUpload,
                        onDismissUpload: onDismissUpload,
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

String _pluralRuAccount(int n, String one, String few, String many) {
  final mod10 = n % 10;
  final mod100 = n % 100;
  if (mod10 == 1 && mod100 != 11) return one;
  if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14)) return few;
  return many;
}

class _ProfileCardV2 extends ConsumerStatefulWidget {
  const _ProfileCardV2({
    required this.profile,
    required this.uploadTask,
    required this.onTap,
    required this.onRetryUpload,
    required this.onPauseUpload,
    required this.onResumeUpload,
    required this.onDismissUpload,
  });

  final MyProfileState profile;
  final ProfileMediaUploadTask? uploadTask;
  final VoidCallback onTap;
  final ValueChanged<ProfileMediaUploadTask> onRetryUpload;
  final ValueChanged<ProfileMediaUploadTask> onPauseUpload;
  final ValueChanged<ProfileMediaUploadTask> onResumeUpload;
  final ValueChanged<ProfileMediaUploadTask> onDismissUpload;

  @override
  ConsumerState<_ProfileCardV2> createState() => _ProfileCardV2State();
}

class _ProfileCardV2State extends ConsumerState<_ProfileCardV2> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final cover = p.effectiveCoverPhotoUrl.trim();
    final name = p.fullName.trim().isEmpty ? '—' : p.fullName.trim();
    final (statusText, statusColor) = switch (p.status) {
      ProfileStatus.approved => (ru ? 'Одобрена' : 'Approved', context.studio.success),
      ProfileStatus.pending => (ru ? 'На проверке' : 'In review', context.studio.amber),
      ProfileStatus.rejected => (ru ? 'Отклонена' : 'Rejected', context.studio.accent),
      ProfileStatus.draft => (ru ? 'Черновик' : 'Draft', context.studio.muted),
    };
    final placementEnd = ref
        .watch(_accountProfilePlacementProvider(p.id))
        .maybeWhen(data: (value) => value, orElse: () => null);
    final placementDate = placementEnd == null
        ? ''
        : '${placementEnd.day.toString().padLeft(2, '0')}.${placementEnd.month.toString().padLeft(2, '0')}.${placementEnd.year}';
    final placement = placementDate.isEmpty
        ? ''
        : ru
        ? 'Размещена до $placementDate'
        : 'Placed until $placementDate';
    final facts = [
      if (p.age > 0) ru ? '${p.age} лет' : '${p.age} y.o.',
      if (p.height > 0) '${p.height} см',
      if (p.city.trim().isNotEmpty) p.city.trim(),
    ].join(' · ');
    final correction = (p.moderationComment ?? '').trim();
    final uploadTask = widget.uploadTask;

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: Tokens.fast,
          decoration: BoxDecoration(
            color: context.studio.paper,
            borderRadius: BorderRadius.circular(Tokens.radiusLg),
            border: Border.all(
              color: _hovered ? context.studio.muted : context.studio.line,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 3 / 4,
                child: cover.isEmpty
                    ? ColoredBox(
                        color: context.studio.veil,
                        child: Center(
                          child: Icon(
                            Icons.person_outline_rounded,
                            size: 40,
                            color: context.studio.muted,
                          ),
                        ),
                      )
                    : CachedNetworkImage(
                        imageUrl: storageImageVariant(cover, width: 600),
                        fit: BoxFit.cover,
                        alignment: Alignment(p.coverPhotoFocalX, p.coverPhotoFocalY),
                        placeholder: (_, _) =>
                            ColoredBox(color: context.studio.veil),
                        errorWidget: (_, _, _) =>
                            ColoredBox(color: context.studio.veil),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.copyWith(color: context.studio.ink),
                    ),
                    if (facts.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        facts,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(color: context.studio.muted),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: statusColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            placement.isNotEmpty
                                ? '$statusText · $placement'
                                : statusText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.caption.copyWith(
                              color: p.status == ProfileStatus.rejected
                                  ? context.studio.accent
                                  : context.studio.muted,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (uploadTask != null) ...[
                      const SizedBox(height: 8),
                      _ProfileUploadStatusLine(
                        task: uploadTask,
                        onRetry: () => widget.onRetryUpload(uploadTask),
                        onPause: () => widget.onPauseUpload(uploadTask),
                        onResume: () => widget.onResumeUpload(uploadTask),
                        onDismiss: () => widget.onDismissUpload(uploadTask),
                      ),
                    ],
                    if (p.status == ProfileStatus.rejected &&
                        correction.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        '${ru ? 'Что исправить' : 'What to fix'}: $correction',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(color: context.studio.accent),
                      ),
                    ],
                    const SizedBox(height: 2),
                    Text(
                      ru ? 'Открыть и изменить' : 'Open and edit',
                      style: AppText.caption.copyWith(
                        color: _hovered ? context.studio.ink : context.studio.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OwnerProfileEntryCard extends ConsumerWidget {
  const _OwnerProfileEntryCard();

  bool _isRussian(BuildContext context) {
    return Localizations.localeOf(context).languageCode.toLowerCase() == 'ru';
  }

  Future<void> _open(BuildContext context, WidgetRef ref) async {
    context.go(Routes.accountProfile);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ru = _isRussian(context);
    final user = ref.watch(currentUserProvider);
    final needsEmail =
        (user?.phone?.trim().isNotEmpty ?? false) &&
        (user?.email?.trim().isEmpty ?? true);
    final profileAsync = ref.watch(accountOwnerProfileProvider);
    final avatarUrl = profileAsync.maybeWhen(
      data: (profile) => profile.avatarUrl,
      orElse: () => '',
    );
    final subtitle = profileAsync.maybeWhen(
      data: (profile) {
        if (needsEmail) {
          return ru
              ? 'Добавьте email для восстановления доступа'
              : 'Add email for account recovery';
        }
        final name = profile.displayName;
        if (name.isNotEmpty) return name;
        return ru
            ? 'Ваши данные, контакты и организация'
            : 'Your details, contacts, and organization';
      },
      orElse: () => ru
          ? 'Ваши данные, контакты и организация'
          : 'Your details, contacts, and organization',
    );

    return _AccountEntryCard(
      icon: Icons.assignment_ind_rounded,
      avatarUrl: avatarUrl,
      title: ru ? 'ПРОФИЛЬ АККАУНТА' : 'ACCOUNT PROFILE',
      subtitle: subtitle,
      onTap: () => _open(context, ref),
    );
  }
}

class _AccountStatusEntryCard extends ConsumerStatefulWidget {
  const _AccountStatusEntryCard();

  @override
  ConsumerState<_AccountStatusEntryCard> createState() =>
      _AccountStatusEntryCardState();
}

class _AccountStatusEntryCardState
    extends ConsumerState<_AccountStatusEntryCard> {
  bool _saving = false;
  final Set<String> _shownRejectedDialogs = <String>{};

  @override
  void initState() {
    super.initState();
    // The role may have been changed by an admin while the app was open
    // (or on another device): re-read it every time the account opens.
    Future.microtask(() {
      if (!mounted) return;
      ref.invalidate(accountStatusProvider);
    });
  }

  bool get _isRussian {
    return Localizations.localeOf(context).languageCode.toLowerCase() == 'ru';
  }

  String _title() => _isRussian ? 'СТАТУС АККАУНТА' : 'ACCOUNT STATUS';

  String _subtitle(AccountStatusSnapshot status) {
    if (_saving) return '...';
    final pending = status.pending;
    if (pending != null) {
      return _isRussian
          ? '${_statusLabel(pending)}. Заявка на проверке'
          : '${_statusLabel(pending)}. Request is pending';
    }
    if (status.current == RegistrationAccountType.user) {
      return _isRussian
          ? 'Личный аккаунт. Можно получить статус заказчика'
          : 'Personal account. You can switch to a client status';
    }
    return _isRussian
        ? '${_statusLabel(status.current)}. Доступны подборки и букинг'
        : '${_statusLabel(status.current)}. Selections and booking are available';
  }

  String _dialogTitle() {
    return _isRussian ? 'Выберите статус аккаунта' : 'Choose account status';
  }

  String _statusLabel(RegistrationAccountType type) {
    return switch (type) {
      RegistrationAccountType.user =>
        _isRussian ? 'Личный аккаунт' : 'Personal account',
      RegistrationAccountType.castingDirector =>
        _isRussian ? 'Кастинг-директор' : 'Casting director',
      RegistrationAccountType.castingAgent =>
        _isRussian ? 'Кастинг-агент' : 'Casting agent',
      RegistrationAccountType.directorProducer =>
        _isRussian ? 'Режиссер / продюсер' : 'Director / producer',
      RegistrationAccountType.brandClient =>
        _isRussian ? 'Бренд / заказчик' : 'Brand / client',
      RegistrationAccountType.agency => _isRussian ? 'Агентство' : 'Agency',
      RegistrationAccountType.productionAgency =>
        _isRussian
            ? 'Продакшн / рекламное агентство'
            : 'Production / ad agency',
      RegistrationAccountType.photoVideo =>
        _isRussian ? 'Фотограф / видеограф' : 'Photographer / videographer',
      RegistrationAccountType.scoutBooker =>
        _isRussian ? 'Скаут / буккер' : 'Scout / booker',
    };
  }

  Future<void> _changeStatus(AccountStatusSnapshot status) async {
    if (_saving) return;

    final selection = _accountV2
        ? _pickStatusV2(status)
        : showDialog<RegistrationAccountType>(
      context: context,
      barrierDismissible: true,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        child: Container(
          constraints: const BoxConstraints(maxHeight: 620),
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
          decoration: catalogDialogDecoration(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _dialogTitle().toUpperCase(),
                textAlign: TextAlign.center,
                style: _accountCommandStyle(
                  size: 20,
                  spacing: 2.2,
                  weight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 14),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: publicRegistrationAccountTypes.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final type = publicRegistrationAccountTypes[index];
                    return _StatusOptionRow(
                      title: _statusLabel(type),
                      subtitle: type == status.pending
                          ? (_isRussian
                                ? 'Заявка на проверке'
                                : 'Request is pending')
                          : null,
                      selected: type == status.current,
                      pending: type == status.pending,
                      onTap: () => Navigator.of(context).pop(type),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final selected = await selection;
    if (selected == null ||
        selected == status.current ||
        selected == status.pending ||
        !mounted) {
      return;
    }

    if (registrationAccountTypeIsClient(selected) && !status.isApprovedClient) {
      final ready = await _ensureOwnerProfileForRequest();
      if (!ready || !mounted) return;
    }

    setState(() => _saving = true);
    try {
      await ref.read(accountStatusServiceProvider).updateStatus(selected);
      ref.invalidate(accountStatusProvider);
      ref.invalidate(accountRoleProvider);
      ref.invalidate(canCreateSelectionsProvider);
      ref.invalidate(accountEntitlementsProvider);
    } catch (e) {
      if (!mounted) return;
      final details = e.toString().trim();
      final message = _isRussian
          ? 'Не удалось отправить заявку. Проверьте SQL для заявок в Supabase.${details.isEmpty ? '' : '\n$details'}'
          : 'Could not send the request. Check the status SQL in Supabase.${details.isEmpty ? '' : '\n$details'}';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Web: a flat list of statuses in a themed dialog; the current one is
  /// marked with a check, the pending request with a caption.
  Future<RegistrationAccountType?> _pickStatusV2(
    AccountStatusSnapshot status,
  ) {
    return showDialog<RegistrationAccountType>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_dialogTitle()),
        contentPadding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final type in publicRegistrationAccountTypes)
                ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(Tokens.radiusSm),
                  ),
                  title: Text(
                    _statusLabel(type),
                    style: AppText.body.copyWith(
                      color: context.studio.ink,
                      fontWeight: type == status.current
                          ? FontWeight.w600
                          : FontWeight.w500,
                    ),
                  ),
                  subtitle: type == status.pending
                      ? Text(
                          _isRussian ? 'Заявка на проверке' : 'Request pending',
                          style: AppText.caption.copyWith(color: context.studio.muted),
                        )
                      : null,
                  trailing: type == status.current
                      ? Icon(
                          Icons.check_rounded,
                          size: 20,
                          color: context.studio.ink,
                        )
                      : type == status.pending
                      ? Icon(
                          Icons.schedule_rounded,
                          size: 18,
                          color: context.studio.muted,
                        )
                      : null,
                  enabled: type != status.pending,
                  onTap: () => Navigator.of(context).pop(type),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(AppLocalizations.of(context)!.cancel),
          ),
        ],
      ),
    );
  }

  Future<bool> _ensureOwnerProfileForRequest() async {
    final profile = await ref.read(accountOwnerProfileProvider.future);
    if (profile.hasMinimumForRequest) return true;
    if (!mounted) return false;

    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const AccountProfileEditPage()),
    );
    if (saved == true) {
      ref.invalidate(accountOwnerProfileProvider);
      final updated = await ref.read(accountOwnerProfileProvider.future);
      return updated.hasMinimumForRequest;
    }
    return false;
  }

  void _scheduleRejectedDialog(AccountStatusSnapshot status) {
    final rejected = status.rejected;
    if (rejected == null ||
        status.current != RegistrationAccountType.user ||
        _saving) {
      return;
    }

    final userId = ref.read(supabaseProvider).auth.currentUser?.id ?? 'local';
    final applicationId = status.rejectedApplicationId?.trim() ?? '';
    final key =
        'account_status_rejected_seen_${userId}_${applicationId.isEmpty ? rejected.storageValue : applicationId}';
    if (_shownRejectedDialogs.contains(key)) return;
    _shownRejectedDialogs.add(key);
    final rejectionComment = status.rejectedComment?.trim() ?? '';

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(key) == true) return;
      await prefs.setBool(key, true);
      if (!mounted) return;
      final rejectedText = _isRussian
          ? 'Заявку на статус «${_statusLabel(rejected)}» отклонили. Сейчас у вас личный аккаунт. Вы можете отправить новую заявку позже.'
          : 'Your request for “${_statusLabel(rejected)}” was rejected. Your account is personal now. You can send a new request later.';
      if (_accountV2) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(_isRussian ? 'Заявка отклонена' : 'Request rejected'),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(rejectedText, style: AppText.body.copyWith(color: context.studio.ink)),
                  if (rejectionComment.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(
                      _isRussian ? 'Что исправить' : 'What to fix',
                      style: AppText.smallStrong.copyWith(color: context.studio.ink),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      rejectionComment,
                      style: AppText.small.copyWith(
                        color: context.studio.muted,
                        height: 1.45,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(_isRussian ? 'Понятно' : 'OK'),
              ),
            ],
          ),
        );
      } else {
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24),
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
            decoration: catalogDialogDecoration(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _isRussian ? 'ЗАЯВКА ОТКЛОНЕНА' : 'REQUEST REJECTED',
                  textAlign: TextAlign.center,
                  style: _accountCommandStyle(
                    size: 20,
                    spacing: 2.2,
                    weight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  rejectedText,
                  textAlign: TextAlign.center,
                  style: _accountBodyStyle(
                    color: kTextMuted,
                    weight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
                if (rejectionComment.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _CorrectionHintBlock(
                    title: _isRussian ? 'Что исправить' : 'What to fix',
                    text: rejectionComment,
                  ),
                ],
                const SizedBox(height: 22),
                BrandPillButton(
                  label: _isRussian ? 'ПОНЯТНО' : 'OK',
                  style: BrandPillStyle.dark,
                  onTap: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      );
      }
      if (applicationId.isNotEmpty) {
        await ref
            .read(accountStatusServiceProvider)
            .markRejectedApplicationSeen(applicationId);
        ref.invalidate(accountStatusProvider);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final asyncStatus = ref.watch(accountStatusProvider);

    return asyncStatus.when(
      loading: () => _AccountEntryCard(
        icon: Icons.badge_rounded,
        title: _title(),
        subtitle: '...',
        onTap: null,
      ),
      error: (_, _) => _AccountEntryCard(
        icon: Icons.badge_rounded,
        title: _title(),
        subtitle: _isRussian
            ? 'Не удалось загрузить статус'
            : 'Could not load status',
        onTap: null,
      ),
      data: (status) {
        _scheduleRejectedDialog(status);
        return _AccountEntryCard(
          icon: Icons.badge_rounded,
          title: _title(),
          subtitle: _subtitle(status),
          onTap: _saving ? null : () => _changeStatus(status),
        );
      },
    );
  }
}

class _DeleteAccountEntryCard extends ConsumerStatefulWidget {
  const _DeleteAccountEntryCard();

  @override
  ConsumerState<_DeleteAccountEntryCard> createState() =>
      _DeleteAccountEntryCardState();
}

class _DeleteAccountEntryCardState
    extends ConsumerState<_DeleteAccountEntryCard> {
  bool _isDeleting = false;

  Future<void> _deleteAccount() async {
    if (_isDeleting) return;

    final t = AppLocalizations.of(context)!;
    final confirmation = _accountV2
        ? showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(_sentenceCaseAccount(t.deleteAccountConfirmTitleUpper)),
              content: SizedBox(
                width: 420,
                child: Text(t.deleteAccountConfirmMessage, style: AppText.body.copyWith(color: context.studio.ink)),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(t.cancel),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Tokens.danger,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () => Navigator.of(context).pop(true),
                  child: Text(
                    _sentenceCaseAccount(t.deleteAccountConfirmActionUpper),
                  ),
                ),
              ],
            ),
          )
        : showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24),
        child: Container(
          padding: const EdgeInsets.fromLTRB(24, 26, 24, 20),
          decoration: catalogDialogDecoration(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t.deleteAccountConfirmTitleUpper,
                textAlign: TextAlign.center,
                style: _accountCommandStyle(
                  color: kTextDanger,
                  size: 20,
                  spacing: 2.2,
                  weight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                t.deleteAccountConfirmMessage,
                textAlign: TextAlign.center,
                style: _accountBodyStyle(
                  color: kTextMuted,
                  weight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: BrandPillButton(
                      label: t.cancel,
                      style: BrandPillStyle.light,
                      onTap: () => Navigator.of(context).pop(false),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: BrandPillButton(
                      label: t.deleteAccountConfirmActionUpper,
                      style: BrandPillStyle.dark,
                      onTap: () => Navigator.of(context).pop(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    final confirmed = await confirmation;
    if (confirmed != true || !mounted) return;

    setState(() => _isDeleting = true);
    try {
      await ref.read(accountDeletionServiceProvider).deleteMyAccount();
      if (!mounted) return;
      context.go(Routes.search);
      await ref.read(supabaseProvider).auth.signOut();
    } on AccountDeletionSetupRequiredException {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(t.deleteAccountSetupRequired)));
    } on AccountDeletionFailedException catch (e) {
      if (!mounted) return;
      final details = e.message.trim();
      final message = details.isEmpty
          ? t.deleteAccountFailed
          : '${t.deleteAccountFailed}\n$details';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(t.deleteAccountFailed)));
    } finally {
      if (mounted) setState(() => _isDeleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;

    return _AccountEntryCard(
      icon: Icons.delete_forever_rounded,
      title: t.deleteAccountUpper,
      subtitle: _isDeleting ? '...' : t.deleteAccountSubtitle,
      foregroundColor: kTextDanger,
      onTap: _isDeleting ? null : _deleteAccount,
    );
  }
}

class _BillingEntryCard extends StatelessWidget {
  const _BillingEntryCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ru = Localizations.localeOf(context).languageCode == 'ru';

    // The mobile app sells nothing: the entry is about the listing status
    // only (App Store 3.1.1), so it must not read as "plans".
    return _AccountEntryCard(
      icon: Icons.workspace_premium_rounded,
      title: kIsWeb
          ? t.billingTitleUpper
          : (ru ? 'РАЗМЕЩЕНИЕ АНКЕТЫ' : 'PROFILE LISTING'),
      subtitle: kIsWeb
          ? t.billingAccountEntrySubtitle
          : (ru ? 'Статус и срок показа в каталоге' : 'Status and listing period'),
      onTap: onTap,
    );
  }
}

class _DesktopSectionTitle extends StatelessWidget {
  const _DesktopSectionTitle({required this.title, required this.subtitle});

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: _accountCommandStyle(
              size: 24,
              spacing: 2.8,
              weight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: _accountBodyStyle(
              color: kTextMuted,
              size: 15,
              weight: FontWeight.w600,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopEmptyProfilesCard extends StatelessWidget {
  const _DesktopEmptyProfilesCard({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: _Card(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 168),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  gradient: BrandTheme.darkPillGradient,
                  borderRadius: BorderRadius.circular(kCardRadius),
                  boxShadow: BrandTheme.basePillShadow(isDark: true),
                ),
                child: const Icon(
                  Icons.person_add_alt_1_rounded,
                  color: Colors.white,
                  size: 32,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: _accountCommandStyle(
                  size: 15,
                  spacing: 2.0,
                  weight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _accountLocaleText(
                  context,
                  'Выберите тип анкеты и заполните данные для каталога',
                  'Choose a profile type and fill in catalog details',
                ),
                textAlign: TextAlign.center,
                style: _accountBodyStyle(
                  color: kTextMuted,
                  size: 14,
                  weight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountEntryCard extends StatelessWidget {
  const _AccountEntryCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.foregroundColor,
    this.avatarUrl,
    this.badge = 0,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Color? foregroundColor;
  final String? avatarUrl;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final accent = foregroundColor;
    final avatar = avatarUrl?.trim() ?? '';

    if (_accountV2) {
      return _NavRowV2(
        icon: icon,
        title: title,
        subtitle: subtitle,
        badge: badge,
        danger: foregroundColor == kTextDanger,
        avatarUrl: avatar,
        onTap: onTap,
      );
    }

    return GestureDetector(
      onTap: onTap,
      child: _Card(
        child: Row(
          children: [
            Container(
              width: kProfileSummaryImageSize,
              height: kProfileSummaryImageSize,
              decoration: BoxDecoration(
                gradient: BrandTheme.darkPillGradient,
                borderRadius: BorderRadius.circular(kCardRadius),
                boxShadow: BrandTheme.basePillShadow(isDark: true),
              ),
              clipBehavior: Clip.antiAlias,
              child: avatar.isNotEmpty
                  ? _NetworkThumbImage(
                      url: avatar,
                      fit: BoxFit.cover,
                      placeholder: Icon(
                        icon,
                        color: accent ?? Colors.white,
                        size: 28,
                      ),
                    )
                  : Icon(icon, color: accent ?? Colors.white, size: 28),
            ),
            const SizedBox(width: kProfileSummaryGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: _accountCommandStyle(
                      color: accent ?? kTextDark,
                      size: 18,
                      spacing: 2.1,
                      weight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: _accountBodyStyle(
                      color: accent ?? kTextMuted,
                      size: 15,
                      weight: FontWeight.w600,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
            ),
            if (badge > 0) ...[
              _AccountEntryBadge(count: badge),
              const SizedBox(width: 10),
            ],
            const Icon(
              Icons.arrow_forward_ios_rounded,
              size: kProfileVideoPlayIconSize,
              color: kTextMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountEntryBadge extends StatelessWidget {
  const _AccountEntryBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 22),
      height: 22,
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: BoxDecoration(
        color: BrandTheme.redTop,
        borderRadius: BorderRadius.circular(999),
        boxShadow: BrandTheme.basePillShadow(isDark: true),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w900,
          height: 1,
        ),
      ),
    );
  }
}

class _AddProfileAction extends StatelessWidget {
  const _AddProfileAction({
    required this.label,
    required this.onTap,
    this.onLogout,
    this.logoutLabel,
  });

  final String label;
  final VoidCallback onTap;
  final Future<void> Function()? onLogout;
  final String? logoutLabel;

  @override
  Widget build(BuildContext context) {
    final logout = onLogout;
    final logoutText = logoutLabel?.trim() ?? '';
    final hasLogout = logout != null && logoutText.isNotEmpty;

    return SizedBox(
      height: kProfileAddButtonSize,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: _PlusButton(onTap: onTap),
          ),
          Positioned.fill(
            left: kProfileAddButtonSize + kGap12,
            right: hasLogout
                ? _kAccountLogoutButtonWidth + kGap12
                : kProfileAddButtonSize + kGap12,
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  softWrap: false,
                  style: _accountCommandStyle(
                    size: 15,
                    spacing: 2.7,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
          if (hasLogout)
            Align(
              alignment: Alignment.centerRight,
              child: SizedBox(
                width: _kAccountLogoutButtonWidth,
                child: _LogoutButton(label: logoutText, onTap: logout),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlusButton extends StatefulWidget {
  const _PlusButton({required this.onTap});
  final VoidCallback onTap;

  @override
  State<_PlusButton> createState() => _PlusButtonState();
}

class _PlusButtonState extends State<_PlusButton> {
  bool _pressed = false;
  bool _flash = false;

  void _setPressed(bool v) {
    if (_pressed == v) return;
    setState(() => _pressed = v);
  }

  Future<void> _doFlash() async {
    setState(() => _flash = true);
    await Future.delayed(kProfileFlashDuration);
    if (mounted) setState(() => _flash = false);
  }

  @override
  Widget build(BuildContext context) {
    final glow = _pressed || _flash;

    return GestureDetector(
      onTapDown: (_) => _setPressed(true),
      onTapCancel: () => _setPressed(false),
      onTapUp: (_) {
        _setPressed(false);
        _doFlash();
        widget.onTap();
      },
      child: AnimatedScale(
        duration: kProfilePlusScaleDuration,
        scale: _pressed ? 0.985 : 1.0,
        child: AnimatedContainer(
          duration: kProfilePlusContainerDuration,
          width: kProfileAddButtonSize,
          height: kProfileAddButtonSize,
          decoration: profileAddButtonDecoration(glow: glow),
          child: const Center(
            child: Text(
              '+',
              style: TextStyle(
                color: Colors.white,
                fontSize: 28,
                height: 1,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LogoutButton extends StatelessWidget {
  const _LogoutButton({required this.label, required this.onTap});

  final String label;
  final Future<void> Function() onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => onTap(),
      child: Container(
        height: kProfileLogoutButtonHeight,
        padding: kProfileLogoutButtonPad,
        decoration: profileLogoutButtonDecoration(),
        alignment: Alignment.center,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: _accountCommandStyle(
              color: Colors.white,
              size: 15,
              spacing: 1.6,
              weight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyProfileImagePlaceholder extends StatelessWidget {
  const _EmptyProfileImagePlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(decoration: catalogPhotoPlaceholderDecoration());
  }
}

class _ProfileSummaryCard extends ConsumerWidget {
  const _ProfileSummaryCard({
    required this.profileId,
    required this.fullName,
    required this.status,
    required this.moderationComment,
    required this.onTap,
    required this.photoUrl,
    required this.uploadTask,
    required this.onRetryUpload,
    required this.onPauseUpload,
    required this.onResumeUpload,
    required this.onDismissUpload,
  });

  final String profileId;
  final String fullName;
  final ProfileStatus status;
  final String moderationComment;
  final String? photoUrl;
  final ProfileMediaUploadTask? uploadTask;
  final ValueChanged<ProfileMediaUploadTask> onRetryUpload;
  final ValueChanged<ProfileMediaUploadTask> onPauseUpload;
  final ValueChanged<ProfileMediaUploadTask> onResumeUpload;
  final ValueChanged<ProfileMediaUploadTask> onDismissUpload;
  final VoidCallback onTap;

  String _statusLabel(AppLocalizations t) {
    switch (status) {
      case ProfileStatus.pending:
        return t.profileStatusPendingUpper;
      case ProfileStatus.approved:
        return t.profileStatusApprovedUpper;
      case ProfileStatus.rejected:
        return t.profileStatusRejectedUpper;
      case ProfileStatus.draft:
        return t.profileStatusDraftUpper;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = AppLocalizations.of(context)!;
    final hasPhoto = photoUrl?.trim().isNotEmpty ?? false;
    final title = fullName.trim().isEmpty ? '—' : fullName.trim();
    final statusLabel = _statusLabel(t);
    final correctionText = moderationComment.trim();
    final placementEnd = ref
        .watch(_accountProfilePlacementProvider(profileId))
        .maybeWhen(data: (value) => value, orElse: () => null);
    final placementDate = placementEnd == null
        ? ''
        : '${placementEnd.day.toString().padLeft(2, '0')}.${placementEnd.month.toString().padLeft(2, '0')}.${placementEnd.year}';

    return GestureDetector(
      onTap: onTap,
      child: _Card(
        child: Row(
          children: [
            SizedBox(
              width: kProfileSummaryImageSize,
              height: kProfileSummaryImageSize,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(kProfileImageRadius),
                child: hasPhoto
                    ? _NetworkThumbImage(
                        url: photoUrl!,
                        fit: BoxFit.cover,
                        placeholder: const _EmptyProfileImagePlaceholder(),
                      )
                    : const _EmptyProfileImagePlaceholder(),
              ),
            ),
            const SizedBox(width: kProfileSummaryGap),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _accountCommandStyle(
                      size: 18,
                      spacing: 1.8,
                      weight: FontWeight.w700,
                    ),
                  ),
                  if (placementDate.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      _accountLocaleText(
                        context,
                        'РАЗМЕЩЕНА ДО $placementDate',
                        'PLACED UNTIL $placementDate',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _accountCommandStyle(
                        color: const Color(0xFF2E7D32),
                        size: 11,
                        spacing: 1.0,
                        weight: FontWeight.w800,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    statusLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _accountCommandStyle(
                      color: status == ProfileStatus.rejected
                          ? BrandTheme.redTop
                          : kTextMuted,
                      size: 11,
                      spacing: 1.1,
                      weight: FontWeight.w700,
                    ),
                  ),
                  if (uploadTask != null) ...[
                    const SizedBox(height: 8),
                    _ProfileUploadStatusLine(
                      task: uploadTask!,
                      onRetry: () => onRetryUpload(uploadTask!),
                      onPause: () => onPauseUpload(uploadTask!),
                      onResume: () => onResumeUpload(uploadTask!),
                      onDismiss: () => onDismissUpload(uploadTask!),
                    ),
                  ],
                  if (status == ProfileStatus.rejected &&
                      correctionText.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    _CorrectionHintBlock(
                      title: _accountLocaleText(
                        context,
                        'Что исправить',
                        'What to fix',
                      ),
                      text: correctionText,
                      compact: true,
                    ),
                  ],
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios_rounded,
              size: kProfileVideoPlayIconSize,
              color: kTextMuted,
            ),
          ],
        ),
      ),
    );
  }
}

class _CorrectionHintBlock extends StatelessWidget {
  const _CorrectionHintBlock({
    required this.title,
    required this.text,
    this.compact = false,
  });

  final String title;
  final String text;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 14,
        vertical: compact ? 8 : 12,
      ),
      decoration: BoxDecoration(
        color: BrandTheme.redTop.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(compact ? 16 : kCardRadius),
        border: Border.all(
          color: BrandTheme.redTop.withValues(alpha: 0.55),
          width: 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.edit_note_rounded,
            size: compact ? 18 : 22,
            color: BrandTheme.redTop,
          ),
          SizedBox(width: compact ? 7 : 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _accountCommandStyle(
                    color: BrandTheme.redTop,
                    size: compact ? 10 : 12,
                    spacing: compact ? 0.8 : 1.1,
                    weight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: compact ? 2 : 5),
                Text(
                  text,
                  maxLines: compact ? 3 : 5,
                  overflow: TextOverflow.ellipsis,
                  style: _accountBodyStyle(
                    color: kTextDark,
                    size: compact ? 12 : 14,
                    weight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileUploadStatusLine extends StatelessWidget {
  const _ProfileUploadStatusLine({
    required this.task,
    required this.onRetry,
    required this.onPause,
    required this.onResume,
    required this.onDismiss,
  });

  final ProfileMediaUploadTask task;
  final VoidCallback onRetry;
  final VoidCallback onPause;
  final VoidCallback onResume;
  final VoidCallback onDismiss;

  String _mediaLabel(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final parts = <String>[
      if (task.photoCount > 0)
        ru ? '${task.photoCount} фото' : '${task.photoCount} photo',
      if (task.videoCount > 0)
        ru ? '${task.videoCount} видео' : '${task.videoCount} video',
    ];
    return parts.join(' • ');
  }

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final isFailed = task.status == ProfileMediaUploadStatus.failed;
    final isDone = task.status == ProfileMediaUploadStatus.completed;
    final isPaused = task.status == ProfileMediaUploadStatus.paused;
    final label = switch (task.status) {
      ProfileMediaUploadStatus.uploading =>
        ru ? 'Медиа загружаются' : 'Media uploading',
      ProfileMediaUploadStatus.finalizing =>
        ru ? 'Сохраняем медиа в анкете' : 'Saving media to profile',
      ProfileMediaUploadStatus.paused =>
        ru ? 'Загрузка на паузе' : 'Media upload paused',
      ProfileMediaUploadStatus.failed =>
        ru ? 'Ошибка загрузки медиа' : 'Media upload failed',
      ProfileMediaUploadStatus.completed =>
        ru ? 'Медиа загружены' : 'Media uploaded',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: pillDecoration(isDark: isFailed, radius: 999).copyWith(
            border: Border.all(
              color: isDone
                  ? BrandTheme.redTop.withValues(alpha: 0.35)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (task.status == ProfileMediaUploadStatus.uploading ||
                  task.status == ProfileMediaUploadStatus.finalizing) ...[
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 7),
              ],
              Text(
                task.status == ProfileMediaUploadStatus.finalizing
                    ? '$label: ${_mediaLabel(context)}'
                    : '$label ${task.progressPercent}%: ${_mediaLabel(context)}',
                style: _accountBodyStyle(
                  color: isFailed ? Colors.white : kTextMuted,
                  size: 11,
                  weight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: task.progress,
            minHeight: 5,
            backgroundColor: kBorderColor.withValues(alpha: 0.35),
            color: isFailed ? BrandTheme.redTop : kTextDark,
          ),
        ),
        const SizedBox(height: 7),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final item in task.items.take(4))
              _UploadItemChip(item: item, compact: task.items.length > 2),
            if (task.items.length > 4)
              _UploadMoreChip(count: task.items.length - 4),
          ],
        ),
        const SizedBox(height: 7),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (task.canPause)
              _MiniUploadAction(label: ru ? 'ПАУЗА' : 'PAUSE', onTap: onPause),
            if (isPaused)
              _MiniUploadAction(
                label: ru ? 'ПРОДОЛЖИТЬ' : 'RESUME',
                onTap: onResume,
              ),
            if (isFailed)
              _MiniUploadAction(
                label: ru ? 'ПОВТОРИТЬ' : 'RETRY',
                onTap: onRetry,
              ),
            if (isFailed || isDone)
              _MiniUploadAction(
                label: ru ? 'СКРЫТЬ' : 'HIDE',
                onTap: onDismiss,
              ),
          ],
        ),
      ],
    );
  }
}

class _UploadItemChip extends StatelessWidget {
  const _UploadItemChip({required this.item, required this.compact});

  final ProfileMediaUploadItem item;
  final bool compact;

  String _label(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final type = item.isVideo
        ? (ru ? 'Видео' : 'Video')
        : (ru ? 'Фото' : 'Photo');
    final state = switch (item.status) {
      ProfileMediaUploadItemStatus.queued => ru ? 'в очереди' : 'queued',
      ProfileMediaUploadItemStatus.preparing => ru ? 'подготовка' : 'preparing',
      ProfileMediaUploadItemStatus.compressing => ru ? 'сжатие' : 'compressing',
      ProfileMediaUploadItemStatus.uploading =>
        '${ru ? 'загрузка' : 'uploading'} ${item.progressPercent}%',
      ProfileMediaUploadItemStatus.uploaded => ru ? 'готово' : 'done',
      ProfileMediaUploadItemStatus.paused => ru ? 'пауза' : 'paused',
      ProfileMediaUploadItemStatus.failed => ru ? 'ошибка' : 'failed',
    };
    return compact ? '$type: $state' : '$type ${item.name}: $state';
  }

  String _diagnosticLabel(BuildContext context) {
    final parts = <String>[];
    final error = item.error.trim();
    if (item.status == ProfileMediaUploadItemStatus.failed &&
        error.isNotEmpty) {
      parts.add(error);
    }
    final storage = item.webStorage.trim().toLowerCase();
    if (storage == 'opfs') {
      parts.add('OPFS');
    } else if (storage == 'indexeddb') {
      parts.add('IndexedDB fallback');
    } else if (storage == 'nativefs') {
      parts.add('File handle');
    }
    if (item.webRestored) {
      parts.add(
        Localizations.localeOf(context).languageCode == 'ru'
            ? 'восстановлено'
            : 'restored',
      );
    } else {
      final diagnostic = item.webDiagnostic.trim();
      if (diagnostic.isNotEmpty) parts.add(diagnostic);
    }
    return parts.join(' • ');
  }

  IconData get _icon {
    if (item.status == ProfileMediaUploadItemStatus.failed) {
      return Icons.error_rounded;
    }
    if (item.status == ProfileMediaUploadItemStatus.uploaded) {
      return Icons.check_circle_rounded;
    }
    if (item.status == ProfileMediaUploadItemStatus.uploading ||
        item.status == ProfileMediaUploadItemStatus.compressing ||
        item.status == ProfileMediaUploadItemStatus.preparing) {
      return Icons.sync_rounded;
    }
    if (item.status == ProfileMediaUploadItemStatus.paused) {
      return Icons.pause_circle_filled_rounded;
    }
    return item.isVideo ? Icons.play_circle_fill_rounded : Icons.image_rounded;
  }

  @override
  Widget build(BuildContext context) {
    final failed = item.status == ProfileMediaUploadItemStatus.failed;
    final diagnostic = _diagnosticLabel(context);
    return Container(
      constraints: const BoxConstraints(maxWidth: 240),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: pillDecoration(isDark: failed, radius: 999),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: diagnostic.isEmpty
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          Icon(_icon, size: 13, color: failed ? Colors.white : kTextMuted),
          const SizedBox(width: 5),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _label(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _accountBodyStyle(
                    color: failed ? Colors.white : kTextMuted,
                    size: 10,
                    weight: FontWeight.w800,
                  ),
                ),
                if (diagnostic.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    diagnostic,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _accountBodyStyle(
                      color: failed
                          ? Colors.white.withValues(alpha: 0.78)
                          : kTextMuted.withValues(alpha: 0.74),
                      size: 9,
                      weight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UploadMoreChip extends StatelessWidget {
  const _UploadMoreChip({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: pillDecoration(isDark: false, radius: 999),
      child: Text(
        '+$count',
        style: _accountBodyStyle(
          color: kTextMuted,
          size: 10,
          weight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _MiniUploadAction extends StatelessWidget {
  const _MiniUploadAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: pillDecoration(isDark: false, radius: 999),
        child: Text(
          label,
          style: _accountCommandStyle(
            color: kTextDark,
            size: 10,
            spacing: 0.8,
            weight: FontWeight.w800,
          ),
        ),
      ),
    );
  }
}

class _NetworkThumbImage extends StatelessWidget {
  const _NetworkThumbImage({
    required this.url,
    this.fit = BoxFit.cover,
    this.placeholder,
  });

  final String url;
  final BoxFit fit;
  final Widget? placeholder;

  @override
  Widget build(BuildContext context) {
    final fallback = placeholder ?? const _EmptyProfileImagePlaceholder();
    final trimmedUrl = url.trim();

    if (trimmedUrl.isEmpty) return fallback;

    return CachedNetworkImage(
      imageUrl: trimmedUrl,
      fit: fit,
      memCacheWidth: 240,
      maxWidthDiskCache: 480,
      fadeInDuration: const Duration(milliseconds: 180),
      placeholder: (_, _) => Container(
        color: kSurfaceLoading,
        alignment: Alignment.center,
        child: const SizedBox(
          width: kProfileFallbackSpinnerSize,
          height: kProfileFallbackSpinnerSize,
          child: CircularProgressIndicator(
            strokeWidth: kProfileFallbackSpinnerStroke,
          ),
        ),
      ),
      errorWidget: (_, _, _) => fallback,
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: _kProfileCardPad,
      decoration: catalogCardDecoration(),
      child: child,
    );
  }
}

class _StatusOptionRow extends StatelessWidget {
  const _StatusOptionRow({
    required this.title,
    required this.selected,
    required this.pending,
    required this.onTap,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final bool pending;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final borderColor = selected
        ? BrandTheme.redTop.withValues(alpha: 0.55)
        : Colors.white.withValues(alpha: 0.72);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(kSearchRadius),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          decoration: catalogSearchDecoration(
            borderColor: borderColor,
            borderWidth: selected ? 1.4 : 1,
            radius: kSearchRadius,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: _accountBodyStyle(
                        color: kTextDark,
                        size: 16,
                        spacing: 0.3,
                        weight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        subtitle!,
                        style: _accountBodyStyle(
                          color: kTextMuted,
                          size: 13,
                          weight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (selected)
                const Icon(
                  Icons.check_circle_rounded,
                  color: BrandTheme.redTop,
                  size: 22,
                )
              else if (pending)
                const Icon(
                  Icons.hourglass_top_rounded,
                  color: kTextMuted,
                  size: 22,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
