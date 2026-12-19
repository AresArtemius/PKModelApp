import 'package:flutter/material.dart';

import '../../core/storage_image_variant.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';

String deskCount(
  int n,
  bool ru,
  String singular,
  String plural,
  String one,
  String few,
  String many,
) {
  if (!ru) return '$n ${n == 1 ? singular : plural}';
  final form = n % 100 >= 11 && n % 100 <= 14
      ? many
      : switch (n % 10) {
          1 => one,
          2 || 3 || 4 => few,
          _ => many,
        };
  return '$n $form';
}

String candidateMeta(int age, int height, bool ru) => [
  if (age > 0) deskCount(age, ru, 'y.o.', 'y.o.', 'год', 'года', 'лет'),
  if (height > 0) '$height ${ru ? 'см' : 'cm'}',
].join(' · ');

class SelectionTabs extends StatelessWidget {
  const SelectionTabs({
    super.key,
    required this.options,
    required this.active,
    required this.onSelect,
  });
  final List<(String, int)> options;
  final int active;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: c.veil,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Row(
          children: [
            for (final (i, option) in options.indexed)
              Expanded(
                flex: i == 0 ? 7 : 11,
                child: Semantics(
                  selected: active == i,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: active == i ? c.ink : c.muted,
                      backgroundColor: active == i
                          ? c.paper
                          : Colors.transparent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      minimumSize: const Size(0, 44),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 3,
                        vertical: 6,
                      ),
                      textStyle: AppText.smallStrong.copyWith(fontSize: 13),
                    ),
                    onPressed: onSelect == null ? null : () => onSelect!(i),
                    child: Text.rich(
                      TextSpan(
                        text: option.$1,
                        children: [
                          TextSpan(
                            text: '  ${option.$2}',
                            style: TextStyle(color: c.accent),
                          ),
                        ],
                      ),
                      textAlign: TextAlign.center,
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

class SelectionCard extends StatelessWidget {
  const SelectionCard({
    super.key,
    required this.child,
    this.selected = false,
    this.onTap,
  });
  final Widget child;
  final bool selected;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Material(
      color: selected ? c.highlight : (c.dark ? c.veil : c.paper),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: selected ? c.accent : c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null ? child : InkWell(onTap: onTap, child: child),
    );
  }
}

class CandidateCard extends StatefulWidget {
  const CandidateCard({
    super.key,
    required this.name,
    required this.meta,
    required this.status,
    required this.tone,
    required this.details,
    required this.onOpen,
    required this.photo,
    required this.focalX,
    required this.focalY,
    this.trailing,
    this.checked,
    this.onCheck,
    this.initiallyExpanded = false,
    this.hasNotes = false,
  });
  final String name, meta, status, photo;
  final double focalX, focalY;
  final Color tone;
  final Widget details;
  final VoidCallback? onOpen;
  final Widget? trailing;
  final bool? checked;
  final ValueChanged<bool>? onCheck;
  final bool initiallyExpanded, hasNotes;
  @override
  State<CandidateCard> createState() => _CandidateCardState();
}

class _CandidateCardState extends State<CandidateCard> {
  late bool expanded = widget.initiallyExpanded;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final initials = widget.name
        .trim()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .take(2)
        .map((s) => s.characters.first)
        .join()
        .toUpperCase();
    final fallback = Center(
      child: Text(
        initials,
        style: AppText.smallStrong.copyWith(color: c.accent),
      ),
    );
    final avatar = ClipOval(
      child: SizedBox.square(
        dimension: 44,
        child: ColoredBox(
          color: c.dark ? c.paper : c.highlight,
          child: widget.photo.isEmpty
              ? fallback
              : FocalImage(
                  url: storageImageVariant(widget.photo, width: 240),
                  focalX: widget.focalX,
                  focalY: widget.focalY,
                  memCacheWidth: 240,
                  placeholderColor: c.veil,
                  errorChild: fallback,
                ),
        ),
      ),
    );
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.name,
          style: AppText.smallStrong.copyWith(
            fontSize: 17,
            letterSpacing: -.35,
            color: c.ink,
          ),
        ),
        if (widget.meta.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              widget.meta,
              style: AppText.small.copyWith(color: c.muted),
            ),
          ),
      ],
    );
    return SelectionCard(
      selected: widget.checked == true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            expanded: expanded,
            child: InkWell(
              onTap: () => setState(() => expanded = !expanded),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 10, 10),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final stacked =
                        box.maxWidth < 270 ||
                        MediaQuery.textScalerOf(context).scale(14) > 18;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            avatar,
                            const SizedBox(width: 11),
                            if (!stacked)
                              Expanded(child: identity)
                            else
                              const Spacer(),
                            if (widget.checked != null)
                              Checkbox(
                                value: widget.checked,
                                onChanged: widget.onCheck == null
                                    ? null
                                    : (v) => widget.onCheck!(v == true),
                                activeColor: c.accent,
                                checkColor: c.paper,
                              ),
                            if (widget.trailing != null) widget.trailing!,
                          ],
                        ),
                        if (stacked)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: identity,
                          ),
                        const SizedBox(height: 10),
                        Padding(
                          padding: EdgeInsets.only(left: stacked ? 0 : 55),
                          child: Row(
                            children: [
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: widget.tone.withValues(alpha: .10),
                                      borderRadius: BorderRadius.circular(13),
                                    ),
                                    child: Text(
                                      widget.status,
                                      style: AppText.smallStrong.copyWith(
                                        fontSize: 13,
                                        color: widget.tone,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              if (!expanded && widget.hasNotes)
                                Padding(
                                  padding: const EdgeInsets.only(left: 8),
                                  child: Icon(
                                    Icons.notes_rounded,
                                    color: c.muted,
                                    size: 18,
                                    semanticLabel: ru
                                        ? 'Есть заметки'
                                        : 'Has notes',
                                  ),
                                ),
                              const SizedBox(width: 8),
                              Icon(
                                expanded
                                    ? Icons.expand_less_rounded
                                    : Icons.expand_more_rounded,
                                color: c.muted,
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Divider(color: c.line, height: 20),
                  DefaultTextStyle(
                    style: AppText.small.copyWith(color: c.ink, height: 1.45),
                    child: widget.details,
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: c.accent,
                        padding: EdgeInsets.zero,
                        textStyle: AppText.smallStrong,
                      ),
                      onPressed: widget.onOpen,
                      child: Text(ru ? 'Открыть анкету →' : 'Open profile →'),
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

class SelectionNote extends StatelessWidget {
  const SelectionNote({super.key, required this.heading, required this.note});
  final String heading, note;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(top: 10),
      decoration: BoxDecoration(
        color: c.dark ? c.paper : c.veil,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            heading,
            style: AppText.smallStrong.copyWith(color: c.muted, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(note, style: AppText.small.copyWith(color: c.ink, height: 1.45)),
        ],
      ),
    );
  }
}

class SelectionHeading extends StatelessWidget {
  const SelectionHeading({
    super.key,
    required this.title,
    required this.summary,
  });
  final String title, summary;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppText.h1.copyWith(
              fontSize: MediaQuery.sizeOf(context).width < 360 ? 23 : 30,
              letterSpacing: -.9,
              color: c.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(summary, style: AppText.small.copyWith(color: c.muted)),
        ],
      ),
    );
  }
}
