part of 'public_account_profile_page.dart';

extension _PublicAccountV2 on PublicAccountProfilePage {
  Widget _buildV2(
    BuildContext context,
    WidgetRef ref,
    bool ru,
    AsyncValue<PublicAccountProfile?> value,
  ) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    void catalogue() => context.go(Routes.search);
    final profile = value.valueOrNull;
    final loaded = profile != null && profile.userId.isNotEmpty;
    final byId = rawTag.startsWith(publicAccountIdPrefix);
    final request = byId ? rawTag : normalizeAccountTag(rawTag);
    final body = value.when(
      // A retry shows the loading state, not the old failure.
      skipLoadingOnRefresh: false,
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: SkeletonList(rows: 3),
      ),
      // A failure is not a missing account: it says so, keeps the server's
      // words to itself and offers to try again. The way back to the
      // catalogue stays in the frame around the page.
      error: (_, _) => StudioListMessage(
        icon: Icons.cloud_off_rounded,
        title: ru ? 'Не удалось открыть' : 'Could not open',
        hint: ru
            ? 'Проверьте соединение и попробуйте ещё раз.'
            : 'Check your connection and try again.',
        actionLabel: ru ? 'Повторить' : 'Retry',
        onAction: () => ref.invalidate(publicAccountProfileProvider(request)),
      ),
      data: (p) {
        if (p == null || p.userId.isEmpty) {
          return StudioListMessage(
            title: ru ? 'Аккаунт не найден' : 'Account not found',
            hint: byId
                ? (ru
                      ? 'Проверьте ссылку: такого аккаунта нет.'
                      : 'Check the link: there is no such account.')
                : (ru
                      ? 'Этот @tag скрыт или ещё не создан.'
                      : 'This @tag is hidden or does not exist yet.'),
            actionLabel: ru ? 'В каталог' : 'Catalogue',
            onAction: catalogue,
          );
        }
        final viewer = ref.watch(currentUserIdProvider);
        return _StudioAccount(
          key: ValueKey(p.userId),
          profile: p,
          wide: wide,
          ru: ru,
          viewer: viewer,
          role: p.accountType == RegistrationAccountType.user
              ? ''
              : _accountTypeLabel(context, p.accountType),
          onMessage: () => viewer == null
              ? context.go(PublicPageFrame.loginWithReturn(context))
              : _startDirectChat(context, ref, p),
        );
      },
    );
    if (wide || !loaded || value.hasError) {
      return PublicPageFrame(
        useStudio: true,
        onBack: catalogue,
        backLabel: ru ? 'Каталог' : 'Catalogue',
        child: body,
      );
    }
    return Scaffold(
      backgroundColor: context.studio.canvas,
      body: SafeArea(child: body),
    );
  }
}

enum _Section { profiles, posts, about }

class _StudioAccount extends ConsumerStatefulWidget {
  const _StudioAccount({
    super.key,
    required this.profile,
    required this.wide,
    required this.ru,
    required this.viewer,
    required this.role,
    required this.onMessage,
  });
  final PublicAccountProfile profile;
  final bool wide, ru;
  final String? viewer;
  final String role;
  final VoidCallback onMessage;
  @override
  ConsumerState<_StudioAccount> createState() => _StudioAccountState();
}

class _StudioAccountState extends ConsumerState<_StudioAccount> {
  _Section? _selected;

  // Profiles past the first page, asked for with «Показать ещё».
  final _moreProfiles = <RepresentedProfile>[];
  bool _loadingMore = false;
  bool _moreFailed = false;
  bool _allLoaded = false;

