import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/storage_image_variant.dart';
import '../../ui/brand/studio_theme.dart';
import '../catalog/profile_media_viewer.dart';
import 'feed_models.dart';

extension on FeedMedia {
  String get cover => thumbnailUrl.isNotEmpty || isVideo ? thumbnailUrl : url;
}

/// The feed, saved tab, shared post and author page use the same album.
/// Only the attachments already returned for this post are passed to the viewer.
class FeedAlbum extends StatelessWidget {
  const FeedAlbum({super.key, required this.media, required this.author});
  final List<FeedMedia> media;
  final String author;

  void _open(BuildContext context, int index) {
    final items = [
      for (final m in media)
        (url: m.url, preview: m.cover, video: m.isVideo, reel: false),
    ];
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            StudioMediaGallery(name: author, items: items, initialIndex: index),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (media.isEmpty) return const SizedBox.shrink();
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    const gap = 3.0;
    Widget tile(int i) {
      final item = media[i];
      final label = item.isVideo
          ? (ru ? 'Видео' : 'Video')
          : (ru ? 'Фото' : 'Photo');
      final extra = i == 2 ? media.length - 3 : 0;
      return Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            label: '$label ${i + 1} ${ru ? 'из' : 'of'} ${media.length}',
            button: true,
            child: InkWell(
              key: ValueKey('feed-photo-$i'),
              onTap: () => _open(context, i),
              child: _Preview(item: item, single: media.length == 1),
            ),
          ),
          if (extra > 0)
            Positioned(
              bottom: 0,
              right: 0,
              child: Semantics(
                button: true,
                label: ru ? 'Показать ещё: $extra' : 'Show $extra more',
                child: InkWell(
                  key: const ValueKey('feed-album-more'),
                  onTap: () => _open(context, 3),
                  child: Container(
                    constraints: const BoxConstraints(
                      minHeight: 48,
                      minWidth: 48,
                    ),
                    padding: const EdgeInsets.all(7),
                    alignment: Alignment.center,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        color: Colors.black.withValues(alpha: .72),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        child: Text(
                          '+$extra',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          final first = media.first;
          if (media.length == 1) {
            final ratio = first.isVideo && first.width == null
                ? 16 / 9
                : first.aspectRatio.clamp(.6, 2.1);
            return SizedBox(height: w / ratio, child: tile(0));
          }
          if (media.length == 2) {
            return SizedBox(
              height: (w - gap) / 2 * 1.25,
              child: Row(
                children: [
                  Expanded(child: tile(0)),
                  const SizedBox(width: gap),
                  Expanded(child: tile(1)),
                ],
              ),
            );
          }
          // Three 4:5 frames with a single outer radius, no unused grid cell.
          final h = ((w - gap) * 1.25 + gap / 2) / 1.5;
          return SizedBox(
            height: h,
            child: Row(
              children: [
                Expanded(child: tile(0)),
                const SizedBox(width: gap),
                SizedBox(
                  width: (h - gap) * .4,
                  child: Column(
                    children: [
                      Expanded(child: tile(1)),
                      const SizedBox(height: gap),
                      Expanded(child: tile(2)),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({required this.item, required this.single});
  final FeedMedia item;
  final bool single;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final src = item.cover;
    return ColoredBox(
      color: c.veil,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (src.isNotEmpty)
            LayoutBuilder(
              builder: (context, box) {
                final width =
                    (box.maxWidth * MediaQuery.devicePixelRatioOf(context))
                        .round()
                        .clamp(200, 1200);
                final variant = storageImageVariant(src, width: width);
                final fit = single ? BoxFit.contain : BoxFit.cover;
                Widget broken() =>
                    Icon(Icons.broken_image_outlined, color: c.muted);
                return CachedNetworkImage(
                  imageUrl: variant,
                  fit: fit,
                  errorWidget: (_, _, _) => variant == src
                      ? broken()
                      : CachedNetworkImage(
                          imageUrl: src,
                          fit: fit,
                          errorWidget: (_, _, _) => broken(),
                        ),
                );
              },
            ),
          if (item.isVideo)
            const Center(
              child: CircleAvatar(
                radius: 20,
                backgroundColor: Colors.black54,
                child: Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 28,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
