import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../ui/brand/studio_theme.dart';
import 'model_data.dart';
import 'profile_video_player.dart';

typedef PortfolioClip = ({String url, String preview, bool reel});

/// A snapshot of exactly the media visible on the originating profile.
/// No additional profile query, tracking event or URL parameter is needed.
class ProfilePortfolio {
  const ProfilePortfolio._(
    this.name,
    this.photos,
    this.videos,
    this.selectedVideo,
  );

  final String name;
  final List<String> photos;
  final List<PortfolioClip> videos;
  final int? selectedVideo;

  factory ProfilePortfolio.fromModel(ModelVm model, {String? selectedVideo}) {
    final clips = <String, PortfolioClip>{};
    final reel = model.showreelUrl.trim();
    if (reel.isNotEmpty) {
      clips[reel] = (url: reel, preview: model.showreelPreviewUrl, reel: true);
    }
    // A compacted array of previews can point at the wrong person or clip.
    // Prefer a play icon over a guessed match (see PRF-03).
    final aligned = model.videoPreviewUrls.length == model.videoUrls.length;
    for (final (i, url) in model.videoUrls.indexed) {
      final existing = clips[url];
      if (existing != null && existing.preview.isNotEmpty) continue;
      clips[url] = (
        url: url,
        preview: aligned ? model.videoPreviewUrls[i] : '',
        reel: url == reel,
      );
    }
    final videos = List<PortfolioClip>.unmodifiable(clips.values);
    final index = videos.indexWhere((v) => v.url == selectedVideo?.trim());
    return ProfilePortfolio._(
      model.fullName.trim(),
      List.unmodifiable(model.displayPhotoUrls),
      videos,
      index < 0 ? null : index,
    );
  }

  // Browser history must not persist signed URLs, the name or moderation
  // previews. A restored route without its in-memory extra opens the profile.
  Object? toJson() => null;
}

typedef GalleryItem = ({String url, String preview, bool video, bool reel});

class ProfileMediaViewer extends StatelessWidget {
  const ProfileMediaViewer({
    super.key,
    required this.portfolio,
    this.initialIndex = 0,
  });
  final ProfilePortfolio portfolio;
  final int initialIndex;

  @override
  Widget build(BuildContext context) => StudioMediaGallery(
    name: portfolio.name,
    initialIndex: initialIndex,
    profilePhotoCount: portfolio.photos.length,
    selectedVideo: portfolio.selectedVideo,
    items: [
      for (final url in portfolio.photos)
        (url: url, preview: url, video: false, reel: false),
      for (final v in portfolio.videos)
        (url: v.url, preview: v.preview, video: true, reel: v.reel),
    ],
  );
}

/// On a profile photos and clips have separate counters. In a post both
/// the swipe order and the counter follow the original attachment positions.
class StudioMediaGallery extends StatefulWidget {
  const StudioMediaGallery({
    super.key,
    required this.name,
    required this.items,
    required this.initialIndex,
    this.profilePhotoCount,
    this.selectedVideo,
  });
  final String name;
  final List<GalleryItem> items;
  final int initialIndex;
  final int? profilePhotoCount;
  final int? selectedVideo;

  @override
  State<StudioMediaGallery> createState() => _GalleryState();
}

class _GalleryState extends State<StudioMediaGallery> {
  int get photos => widget.profilePhotoCount ?? 0;
  int get count => widget.items.length;
  bool get isClip => widget.items[current].video;
  int photo = 0;
  int clip = 0;
  late int current;
  late final PageController pages;
  bool clean = false;
  bool muted = false;

  @override
  void initState() {
    super.initState();
    photo = photos == 0 ? 0 : widget.initialIndex.clamp(0, photos - 1);
    clip = widget.selectedVideo ?? 0;
    current = widget.profilePhotoCount == null
        ? (count == 0 ? 0 : widget.initialIndex.clamp(0, count - 1))
        : widget.selectedVideo != null || photos == 0
        ? photos + clip
        : photo;
    pages = PageController(initialPage: current, keepPage: false);
  }

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  void select(int i) {
    if (i < 0 || i >= count || i == current) return;
    pages.jumpToPage(i);
  }

  void changed(int i) {
    setState(() {
      current = i;
      if (widget.profilePhotoCount == null) return;
      if (isClip) {
        clip = i - photos;
      } else {
        photo = i;
      }
    });
  }

  void toggle() => setState(() => clean = !clean);

