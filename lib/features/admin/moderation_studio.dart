part of 'moderation_admin_page.dart';

bool _ru(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ru';
String _profileName(MyProfileState p) =>
    p.fullName.trim().isEmpty ? p.id : p.fullName.trim();
String _summary(BuildContext context, MyProfileState p) {
  final t = AppLocalizations.of(context)!;
  return [
    if (p.city.trim().isNotEmpty) p.city.trim(),
    if (p.displayAge > 0) t.ageYears(p.displayAge).replaceAll(' ', '\u00a0'),
    if (p.height > 0) '${p.height}\u00a0${_ru(context) ? 'см' : 'cm'}',
  ].join(' · ');
}

class _StudioColumns extends StatelessWidget {
  const _StudioColumns({
    required this.queue,
    required this.review,
    required this.focus,
  });
  final FocusNode focus;
  final _StudioQueue queue;
  final _StudioReview? review;

  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final pane = review;
    if (pane == null || event is! KeyDownEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isMetaPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed) {
      return KeyEventResult.ignored;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused?.widget is EditableText ||
        focused?.findAncestorWidgetOfExactType<EditableText>() != null) {
      return KeyEventResult.ignored;
    }
    final action = switch (event.logicalKey) {
      LogicalKeyboardKey.keyA => pane.onApprove,
      LogicalKeyboardKey.keyR => pane.onReject,
      LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.keyJ => pane.next,
      LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.keyK => pane.previous,
      _ => null,
    };
    if (action == null) return KeyEventResult.ignored;
    action();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Focus(
      focusNode: focus,
      autofocus: true,
      onKeyEvent: _key,
      child: LayoutBuilder(
        builder: (context, box) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: (box.maxWidth * .38).clamp(314.0, 430.0),
                child: queue,
              ),
              VerticalDivider(width: 36, thickness: 1, color: c.line),
              Expanded(child: review ?? const SizedBox.shrink()),
            ],
          );
        },
      ),
    );
  }
}

class _StudioQueue extends StatelessWidget {
  const _StudioQueue({
    required this.items,
    required this.total,
    required this.selected,
    required this.search,
    required this.filter,
    required this.onChange,
    required this.onSelect,
  });
  final List<MyProfileState> items;
  final int total;
  final String? selected;
  final TextEditingController search;
  final String filter;
  final ValueChanged<String> onChange;
  final ValueChanged<MyProfileState> onSelect;

  @override
  Widget build(BuildContext context) {
    final ru = _ru(context);
    final c = context.studio;
    final count = items.length;
    final wide =
        MediaQuery.sizeOf(context).width >= _moderationDesktopBreakpoint;
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 580),
        child: CustomScrollView(
          key: const PageStorageKey('moderation-queue'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    wide
                        ? (ru ? 'Очередь · $count' : 'Queue · $count')
                        : count == total
                        ? (ru ? 'На проверке · $total' : 'Pending · $total')
                        : (ru
                              ? 'Найдено: $count из $total'
                              : 'Found $count of $total'),
                    style: wide
                        ? AppText.h2.copyWith(color: c.ink)
                        : AppText.small.copyWith(color: c.muted),
                  ),
                  const SizedBox(height: 12),
                  StudioSearchField(
                    controller: search,
                    hint: ru ? 'Имя или город' : 'Name or city',
                    clearTooltip: ru ? 'Очистить' : 'Clear',
                    onChanged: (_) => onChange(filter),
                  ),
                  const SizedBox(height: 10),
                  _ReviewTabs(
                    labels: ru
                        ? const ['Все', 'Анкеты', 'Новые медиа']
                        : const ['All', 'Profiles', 'New media'],
                    index: _moderationFilters.indexOf(filter),
                    onChanged: (i) => onChange(_moderationFilters[i]),
                  ),
                  const SizedBox(height: 14),
                ],
              ),
            ),
            if (items.isEmpty)
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    AdminEmptyV2(
                      text: ru ? 'Ничего не найдено' : 'Nothing found',
                    ),
                    TextButton(
                      onPressed: () {
                        search.clear();
                        onChange('all');
                      },
                      child: Text(ru ? 'Сбросить' : 'Reset'),
                    ),
                  ],
                ),
              ),
            SliverList.builder(
              itemCount: count,
              itemBuilder: (context, i) {
                final p = items[i];
                return _ReviewCard(
                  key: ValueKey('review-${p.id}'),
                  profile: p,
                  selected: p.id == selected,
                  onTap: () => onSelect(p),
                );
              },
            ),
            if (wide)
              SliverToBoxAdapter(
                child: Text(
                  ru
                      ? '↑ ↓  Анкеты     A  Одобрить     R  Отклонить'
                      : '↑ ↓  Profiles     A  Approve     R  Reject',
                  style: AppText.caption.copyWith(color: c.muted),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        ),
      ),
    );
  }
}

