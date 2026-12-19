part of 'casting_editor_studio.dart';

String _dateText(BuildContext context, Set<DateTime> dates) {
  if (dates.isEmpty) {
    return Localizations.localeOf(context).languageCode == 'ru'
        ? 'Даты не выбраны'
        : 'Dates not selected';
  }
  final groups = <(int, int), List<int>>{};
  for (final date in dates.toList()..sort()) {
    (groups[(date.year, date.month)] ??= []).add(date.day);
  }
  final ru = Localizations.localeOf(context).languageCode == 'ru';
  return groups.entries
      .map((entry) {
        final (year, month) = entry.key;
        final days = entry.value.join(', ');
        final name = ru
            ? const [
                'января',
                'февраля',
                'марта',
                'апреля',
                'мая',
                'июня',
                'июля',
                'августа',
                'сентября',
                'октября',
                'ноября',
                'декабря',
              ][month - 1]
            : const [
                'Jan',
                'Feb',
                'Mar',
                'Apr',
                'May',
                'Jun',
                'Jul',
                'Aug',
                'Sep',
                'Oct',
                'Nov',
                'Dec',
              ][month - 1];
        return ru ? '$days $name $year' : '$name $days, $year';
      })
      .join(' · ');
}

Widget _photo(String url) => CachedNetworkImage(
  imageUrl: url,
  fit: BoxFit.cover,
  fadeInDuration: Duration.zero,
  fadeOutDuration: Duration.zero,
  errorWidget: (_, _, _) =>
      const Center(child: Icon(Icons.broken_image_outlined)),
);

