part of 'moderation_admin_page.dart';

/// Keep each video paired with the preview from its own submission.
/// Cover selection mirrors the existing publish operation, across both groups.
class _ReviewMedia {
  final fresh = <_ModerationMediaItem>[];
  final current = <_ModerationMediaItem>[];

  _ReviewMedia(MyProfileState p) {
    final photos = _mergeUniqueMedia(p.photoUrls, p.pendingPhotoUrls);
    final proposed = p.pendingCoverPhotoUrl.trim();
    final cover = _coverPhotoFrom(
      proposed.isEmpty ? p.coverPhotoUrl : proposed,
      photos,
    );
    final existing = _mergeUniqueMedia([], p.photoUrls);
    final oldCover = _coverPhotoFrom(p.coverPhotoUrl, existing);
    final added = photos.where((url) => !existing.contains(url)).toList();
    // An existing image can be nominated as the new cover without a new upload.
    if (proposed.isNotEmpty &&
        proposed == cover &&
        existing.contains(cover) &&
        cover != oldCover) {
      added.insert(0, cover);
    }
    for (final url in _photosWithCoverFirst(added, cover)) {
      fresh.add(_ModerationMediaItem.photo(url, isCover: url == cover));
    }
    for (final url in _photosWithCoverFirst(existing, oldCover)) {
      current.add(_ModerationMediaItem.photo(url, isCover: url == cover));
    }
    final seen = <String>{};
    void videos(
      List<String> urls,
      List<String> thumbs,
      List<_ModerationMediaItem> target,
    ) {
      for (var i = 0; i < urls.length; i++) {
        final url = urls[i].trim();
        if (url.isEmpty || !seen.add(url)) continue;
        target.add(
          _ModerationMediaItem.video(
            videoUrl: url,
            previewUrl: i < thumbs.length ? thumbs[i].trim() : '',
          ),
        );
      }
    }

    videos(p.videoUrls, p.videoPreviewUrls, current);
    videos(p.pendingVideoUrls, p.pendingVideoPreviewUrls, fresh);
  }
}

class _ReviewImage extends StatelessWidget {
  const _ReviewImage({required this.item, this.thumbnail = false});
  final _ModerationMediaItem? item;
  final bool thumbnail;
  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final media = item;
    final url = media?.url.trim() ?? '';
    final video = media?.isVideo == true;
    final bg = c.dark ? c.paper : c.veil;
    return ColoredBox(
      color: bg,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (url.isNotEmpty)
            CachedNetworkImage(
              imageUrl: url,
              fit: BoxFit.cover,
              alignment: const Alignment(0, -.52),
              memCacheWidth: thumbnail ? 280 : 900,
              maxWidthDiskCache: thumbnail ? 280 : 1400,
              placeholder: (_, _) => ColoredBox(color: bg),
              errorWidget: (_, _, _) =>
                  Icon(Icons.broken_image_outlined, color: c.muted),
            )
          else if (!video)
            Icon(
              Icons.person_outline_rounded,
              color: c.muted,
              size: thumbnail ? 28 : 48,
            ),
          if (video)
            Center(
              child: Icon(
                Icons.play_circle_fill_rounded,
                color: url.isEmpty ? c.muted : Colors.white,
                size: thumbnail ? 26 : 52,
              ),
            ),
        ],
      ),
    );
  }
}

class _ReviewGallery extends StatefulWidget {
  const _ReviewGallery({required this.profile, required this.height});
  final MyProfileState profile;
  final double height;

  @override
  State<_ReviewGallery> createState() => _ReviewGalleryState();
}

class _ReviewGalleryState extends State<_ReviewGallery> {
  bool _existing = false;
  int _index = 0;
  @override
  void didUpdateWidget(_ReviewGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile != widget.profile) {
      _existing = false;
      _index = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final ru = _ru(context);
    final p = widget.profile;
    final groups = _ReviewMedia(p);
    final split = groups.fresh.isNotEmpty && groups.current.isNotEmpty;
    final items = _existing || groups.fresh.isEmpty
        ? groups.current
        : groups.fresh;
    if (items.isEmpty) {
      return Container(
        decoration: c.card,
        padding: const EdgeInsets.all(26),
        alignment: Alignment.center,
        child: Text(
          ru ? 'Нет фото и видео' : 'No photos or videos',
          style: AppText.small.copyWith(color: c.muted),
        ),
      );
    }
    final item = items[_index];
    final oldCover = _coverPhotoFrom(p.coverPhotoUrl, p.photoUrls);
    final nominated = groups.fresh.any(
      (f) => f.isCover && p.photoUrls.contains(f.url),
    );
    final newLabel = nominated
        ? (ru ? 'Изменения' : 'Changes')
        : groups.fresh.length == 1 && !groups.fresh.first.isVideo
        ? (ru ? 'Новое фото' : 'New photo')
        : (ru ? 'Новые медиа' : 'New media');
    final coverLabel = item.isCover
        ? item.url == oldCover
              ? (ru ? 'Обложка' : 'Cover')
              : (ru ? 'Новая обложка' : 'New cover')
        : !item.isVideo && item.url == oldCover
        ? (ru ? 'Сейчас на обложке' : 'Current cover')
        : null;
    void expand() => Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            _ModerationMediaViewerPage(media: items, initialIndex: _index),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(19),
          child: SizedBox(
            height: widget.height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _ReviewImage(item: item),
                Positioned(
                  right: 10,
                  top: 10,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: c.paper,
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Icon(
                        Icons.open_in_full_rounded,
                        size: 16,
                        color: c.ink,
                      ),
                    ),
                  ),
                ),
                if (coverLabel != null)
                  Positioned(
                    left: 10,
                    bottom: 10,
                    right: 10,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.paper,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: AdminDataBadge(
                          coverLabel,
                          Icons.star_outline_rounded,
                          c.ink,
                        ),
                      ),
                    ),
                  ),
                Material(
                  type: MaterialType.transparency,
                  child: Semantics(
                    button: true,
                    label: ru ? 'Открыть на весь экран' : 'Open full screen',
                    child: InkWell(onTap: expand),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (split) ...[
          const SizedBox(height: 10),
          _ReviewTabs(
            labels: [newLabel, ru ? 'Сейчас в анкете' : 'In profile'],
            index: _existing ? 1 : 0,
            onChanged: (i) => setState(() {
              _existing = i == 1;
              _index = 0;
            }),
          ),
        ],
        if (items.length > 1) ...[
          const SizedBox(height: 10),
          SizedBox(
            height: 62,
            child: ListView.separated(
              key: ValueKey(_existing),
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => Semantics(
                button: true,
                selected: _index == i,
                label:
                    '${items[i].isVideo ? (ru ? 'Видео' : 'Video') : (ru ? 'Фото' : 'Photo')} ${i + 1} / ${items.length}',
                child: Material(
                  shape: RoundedRectangleBorder(
                    side: BorderSide(
                      color: i == _index ? c.accent : c.line,
                      width: i == _index ? 2 : 1,
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => setState(() => _index = i),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: SizedBox(
                        width: 50,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: _ReviewImage(item: items[i], thumbnail: true),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