  Future<void> _loadMoreProfiles(List<RepresentedProfile> shown) async {
    if (_loadingMore) return;
    setState(() {
      _loadingMore = true;
      _moreFailed = false;
    });
    try {
      final page = await fetchRepresentedProfiles(
        ref.read(supabaseProvider),
        widget.profile.userId,
        offset: shown.length,
      );
      if (!mounted) return;
      final known = {for (final item in shown) item.id};
      setState(() {
        _moreProfiles.addAll(page.where((item) => !known.contains(item.id)));
        _allLoaded = page.length < representedProfilesLimit;
        _loadingMore = false;
      });
    } catch (_) {
      // The button stays and says so; pressing it asks again.
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _moreFailed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.profile;
    final ru = widget.ru;
    final wide = widget.wide;
    final c = context.studio;
    // A fresh first page starts the list over.
    ref.listen(representedProfilesProvider(p.userId), (_, _) {
      _moreProfiles.clear();
      _allLoaded = false;
      _moreFailed = false;
    });
    final profiles = ref.watch(representedProfilesProvider(p.userId));
    final firstPage = profiles.valueOrNull ?? const <RepresentedProfile>[];
    final items = [...firstPage, ..._moreProfiles];
    final mayHaveMore =
        firstPage.length >= representedProfilesLimit && !_allLoaded;
    final links = parseAccountLinks(
      website: p.website,
      social: p.socialUrl,
      ru: ru,
    );
    final labels = {
      if (items.isNotEmpty || profiles.isLoading || profiles.hasError)
        _Section.profiles: ru ? 'Анкеты' : 'Profiles',
      _Section.posts: ru ? 'Посты' : 'Posts',
      if (links.isNotEmpty || p.bio.isNotEmpty)
        _Section.about: ru ? 'Об аккаунте' : 'About',
    };
    final section = labels.containsKey(_selected)
        ? _selected!
        : labels.keys.first;
    final content = switch (section) {
      _Section.profiles => profiles.when(
        skipLoadingOnRefresh: false,
        loading: () =>
            const SizedBox(height: 126, child: SkeletonList(rows: 2)),
        // Only this block is asked again; the rest of the page stays.
        error: (_, _) => Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(
              ru ? 'Не удалось загрузить анкеты' : 'Could not load profiles',
              style: AppText.small.copyWith(color: c.muted),
            ),
            TextButton(
              key: const ValueKey('account-profiles-retry'),
              onPressed: () =>
                  ref.invalidate(representedProfilesProvider(p.userId)),
              child: Text(ru ? 'Повторить' : 'Retry'),
            ),
          ],
        ),
        data: (_) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AccountProfilesSection(items: items),
            // The same wording as under the posts.
            if (mayHaveMore)
              TextButton(
                key: const ValueKey('account-profiles-more'),
                onPressed: _loadingMore
                    ? null
                    : () => _loadMoreProfiles(items),
                child: Text(
                  _loadingMore
                      ? (ru ? 'Загружаем…' : 'Loading…')
                      : _moreFailed
                      ? (ru
                            ? 'Не удалось загрузить. Повторить'
                            : 'Could not load. Retry')
                      : (ru ? 'Показать ещё' : 'Show more'),
                ),
              ),
          ],
        ),
      ),
      _Section.posts => AuthorPostsSection(userId: p.userId),
      _Section.about => _AccountAbout(bio: p.bio, links: links),
    };
    final inset = MediaQuery.sizeOf(context).width < 365 ? 16.0 : 21.0;
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _AccountCover(
          profile: p,
          wide: wide,
          role: widget.role,
          ru: ru,
          inset: inset,
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(
            wide ? 0 : inset,
            19,
            wide ? 0 : inset,
            18,
          ),
          child: _AccountActions(account: widget),
        ),
      ],
    );
    final details = Padding(
      padding: EdgeInsets.symmetric(horizontal: wide ? 0 : inset),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (labels.length > 1)
            _AccountTabs(
              labels: labels,
              current: section,
              // A number is shown only when it is the whole number.
              count: mayHaveMore ? 0 : items.length,
              onSelect: (s) => setState(() => _selected = s),
            )
          else
            Text(labels.values.first, style: AppText.h2.copyWith(color: c.ink)),
          const SizedBox(height: 12),
          content,
        ],
      ),
    );
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        wide ? 32 : 0,
        wide ? 32 : 0,
        wide ? 32 : 0,
        48,
      ),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 1060 : 550),
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 4, child: identity),
                    const SizedBox(width: 44),
                    Expanded(flex: 6, child: details),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [identity, details],
                ),
        ),
      ),
    );
  }
}