  KeyEventResult key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
    } else if (e.logicalKey == LogicalKeyboardKey.arrowLeft) {
      select(current - 1);
    } else if (e.logicalKey == LogicalKeyboardKey.arrowRight) {
      select(current + 1);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    if (count == 0) return Scaffold(appBar: AppBar());
    String number(bool video, int i, int total) {
      final label = video ? (ru ? 'Видео' : 'Video') : (ru ? 'Фото' : 'Photo');
      return '$label ${i + 1} ${ru ? 'из' : 'of'} $total';
    }

    String caption(int i) {
      if (widget.profilePhotoCount == null) {
        return number(widget.items[i].video, i, count);
      }
      if (i < photos) return number(false, i, photos);
      final v = i - photos;
      final label = number(true, v, count - photos);
      if (!widget.items[i].reel) return label;
      return ru ? 'Шоурил' : 'Showreel';
    }

    final switchLabel = isClip
        ? (ru ? 'К фотографиям' : 'Show photos')
        : (ru ? 'Смотреть видео' : 'Show videos');
    final controlsLabel = clean
        ? (ru ? 'Показать управление' : 'Show controls')
        : (ru ? 'Скрыть управление' : 'Hide controls');
    final compact = MediaQuery.sizeOf(context).height < 460;
    final header = Padding(
      padding: EdgeInsets.symmetric(horizontal: 14, vertical: compact ? 2 : 10),
      child: Row(
        children: [
          IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            style: IconButton.styleFrom(
              backgroundColor: c.veil,
              foregroundColor: c.ink,
            ),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close, size: 21),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.name.isNotEmpty)
                  Text(
                    widget.name,
                    maxLines: compact ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.ink,
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                      letterSpacing: -.35,
                    ),
                  ),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    caption(current),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: widget.name.isEmpty ? c.ink : c.muted,
                      fontSize: widget.name.isEmpty ? 16 : 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (photos > 0 && count > photos)
            IconButton(
              tooltip: switchLabel,
              style: IconButton.styleFrom(
                backgroundColor: c.veil,
                foregroundColor: c.ink,
              ),
              onPressed: () => select(isClip ? photo : photos + clip),
              icon: Icon(
                isClip ? Icons.photo_library_outlined : Icons.videocam_outlined,
              ),
            ),
        ],
      ),
    );

    return Focus(
      autofocus: true,
      onKeyEvent: key,
      child: Scaffold(
        backgroundColor: clean ? Colors.black : c.canvas,
        body: SafeArea(
          child: Theme(
            data: clean ? StudioPalette.darkTheme : Theme.of(context),
            child: Column(
              children: [
                if (!clean)
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1100),
                      child: header,
                    ),
                  ),
                Expanded(
                  key: const ValueKey('viewer'),
                  child: PageView.builder(
                    controller: pages,
                    itemCount: count,
                    onPageChanged: changed,
                    itemBuilder: (context, i) {
                      final item = widget.items[i];
                      if (item.video && i != current) {
                        return const SizedBox.shrink();
                      }
                      final content = !item.video
                          ? _Photo(url: item.url)
                          : ProfileVideoPlayer(
                              url: item.url,
                              clean: clean,
                              muted: muted,
                              onMuteChanged: (value) =>
                                  setState(() => muted = value),
                            );
                      return Semantics(
                        label: controlsLabel,
                        button: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: toggle,
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: clean ? 0 : 8,
                            ),
                            child: content,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (!clean && count > 1)
                  _Filmstrip(
                    items: widget.items,
                    index: current,
                    select: select,
                    caption: caption,
                    compact: compact,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Filmstrip extends StatefulWidget {
  const _Filmstrip({
    required this.items,
    required this.index,
    required this.select,
    required this.caption,
    required this.compact,
  });
  final List<GalleryItem> items;
  final int index;
  final ValueChanged<int> select;
  final String Function(int index) caption;
  final bool compact;

  @override
  State<_Filmstrip> createState() => _FilmstripState();
}

class _FilmstripState extends State<_Filmstrip> {
  final scroll = ScrollController(keepScrollOffset: false);
  double get extent => widget.compact ? 54 : 62;
  int get count => widget.items.length;

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  void center() {
    if (!mounted || !scroll.hasClients) return;
    final p = scroll.position;
    final target = ((widget.index + .5) * extent - p.viewportDimension / 2)
        .clamp(0.0, p.maxScrollExtent);
    if (p.pixels != target) scroll.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final h = widget.compact ? 48.0 : 66.0;
    final w = extent - 10;
    WidgetsBinding.instance.addPostFrameCallback((_) => center());
    return Padding(
      padding: EdgeInsets.symmetric(
        vertical: widget.compact ? 0 : 8,
        horizontal: 6,
      ),
      child: SizedBox(
        width: extent * count,
        height: h + 10,
        child: ListView.builder(
          controller: scroll,
          scrollDirection: Axis.horizontal,
          itemCount: count,
          itemExtent: extent,
          itemBuilder: (context, i) {
            final selected = i == widget.index;
            final video = widget.items[i].video;
            final preview = widget.items[i].preview;
            final radius = BorderRadius.circular(9);
            return Semantics(
              selected: selected,
              button: true,
              label: widget.caption(i),
              child: InkWell(
                key: ValueKey('media-item-$i'),
                borderRadius: radius,
                onTap: () => widget.select(i),
                child: Center(
                  child: Container(
                    width: w + 8,
                    height: h + 8,
                    padding: const EdgeInsets.all(4),
                    foregroundDecoration: selected
                        ? BoxDecoration(
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(width: 2, color: c.accent),
                          )
                        : null,
                    child: ClipRRect(
                      borderRadius: radius,
                      child: ColoredBox(
                        color: c.veil,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (preview.isNotEmpty)
                              CachedNetworkImage(
                                imageUrl: preview,
                                memCacheWidth: 180,
                                maxWidthDiskCache: 180,
                                fit: BoxFit.cover,
                                errorWidget: (_, _, _) => video
                                    ? const SizedBox.shrink()
                                    : Icon(
                                        Icons.broken_image_outlined,
                                        color: c.muted,
                                        size: 18,
                                      ),
                              ),
                            if (video)
                              const ColoredBox(
                                color: Color(0x88000000),
                                child: Icon(
                                  Icons.play_arrow_rounded,
                                  color: Colors.white,
                                  size: 26,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Photo extends StatefulWidget {
  const _Photo({required this.url});
  final String url;
  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  int attempt = 0;
  @override
  Widget build(BuildContext context) => Center(
    child: InteractiveViewer(
      maxScale: 4,
      child: CachedNetworkImage(
        key: ValueKey(attempt),
        imageUrl: widget.url,
        fit: BoxFit.contain,
        placeholder: (_, _) => Center(
          child: CircularProgressIndicator(color: context.studio.accent),
        ),
        errorWidget: (_, _, _) => MediaLoadFailure(
          video: false,
          retry: () => setState(() => attempt++),
        ),
      ),
    ),
  );
}