class _ReviewTabs extends StatelessWidget {
  const _ReviewTabs({
    required this.labels,
    required this.index,
    required this.onChanged,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.dark ? c.paper : c.veil,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: c.line),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < labels.length; i++)
                Expanded(
                  flex: labels.length == 3 ? [22, 33, 45][i] : 1,
                  child: Semantics(
                    selected: index == i,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 3,
                          vertical: 6,
                        ),
                        backgroundColor: index == i
                            ? (c.dark ? c.veil : c.paper)
                            : null,
                        foregroundColor: index == i ? c.ink : c.muted,
                        textStyle: AppText.smallStrong.copyWith(
                          fontSize: 13,
                          height: 1.25,
                          fontWeight: index == i
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => onChanged(i),
                      child: Text(labels[i], textAlign: TextAlign.center),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ReviewTag extends StatelessWidget {
  const _ReviewTag(this.profile);
  final MyProfileState profile;
  @override
  Widget build(BuildContext context) {
    final ru = _ru(context);
    return profile.hasPendingMedia
        ? AdminDataBadge(
            ru ? 'Новые медиа' : 'New media',
            Icons.collections_outlined,
            context.studio.accent,
          )
        : AdminDataBadge(
            ru ? 'Анкета' : 'Profile',
            Icons.person_outline_rounded,
            context.studio.muted,
          );
  }
}

class _ReviewCard extends StatelessWidget {
  const _ReviewCard({
    super.key,
    required this.profile,
    required this.selected,
    required this.onTap,
  });
  final MyProfileState profile;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final meta = _summary(context, profile);
    final media = _ReviewMedia(profile);
    final portrait = [
      ...media.fresh,
      ...media.current,
    ].where((m) => !m.isVideo).firstOrNull;
    final narrow = MediaQuery.sizeOf(context).width < 360;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Semantics(
        selected: selected,
        button: true,
        child: Material(
          clipBehavior: Clip.antiAlias,
          color: c.dark ? c.veil : c.paper,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(19),
            side: BorderSide(
              color: selected ? c.accent : c.line,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(11),
              child: Row(
                children: [
                  SizedBox(
                    width: narrow ? 60 : 79,
                    child: AspectRatio(
                      aspectRatio: .75,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: _ReviewImage(item: portrait, thumbnail: true),
                      ),
                    ),
                  ),
                  SizedBox(width: narrow ? 9 : 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _ReviewTag(profile),
                        const SizedBox(height: 6),
                        Text(
                          _profileName(profile),
                          style: AppText.bodyStrong.copyWith(
                            height: 1.18,
                            letterSpacing: -.35,
                            color: c.ink,
                          ),
                        ),
                        if (meta.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            meta,
                            style: AppText.caption.copyWith(
                              color: c.muted,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: selected ? c.accent : c.muted,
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

class _StudioReview extends StatelessWidget {
  const _StudioReview({
    super.key,
    required this.profile,
    required this.index,
    required this.total,
    required this.back,
    required this.previous,
    required this.next,
    required this.onApprove,
    required this.onReject,
    required this.onPreview,
  });
  final MyProfileState profile;
  final int index, total;
  final VoidCallback? back, previous, next, onApprove, onReject;
  final VoidCallback onPreview;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = _ru(context);
    final p = profile;
    final summary = _summary(context, p);
    final pos = ru ? '${index + 1} из $total' : '${index + 1} of $total';
    final bar = Row(
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: back == null
                ? Text(
                    ru ? 'Проверка анкеты' : 'Profile review',
                    style: AppText.h2.copyWith(color: c.ink),
                  )
                : TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: c.muted,
                      minimumSize: const Size(0, 46),
                    ),
                    onPressed: back,
                    icon: const Icon(Icons.arrow_back_rounded, size: 18),
                    label: Text(ru ? 'Очередь' : 'Queue'),
                  ),
          ),
        ),
        IconButton(
          onPressed: previous,
          tooltip: ru ? 'Предыдущая анкета' : 'Previous profile',
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Text(pos, style: AppText.smallStrong.copyWith(color: c.ink)),
        IconButton(
          onPressed: next,
          tooltip: ru ? 'Следующая анкета' : 'Next profile',
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ReviewTag(p),
        const SizedBox(height: 7),
        Text(
          _profileName(p),
          style: AppText.h1.copyWith(
            fontSize: 26,
            letterSpacing: -.8,
            color: c.ink,
          ),
        ),
        if (summary.isNotEmpty) ...[
          const SizedBox(height: 5),
          Text(summary, style: AppText.small.copyWith(color: c.muted)),
        ],
        const SizedBox(height: 14),
        _ReviewFacts(p),
        TextButton.icon(
          onPressed: onPreview,
          style: TextButton.styleFrom(
            foregroundColor: c.muted,
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 46),
          ),
          icon: const Icon(Icons.visibility_outlined, size: 18),
          label: Text(ru ? 'Предпросмотр в каталоге' : 'Preview in catalogue'),
        ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final horizontal = box.maxWidth >= 650;
        final height = horizontal ? 410.0 : box.maxWidth.clamp(260.0, 380.0);
        final gallery = Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: height * 1.05),
            child: _ReviewGallery(profile: p, height: height),
          ),
        );
        final actions = _ReviewActions(
          onApprove: onApprove,
          onReject: onReject,
        );
        final small =
            box.maxHeight < 430 ||
            MediaQuery.textScalerOf(context).scale(14) > 18;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            bar,
            Expanded(
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.only(top: 8, bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (horizontal)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 11, child: gallery),
                          const SizedBox(width: 22),
                          Expanded(flex: 10, child: info),
                        ],
                      )
                    else ...[
                      gallery,
                      const SizedBox(height: 14),
                      info,
                    ],
                    if (small) actions,
                  ],
                ),
              ),
            ),
            if (!small) actions,
          ],
        );
      },
    );
  }
}