class _AccountCover extends StatelessWidget {
  const _AccountCover({
    required this.profile,
    required this.wide,
    required this.role,
    required this.ru,
    required this.inset,
  });
  final PublicAccountProfile profile;
  final bool wide, ru;
  final String role;
  final double inset;
  @override
  Widget build(BuildContext context) {
    final p = profile;
    final name = p.displayName == '@'
        ? (ru ? 'Аккаунт' : 'Account')
        : p.displayName;
    final job = {
      if (p.position.isNotEmpty && p.position != name)
        p.position
      else if (role.isNotEmpty && role != name)
        role,
      if (p.companyName.isNotEmpty && p.companyName != name) p.companyName,
    }.join(' · ');
    final meta = [
      if (p.accountTag.isNotEmpty && name != '@${p.accountTag}')
        '@${p.accountTag}',
      if (p.locationLabel.isNotEmpty) p.locationLabel,
    ].join('   ·   ');
    final initials = name
        .replaceFirst(RegExp(r'^@'), '')
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((w) => w.characters.first)
        .join()
        .toUpperCase();
    final fallback = DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xff67203d), Color(0xff261b23)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 36, 28, 40),
          child: FittedBox(
            alignment: Alignment.centerRight,
            child: Text(
              initials,
              textScaler: TextScaler.noScaling,
              style: AppText.display.copyWith(
                fontWeight: FontWeight.w700,
                color: Colors.white.withValues(alpha: .11),
              ),
            ),
          ),
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(wide ? 24 : 0),
      child: Stack(
        children: [
          Positioned.fill(
            child: p.avatarUrl.isEmpty
                ? fallback
                : CachedNetworkImage(
                    imageUrl: p.avatarUrl,
                    fit: BoxFit.cover,
                    alignment: const Alignment(0, -.54),
                    placeholder: (_, _) => fallback,
                    errorWidget: (_, _, _) => fallback,
                  ),
          ),
          const Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, .34, .57, 1],
                  colors: [
                    Color(0xa6100c10),
                    Color(0x00100c10),
                    Color(0x62100c10),
                    Color(0xeb100c10),
                  ],
                ),
              ),
            ),
          ),
          Container(
            constraints: BoxConstraints(minHeight: wide ? 435 : 278),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 6, 10, 0),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).backButtonTooltip,
                        onPressed: () =>
                            popOr(context, () => context.go(Routes.search)),
                        icon: const Icon(
                          Icons.arrow_back_rounded,
                          color: Colors.white,
                          size: 21,
                        ),
                      ),
                      Expanded(
                        child: wide
                            ? const SizedBox.shrink()
                            : InkWell(
                                onTap: () => context.go(Routes.castings),
                                child: SizedBox(
                                  height: 48,
                                  child: Center(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          ClipOval(
                                            child: ColoredBox(
                                              color: Colors.white,
                                              child: Image.asset(
                                                'assets/images/pk-logo-red-512.png',
                                                width: 26,
                                                height: 26,
                                                semanticLabel: 'PK',
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          const Text(
                                            'MANAGEMENT',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 1.75,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      SizedBox(
                        width: 48,
                        child: AccountActionsMenu(
                          userId: p.userId,
                          displayName: name,
                        ),
                      ),
                    ],
                  ),
                ),

                Container(
                  padding: EdgeInsets.fromLTRB(inset, 46, inset, 21),
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.transparent,
                        Color(0x7d100d10),
                        Color(0xa6100d10),
                      ],
                      stops: [0, .32, 1],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (job.isNotEmpty) ...[
                        Text(
                          job,
                          style: AppText.smallStrong.copyWith(
                            color: Colors.white,
                            fontSize: 13,
                            letterSpacing: .2,
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                      Semantics(
                        header: true,
                        child: Text(
                          name,
                          style: AppText.display.copyWith(
                            fontSize: wide ? 36 : 33,
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1.35,
                          ),
                        ),
                      ),
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 7),
                        Text(
                          meta,
                          style: AppText.small.copyWith(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ],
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

class _AccountActions extends StatelessWidget {
  const _AccountActions({required this.account});
  final _StudioAccount account;
  @override
  Widget build(BuildContext context) {
    final owner = account.viewer == account.profile.userId;
    final t = AppLocalizations.of(context)!;
    final primary = FilledButton.icon(
      onPressed: owner ? () => context.go(Routes.me) : account.onMessage,
      icon: Icon(
        owner ? Icons.north_east_rounded : Icons.chat_bubble_outline_rounded,
        size: 17,
      ),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      label: Text(
        owner
            ? t.myProfileTab
            : account.viewer == null
            ? t.signInTitle
            : (account.ru ? 'Написать' : 'Message'),
        textAlign: TextAlign.center,
      ),
    );
    if (owner) return primary;
    final follow = FollowButton(
      userId: account.profile.userId,
      showCount: false,
      onCover: true,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        if (box.maxWidth < 265 * scale) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [primary, const SizedBox(height: 10), follow],
          );
        }
        return Row(
          children: [
            Expanded(child: primary),
            const SizedBox(width: 10),
            Expanded(child: follow),
          ],
        );
      },
    );
  }
}

class _AccountTabs extends StatelessWidget {
  const _AccountTabs({
    required this.labels,
    required this.current,
    required this.count,
    required this.onSelect,
  });
  final Map<_Section, String> labels;
  final _Section current;
  final int count;
  final ValueChanged<_Section> onSelect;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    Widget tab(_Section section) {
      final active = section == current;
      final number = section == _Section.profiles && count > 0;
      return Semantics(
        selected: active,
        child: TextButton(
          key: ValueKey('account-tab-${section.name}'),
          onPressed: () => onSelect(section),
          style: TextButton.styleFrom(
            backgroundColor: active ? c.paper : Colors.transparent,
            foregroundColor: active ? c.ink : c.muted,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
            minimumSize: const Size(0, 44),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: const StadiumBorder(),
            textStyle: AppText.small.copyWith(
              fontSize: 13,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
          child: Text.rich(
            TextSpan(
              text: labels[section],
              children: [
                if (number)
                  TextSpan(
                    text: '  $count',
                    style: TextStyle(
                      color: c.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
              ],
            ),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, box) {
        final stacked =
            box.maxWidth <
            (labels.length == 3 ? 272 : 190) *
                MediaQuery.textScalerOf(context).scale(13) /
                13;
        return Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: c.veil,
            borderRadius: BorderRadius.circular(26),
          ),
          child: stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: labels.keys.map(tab).toList(),
                )
              : Row(
                  children: [
                    for (final s in labels.keys)
                      Expanded(
                        flex: s == _Section.posts ? 8 : 11,
                        child: tab(s),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

class _AccountAbout extends StatelessWidget {
  const _AccountAbout({required this.bio, required this.links});
  final String bio;
  final List<AccountLink> links;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (bio.isNotEmpty) ...[
            SelectableText(
              bio,
              style: AppText.body.copyWith(color: c.ink, height: 1.55),
            ),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final link in links)
                TextButton.icon(
                  onPressed: () async {
                    final uri = Uri.tryParse(link.url);
                    if (uri == null) return;
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  },
                  style: TextButton.styleFrom(
                    foregroundColor: c.accent,
                    minimumSize: const Size(0, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    textStyle: AppText.smallStrong,
                  ),
                  label: Text(link.label),
                  iconAlignment: IconAlignment.end,
                  icon: const Icon(Icons.north_east_rounded, size: 15),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
