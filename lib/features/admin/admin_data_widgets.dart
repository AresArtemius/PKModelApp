import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';

/// Results area of an admin data list. The toolbar above it stays mounted
/// while a request is pending or has failed, so the search field keeps its
/// focus and the keyboard, and a failure offers a retry instead of the
/// exception text. Search text and filters live in the page and are kept.
class AdminListResults extends StatelessWidget {
  const AdminListResults({
    super.key,
    required this.request,
    required this.errorTitle,
    required this.onRetry,
    required this.child,
  });

  final AsyncValue<Object?> request;
  final String errorTitle;
  final VoidCallback onRetry;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (request.isLoading && !request.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    if (request.hasError) {
      final ru = Localizations.localeOf(context).languageCode == 'ru';
      return StudioListMessage(
        icon: Icons.cloud_off_rounded,
        title: errorTitle,
        hint: '',
        actionLabel: ru ? 'Повторить' : 'Retry',
        onAction: onRetry,
      );
    }
    return child;
  }
}

String adminDateLabel(BuildContext context, String input) {
  final dates = MaterialLocalizations.of(context);
  return input
      .split(', ')
      .map((part) {
        if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(part)) return part;
        final date = DateTime.tryParse(part);
        if (date == null || !date.toIso8601String().startsWith(part)) {
          return part;
        }
        return dates.formatShortDate(date);
      })
      .join(', ');
}

/// The photo and title open the record. The footer only toggles its details.
class AdminDataCard extends StatefulWidget {
  const AdminDataCard({
    required super.key,
    required this.id,
    required this.title,
    required this.badge,
    required this.summary,
    required this.footer,
    required this.onOpen,
    required this.action,
    this.portrait,
    this.details,
  });

  final String id;
  final String title;
  final Widget badge;
  final List<String> summary;
  final List<String> footer;
  final String? details;
  final Widget? portrait;
  final VoidCallback onOpen;
  final Widget action;

  @override
  State<AdminDataCard> createState() => _AdminDataCardState();
}

class _AdminDataCardState extends State<AdminDataCard> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final summary = widget.summary
        .where((part) => part.trim().isNotEmpty)
        .join(' · ');
    final meta = AppText.small.copyWith(color: c.muted, height: 1.4);
    final stacked =
        MediaQuery.textScalerOf(context).scale(16) > 20 ||
        MediaQuery.sizeOf(context).width < 350;
    final status = Row(
      children: [
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: widget.badge),
        ),
        widget.action,
      ],
    );
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!stacked) status,
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Text(
            widget.title,
            style: AppText.bodyStrong.copyWith(
              color: c.ink,
              fontWeight: FontWeight.w700,
              height: 1.2,
              fontSize: 17,
              letterSpacing: -.3,
            ),
          ),
        ),
        if (summary.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 5, right: 6),
            child: Text(summary, style: meta),
          ),
      ],
    );
    final toggle = expanded
        ? (ru ? 'Свернуть' : 'Collapse')
        : (ru ? 'Подробнее' : 'Details');
    return Material(
      color: c.dark ? c.veil : c.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: widget.onOpen,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 5, 6, 12),
              child: Column(
                children: [
                  if (stacked) status,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.portrait != null)
                        Padding(
                          padding: EdgeInsets.only(
                            top: stacked ? 2 : 9,
                            right: 13,
                          ),
                          child: widget.portrait,
                        ),
                      Expanded(child: heading),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Divider(indent: 14, endIndent: 14, height: 1, color: c.line),
          Semantics(
            expanded: expanded,
            child: InkWell(
              onTap: () => setState(() => expanded = !expanded),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 6, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 9),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          alignment: WrapAlignment.spaceBetween,
                          children: [
                            for (final part in widget.footer)
                              if (part.trim().isNotEmpty)
                                Text(part, style: meta.copyWith(fontSize: 12)),
                          ],
                        ),
                      ),
                    ),
                    Tooltip(
                      message: toggle,
                      child: SizedBox.square(
                        dimension: 44,
                        child: Icon(
                          expanded
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          color: c.muted,
                          size: 20,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (expanded)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if ((widget.details ?? '').trim().isNotEmpty)
                    Text(widget.details!, style: meta),
                  SelectableText(
                    'ID: ${widget.id}',
                    style: meta.copyWith(fontSize: 12),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class AdminDataBadge extends StatelessWidget {
  const AdminDataBadge(this.label, this.icon, this.color, {super.key});
  final String label;
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: context.studio.dark ? .12 : .08),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            label,
            style: AppText.smallStrong.copyWith(
              fontSize: 12,
              height: 1.25,
              color: color,
            ),
          ),
        ),
      ],
    ),
  );
}

class AdminDataPortrait extends StatelessWidget {
  const AdminDataPortrait(
    this.url,
    this.initials, {
    super.key,
    this.table = false,
    this.avatar = false,
  });
  final String url;
  final String initials;
  final bool table;
  final bool avatar;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final small =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(16) > 20;
    final width = table
        ? (avatar ? 42.0 : 48.0)
        : small
        ? 52.0
        : 76.0;
    final fallback = ColoredBox(
      color: c.dark ? c.paper : c.veil,
      child: Center(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            initials,
            style: AppText.bodyStrong.copyWith(
              color: c.muted,
              fontSize: table ? 13 : 20,
            ),
          ),
        ),
      ),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(avatar && table ? 30 : 12),
      child: SizedBox(
        width: width,
        height: avatar && table ? width : width * 1.25,
        child: url.trim().isEmpty
            ? fallback
            : Image.network(
                url.trim(),
                excludeFromSemantics: true,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
      ),
    );
  }
}

class AdminDataActionsIcon extends StatelessWidget {
  const AdminDataActionsIcon({super.key});
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 44,
    child: Icon(Icons.more_horiz_rounded, color: context.studio.muted),
  );
}