class _ReviewActions extends StatelessWidget {
  const _ReviewActions({required this.onApprove, required this.onReject});
  final VoidCallback? onApprove, onReject;
  @override
  Widget build(BuildContext context) {
    final ru = _ru(context);
    final no = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(foregroundColor: context.studio.accent),
      onPressed: onReject,
      icon: const Icon(Icons.close_rounded, size: 17),
      label: Text(ru ? 'Отклонить' : 'Reject'),
    );
    final yes = FilledButton.icon(
      onPressed: onApprove,
      icon: const Icon(Icons.check_rounded, size: 17),
      label: Text(ru ? 'Одобрить' : 'Approve'),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 12),
      child: LayoutBuilder(
        builder: (context, box) {
          return box.maxWidth < MediaQuery.textScalerOf(context).scale(302)
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [no, const SizedBox(height: 8), yes],
                )
              : Row(
                  children: [
                    Expanded(child: no),
                    const SizedBox(width: 10),
                    Expanded(child: yes),
                  ],
                );
        },
      ),
    );
  }
}

class _ReviewFacts extends StatelessWidget {
  const _ReviewFacts(this.p);
  final MyProfileState p;

  @override
  Widget build(BuildContext context) {
    final ru = _ru(context);
    final c = context.studio;
    final sizes = [p.bust, p.waist, p.hips];
    final facts = {
      ru ? 'Страна' : 'Country': p.country,
      if (sizes.any((v) => v > 0))
        ru ? 'Параметры' : 'Measurements': sizes
            .map((v) => v > 0 ? '$v' : '—')
            .join(' / '),
      if (p.shoeSize > 0) ru ? 'Обувь' : 'Shoes': '${p.shoeSize}',
      ru ? 'Глаза' : 'Eyes': p.eyeColor,
      ru ? 'Волосы' : 'Hair': p.hairColor,
      ru ? 'О себе' : 'About': p.resume,
      ru ? 'Опыт' : 'Experience': p.experience,
      ru ? 'Навыки' : 'Skills': p.skills,
      ru ? 'Услуги' : 'Services': p.services,
      ru ? 'Жанры' : 'Genres': p.genres,
      ru ? 'Оборудование' : 'Equipment': p.equipment,
    }..removeWhere((_, v) => v.trim().isEmpty);
    if (facts.isEmpty) return const SizedBox.shrink();
    final shape = Border.symmetric(horizontal: BorderSide(color: c.line));
    return ExpansionTile(
      shape: shape,
      collapsedShape: shape,
      tilePadding: EdgeInsets.zero,
      iconColor: c.ink,
      collapsedIconColor: c.muted,
      title: Text(
        ru ? 'Параметры и опыт' : 'Measurements and experience',
        style: AppText.smallStrong.copyWith(color: c.ink),
      ),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final f in facts.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text.rich(
              TextSpan(
                text: '${f.key}: ',
                style: AppText.small.copyWith(color: c.muted),
                children: [
                  TextSpan(
                    text: f.value.trim(),
                    style: AppText.smallStrong.copyWith(color: c.ink),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
