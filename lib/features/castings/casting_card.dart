import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../ui/brand/brand_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../../gen_l10n/app_localizations.dart';

import 'casting_model.dart';
import 'casting_project_stage.dart';
import 'casting_reference_media.dart';

class CastingCard extends StatelessWidget {
  const CastingCard({
    super.key,
    required this.casting,
    required this.panel,
    this.onDeleteTap,
  });

  final CastingModel casting;
  final Widget panel;
  final void Function(String castingId)? onDeleteTap;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final dates = casting.datesText;

    return Container(
      padding: kCastingCardPad,
      decoration: castingCardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 1,
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.white.withValues(alpha: 0.0),
                  Colors.white.withValues(alpha: 0.92),
                  Colors.white.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  casting.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: kCastingTitleStyle,
                ),
              ),
              const SizedBox(width: 12),
              if (onDeleteTap != null) ...[
                SizedBox(
                  width: 42,
                  height: kCastingRespondButtonH,
                  child: IconButton(
                    tooltip: t.deleteUpper,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.delete_outline_rounded),
                    color: BrandTheme.redTop,
                    onPressed: () => onDeleteTap!(casting.id),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 10),
          _CastingStagePill(stage: casting.projectStage),
          if (casting.referenceMedia.isNotEmpty) ...[
            const SizedBox(height: 8),
            _CastingReferencePreviewStrip(items: casting.referenceMedia),
          ],
          if (casting.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(casting.description, style: kCastingBodyStyle),
          ],
          if (casting.rights.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(casting.rights, style: kCastingBodyStyle),
          ],
          if (casting.fee.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(casting.fee, style: kCastingBodyStyle),
          ],
          if (dates.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(dates, style: kCastingBodyStyle),
          ],
          const SizedBox(height: 12),
          panel,
        ],
      ),
    );
  }
}

class _CastingReferencePreviewStrip extends StatelessWidget {
  const _CastingReferencePreviewStrip({required this.items});

  final List<CastingReferenceMedia> items;