class _Cover extends StatelessWidget {
  const _Cover({required this.draft});
  final CastingDraft draft;
  Widget? _picture() {
    for (final map in draft.existing) {
      final ref = CastingReferenceMedia.fromJson(map);
      if (ref.kind == CastingReferenceMediaKind.image) return _photo(ref.url);
    }
    for (final item in draft.pending) {
      if (item.kind == CastingReferenceMediaKind.image) {
        return Image.memory(
          item.bytes,
          fit: BoxFit.cover,
          cacheWidth: 800,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        );
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final photo = _picture();
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    const graphite = Color(0xff282528);
    final narrow = MediaQuery.textScalerOf(context).scale(16) > 19;
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: ColoredBox(
        color: graphite,
        child: Stack(
          children: [
            if (photo != null)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FractionallySizedBox(
                    widthFactor: .55,
                    heightFactor: 1,
                    child: photo,
                  ),
                ),
              ),
            const Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      graphite,
                      graphite,
                      Color(0xad282528),
                      Color(0x15282528),
                    ],
                    stops: [0, .44, .68, 1],
                  ),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 174),
              child: FractionallySizedBox(
                widthFactor: photo == null
                    ? 1
                    : narrow
                    ? .82
                    : .74,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(19, 21, 12, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.circle,
                            color: Color(0xffff9893),
                            size: 8,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              castingProjectStageLabel(context, draft.stage),
                              style: AppText.smallStrong.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 17),
                      Text(
                        draft.title.trim().isEmpty
                            ? (ru ? 'Без названия' : 'Untitled')
                            : draft.title.trim(),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.h1.copyWith(
                          color: Colors.white,
                          letterSpacing: -.85,
                          height: 1.08,
                          fontSize: 25,
                        ),
                      ),
                      const SizedBox(height: 15),
                      Row(
                        children: [
                          const Icon(
                            Icons.calendar_today_outlined,
                            size: 15,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              _dateText(context, draft.dates),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppText.small.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Gallery extends StatelessWidget {
  const _Gallery({
    required this.draft,
    this.pick,
    this.changed,
    this.picking = false,
  });
  final CastingDraft draft;
  final VoidCallback? pick, changed;
  final bool picking;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final count = draft.existing.length + draft.pending.length;
    return LayoutBuilder(
      builder: (context, box) {
        final n = (box.maxWidth / 90).floor().clamp(2, 5);
        final width = (box.maxWidth - (n - 1) * 10) / n;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (int i = 0; i < count; i++)
              SizedBox(
                width: width,
                height: width * 1.12,
                child: _tile(context, i),
              ),
            if (pick != null)
              SizedBox(
                width: width,
                height: width * 1.12,
                child: Material(
                  color: c.veil,
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: picking ? null : pick,
                    borderRadius: BorderRadius.circular(14),
                    child: Center(
                      child: picking
                          ? const CircularProgressIndicator()
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.add_rounded,
                                  size: 26,
                                  color: c.accent,
                                ),
                                const SizedBox(height: 4),
                                FittedBox(
                                  child: Text(
                                    ru ? 'Добавить' : 'Add',
                                    style: AppText.smallStrong.copyWith(
                                      color: c.accent,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _tile(BuildContext context, int index) {
    final c = context.studio;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final remote = index < draft.existing.length;
    final old = remote
        ? CastingReferenceMedia.fromJson(draft.existing[index])
        : null;
    final fresh = remote ? null : draft.pending[index - draft.existing.length];
    final kind = old?.kind ?? fresh!.kind;
    final name = old?.name ?? fresh!.name;
    final preview = old?.previewUrl ?? '';
    return Semantics(
      label: name,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: ColoredBox(
          color: c.veil,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (kind == CastingReferenceMediaKind.image)
                if (old != null)
                  _photo(old.url)
                else
                  Image.memory(
                    fresh!.bytes,
                    fit: BoxFit.cover,
                    cacheWidth: 400,
                    errorBuilder: (_, _, _) =>
                        Icon(Icons.broken_image_outlined, color: c.muted),
                  )
              else ...[
                if (preview.isNotEmpty) _photo(preview),
                Align(
                  alignment: Alignment.center,
                  child: Icon(
                    kind == CastingReferenceMediaKind.video
                        ? Icons.play_circle_outline
                        : Icons.insert_drive_file_outlined,
                    color: preview.isEmpty ? c.muted : Colors.white,
                    size: 28,
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.caption.copyWith(
                        color: preview.isEmpty ? c.ink : Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
              if (changed != null)
                Positioned(
                  top: 0,
                  right: 0,
                  child: IconButton(
                    tooltip: ru
                        ? 'Убрать референс ${index + 1}'
                        : 'Remove reference ${index + 1}',
                    onPressed: picking
                        ? null
                        : () {
                            if (remote) {
                              draft.existing.removeAt(index);
                            } else {
                              draft.pending.remove(fresh);
                            }
                            changed!();
                          },
                    icon: const CircleAvatar(
                      radius: 14,
                      backgroundColor: Colors.black54,
                      child: Icon(
                        Icons.close_rounded,
                        size: 17,
                        color: Colors.white,
                      ),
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

class _Schedule extends StatefulWidget {
  const _Schedule({required this.draft});
  final CastingDraft draft;
  @override
  State<_Schedule> createState() => _ScheduleState();
}

class _ScheduleState extends State<_Schedule> {
  late DateTime month = DateUtils.addMonthsToMonthDate(
    (widget.draft.dates.toList()..sort()).firstOrNull ?? DateTime.now(),
    0,
  );
  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final c = context.studio;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final l = MaterialLocalizations.of(context);
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final offset = month.weekday - 1;
    final labels = ru
        ? ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс']
        : ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<CastingProjectStage>(
          initialValue: d.stage,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: ru ? 'Этап проекта' : 'Project stage',
            filled: true,
            fillColor: c.dark ? c.veil : c.paper,
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(15),
              borderSide: BorderSide(color: c.line),
            ),
          ),
          items: [
            for (final s in CastingProjectStage.values)
              if (s != CastingProjectStage.intake || d.stage == s)
                DropdownMenuItem(
                  value: s,
                  child: Text(
                    castingProjectStageLabel(context, s),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
          ],
          onChanged: (s) {
            if (s != null) setState(() => d.stage = s);
          },
        ),
        if (d.stage != CastingProjectStage.acceptingApplications)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              ru
                  ? 'Новые отклики доступны только на этапе «Приём заявок».'
                  : 'New applications are only accepted at the Applications stage.',
              style: AppText.small.copyWith(color: c.accent),
            ),
          ),
        const SizedBox(height: 24),
        Text(
          ru ? 'Даты съёмки' : 'Shoot dates',
          style: AppText.bodyStrong.copyWith(color: c.ink),
        ),
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: c.card,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(5, 6, 5, 12),
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      tooltip: l.previousMonthTooltip,
                      icon: const Icon(Icons.chevron_left_rounded),
                      onPressed: () => setState(
                        () => month = DateUtils.addMonthsToMonthDate(month, -1),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        l.formatMonthYear(month),
                        textAlign: TextAlign.center,
                        style: AppText.bodyStrong.copyWith(color: c.ink),
                      ),
                    ),
                    IconButton(
                      tooltip: l.nextMonthTooltip,
                      icon: const Icon(Icons.chevron_right_rounded),
                      onPressed: () => setState(
                        () => month = DateUtils.addMonthsToMonthDate(month, 1),
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    for (final label in labels)
                      Expanded(
                        child: Center(
                          child: Text(
                            label,
                            style: AppText.caption.copyWith(color: c.muted),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                for (int row = 0; row * 7 < days + offset; row++)
                  Row(
                    children: [
                      for (int col = 0; col < 7; col++)
                        Expanded(
                          child: _cell(row * 7 + col + 1 - offset, days, l),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          _dateText(context, d.dates),
          style: AppText.small.copyWith(color: c.muted),
        ),
      ],
    );
  }

  Widget _cell(int day, int days, MaterialLocalizations l) {
    if (day < 1 || day > days) return const SizedBox.shrink();
    final c = context.studio;
    final date = DateTime(month.year, month.month, day);
    final selected = widget.draft.dates.contains(date);
    return Semantics(
      selected: selected,
      button: true,
      label: l.formatFullDate(date),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() {
          if (!widget.draft.dates.add(date)) widget.draft.dates.remove(date);
        }),
        child: Container(
          height: 43,
          margin: const EdgeInsets.all(1),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: selected ? c.accent : null,
          ),
          child: ExcludeSemantics(
            child: Text(
              '$day',
              style: AppText.smallStrong.copyWith(
                color: selected ? c.paper : c.ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