  @override
  Widget build(BuildContext context) {
    final isRu = Localizations.localeOf(context).languageCode == 'ru';
    final visible = items.take(4).toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          isRu ? 'РЕФЕРЕНСЫ' : 'REFERENCES',
          style: BrandTheme.pillText.copyWith(
            color: kTextMuted,
            fontSize: 10,
            letterSpacing: 0.9,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          height: 104,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: visible.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) => _CastingReferencePreviewTile(
              item: visible[index],
              overflowCount: index == visible.length - 1
                  ? items.length - visible.length
                  : 0,
              onTap: () => showDialog<void>(
                context: context,
                barrierColor: Colors.black.withValues(alpha: 0.58),
                builder: (_) => _CastingReferencePreviewDialog(
                  items: items,
                  initialIndex: index,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _CastingReferencePreviewTile extends StatelessWidget {
  const _CastingReferencePreviewTile({
    required this.item,
    required this.overflowCount,
    required this.onTap,
  });

  final CastingReferenceMedia item;
  final int overflowCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final mediaUrl = item.kind == CastingReferenceMediaKind.image
        ? item.url
        : item.previewUrl;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: 104,
        height: 104,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.78),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.black.withValues(alpha: 0.06)),
          boxShadow: BrandTheme.basePillShadow(isDark: false),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (mediaUrl.trim().isNotEmpty)
              CachedNetworkImage(
                imageUrl: mediaUrl,
                fit: BoxFit.cover,
                memCacheWidth: 280,
                maxWidthDiskCache: 560,
                placeholder: (_, _) =>
                    const ColoredBox(color: Color(0x12000000)),
                errorWidget: (_, _, _) => _ReferenceIcon(kind: item.kind),
              )
            else
              _ReferenceIcon(kind: item.kind),
            if (item.kind != CastingReferenceMediaKind.image)
              Positioned(
                left: 8,
                bottom: 8,
                child: Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.62),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Icon(
                    item.kind == CastingReferenceMediaKind.video
                        ? Icons.play_arrow_rounded
                        : Icons.insert_drive_file_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                ),
              ),
            Positioned(
              right: 7,
              top: 7,
              child: Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.46),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Icon(
                  Icons.open_in_full_rounded,
                  color: Colors.white,
                  size: 15,
                ),
              ),
            ),
            if (overflowCount > 0)
              Container(
                color: Colors.black.withValues(alpha: 0.48),
                alignment: Alignment.center,
                child: Text(
                  '+$overflowCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CastingReferencePreviewDialog extends StatefulWidget {
  const _CastingReferencePreviewDialog({
    required this.items,
    required this.initialIndex,
  });

  final List<CastingReferenceMedia> items;
  final int initialIndex;

  @override
  State<_CastingReferencePreviewDialog> createState() =>
      _CastingReferencePreviewDialogState();
}

class _CastingReferencePreviewDialogState
    extends State<_CastingReferencePreviewDialog> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isRu = Localizations.localeOf(context).languageCode == 'ru';
    final size = MediaQuery.sizeOf(context);
    final item = widget.items[_index];
    final title = item.name.trim().isNotEmpty
        ? item.name.trim()
        : castingReferenceMediaKindLabel(item.kind, isRu: isRu);

    return Dialog.fullscreen(
      backgroundColor: Colors.transparent,
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.86)),
            ),
          ),
          Center(
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(18, 64, 18, 34),
                  child: PageView.builder(
                    controller: _controller,
                    itemCount: widget.items.length,
                    onPageChanged: (value) => setState(() => _index = value),
                    itemBuilder: (context, index) =>
                        _ReferenceLargePreview(item: widget.items[index]),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 18,
            left: 18,
            right: 18,
            child: SafeArea(
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: BrandTheme.pillText.copyWith(
                        color: Colors.white,
                        fontSize: 13,
                        letterSpacing: 0.8,
                      ),
                    ),
                  ),
                  IconButton.filled(
                    tooltip: isRu ? 'Закрыть' : 'Close',
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.92),
                      foregroundColor: kTextDark,
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
          ),
          if (widget.items.length > 1)
            Positioned(
              bottom: 18,
              left: 18,
              right: 18,
              child: SafeArea(
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.42),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${_index + 1}/${widget.items.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ReferenceLargePreview extends StatelessWidget {
  const _ReferenceLargePreview({required this.item});

  final CastingReferenceMedia item;

  @override
  Widget build(BuildContext context) {
    final isImage = item.kind == CastingReferenceMediaKind.image;
    final mediaUrl = isImage ? item.url.trim() : item.previewUrl.trim();
    if (mediaUrl.isEmpty) {
      return _ReferenceFilePreview(item: item);
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: ColoredBox(
        color: Colors.transparent,
        child: InteractiveViewer(
          minScale: 1,
          maxScale: 4,
          child: Center(
            child: CachedNetworkImage(
              imageUrl: mediaUrl,
              fit: BoxFit.contain,
              placeholder: (_, _) => const ColoredBox(color: Color(0x10000000)),
              errorWidget: (_, _, _) => _ReferenceFilePreview(item: item),
            ),
          ),
        ),
      ),
    );
  }
}

class _ReferenceFilePreview extends StatelessWidget {
  const _ReferenceFilePreview({required this.item});

  final CastingReferenceMedia item;

  @override
  Widget build(BuildContext context) {
    final isRu = Localizations.localeOf(context).languageCode == 'ru';
    return Container(
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kBorderColor),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ReferenceIcon(kind: item.kind),
          const SizedBox(height: 12),
          Text(
            item.name.trim().isEmpty
                ? castingReferenceMediaKindLabel(item.kind, isRu: isRu)
                : item.name.trim(),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: kTextDark,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReferenceIcon extends StatelessWidget {
  const _ReferenceIcon({required this.kind});

  final CastingReferenceMediaKind kind;

  @override
  Widget build(BuildContext context) {
    final icon = switch (kind) {
      CastingReferenceMediaKind.image => Icons.image_rounded,
      CastingReferenceMediaKind.video => Icons.videocam_rounded,
      CastingReferenceMediaKind.file => Icons.insert_drive_file_rounded,
    };
    return Container(
      color: const Color(0x10000000),
      alignment: Alignment.center,
      child: Icon(icon, color: BrandTheme.redTop, size: 28),
    );
  }
}

class _CastingStagePill extends StatelessWidget {
  const _CastingStagePill({required this.stage});

  final CastingProjectStage stage;

  @override
  Widget build(BuildContext context) {
    final color = castingProjectStageColor(stage);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(castingProjectStageIcon(stage), size: 15, color: color),
          const SizedBox(width: 6),
          Text(
            castingProjectStageLabel(context, stage).toUpperCase(),
            style: BrandTheme.pillText.copyWith(
              color: color,
              fontSize: 11,
              letterSpacing: 0.75,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
