import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/account_profile_service.dart';
import '../../core/analytics_goals.dart';
import '../../core/content_safety_filter.dart';
import '../../core/storage_image_variant.dart';
import '../../core/supabase_provider.dart';
import '../../ui/brand/ui_constants.dart';
import '../../ui/brand/studio_theme.dart';
import '../profile/profile_media_storage.dart';
import '../profile/profile_media_upload_queue.dart' show kProfileMediaBucket;
import '../profile/profile_media_web_native_picker_stub.dart'
    if (dart.library.html) '../profile/profile_media_web_native_picker_web.dart';
import 'feed_service.dart';

/// The editor stays off the timeline until the user taps +.
Future<void> showPostComposer(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      enableDrag: false,
      isDismissible: false,
      backgroundColor: context.studio.paper,
      builder: (sheet) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            child: PostComposer(onPublished: () => Navigator.of(sheet).pop()),
          ),
        ),
      ),
    );

class PostComposer extends ConsumerStatefulWidget {
  const PostComposer({super.key, this.onPublished});

  final VoidCallback? onPublished;

  static const maxPhotos = 10;
  static const maxLength = 4000;

  @override
  ConsumerState<PostComposer> createState() => _PostComposerState();
}

class _PickedPhoto {
  _PickedPhoto({required this.file, required this.bytes});

  final XFile file;
  final Uint8List bytes;
}

class _PostComposerState extends ConsumerState<PostComposer> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _picker = ImagePicker();

  final List<_PickedPhoto> _photos = [];

  /// Step 56: one video per post, uploaded through the profile storage
  /// (preview frame is made there).
  XFile? _video;
  String _visibility = 'public';
  bool _busy = false;
  double _progress = 0;
  String? _error;

  Future<void> _close() async {
    if (_busy) return;
    if (_text.text.trim().isNotEmpty || _photos.isNotEmpty || _video != null) {
      final ru = _ru;
      final discard = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(ru ? 'Удалить черновик?' : 'Discard draft?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(ru ? 'Продолжить' : 'Keep editing'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(ru ? 'Удалить' : 'Discard'),
            ),
          ],
        ),
      );
      if (discard != true || !mounted) return;
    }
    Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool get _canPublish =>
      !_busy &&
      (_text.text.trim().isNotEmpty || _photos.isNotEmpty || _video != null);

  static const _maxVideoBytes = 200 * 1024 * 1024;

  bool _isVideoFile(XFile file) {
    final mime = file.mimeType?.toLowerCase() ?? '';
    if (mime.startsWith('video/')) return true;
    final name = file.name.toLowerCase();
    return name.endsWith('.mp4') ||
        name.endsWith('.mov') ||
        name.endsWith('.m4v') ||
        name.endsWith('.webm');
  }

  Future<void> _pickVideo() async {
    if (_busy) return;
    setState(() => _error = null);
    try {
      List<XFile> picked;
      if (kIsWeb && ProfileMediaWebNativePicker.isSupported) {
        picked = await ProfileMediaWebNativePicker.pickVideos();
      } else {
        final source = kIsWeb
            ? ImageSource.gallery
            : await _askSource(video: true);
        if (source == null) return;
        final v = await _picker.pickVideo(
          source: source,
          maxDuration: const Duration(minutes: 3),
        );
        picked = [if (v != null) v];
      }
      final file = picked.where(_isVideoFile).firstOrNull;
      if (file == null || !mounted) return;
      final size = await file.length();
      if (!mounted) return;
      if (size > _maxVideoBytes) {
        setState(
          () => _error = _ru
              ? 'Видео больше 200 МБ — сожмите его перед загрузкой'
              : 'The video is over 200 MB — compress it first',
        );
        return;
      }
      setState(() {
        _video = file;
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () => _error = _ru
            ? 'Не удалось выбрать видео'
            : 'Could not pick a video',
      );
    }
  }

  Future<void> _pickPhotos() async {
    if (_busy) return;
    setState(() => _error = null);
    try {
      List<XFile> list;
      if (kIsWeb) {
        list = ProfileMediaWebNativePicker.isSupported
            ? await ProfileMediaWebNativePicker.pickPhotos()
            : await _picker.pickMultiImage(imageQuality: 85, maxWidth: 1800);
      } else {
        // Step 58 (phone): camera or gallery.
        final source = await _askSource(video: false);
        if (source == null) return;
        if (source == ImageSource.camera) {
          final shot = await _picker.pickImage(
            source: ImageSource.camera,
            imageQuality: 85,
            maxWidth: 1800,
          );
          list = [if (shot != null) shot];
        } else {
          list = await _picker.pickMultiImage(imageQuality: 85, maxWidth: 1800);
        }
      }
      if (list.isEmpty || !mounted) return;
      final room = PostComposer.maxPhotos - _photos.length;
      final picked = <_PickedPhoto>[];
      for (final f in list.take(room)) {
        picked.add(_PickedPhoto(file: f, bytes: await f.readAsBytes()));
      }
      if (!mounted) return;
      setState(() {
        _photos.addAll(picked);
        if (list.length > room) {
          _error = _ru
              ? 'Не больше ${PostComposer.maxPhotos} фото в одном посте'
              : 'Up to ${PostComposer.maxPhotos} photos per post';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(
        () =>
            _error = _ru ? 'Не удалось выбрать фото' : 'Could not pick photos',
      );
    }
  }

  bool get _ru => Localizations.localeOf(context).languageCode == 'ru';

  /// Phone: «Снять» / «Из галереи» in a bottom sheet.
  Future<ImageSource?> _askSource({required bool video}) {
    final ru = _ru;
    return showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: context.studio.paper,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(Tokens.radiusLg),
        ),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: Tokens.s8),
            ListTile(
              leading: Icon(
                video ? Icons.videocam_outlined : Icons.photo_camera_outlined,
                color: context.studio.ink,
              ),
              title: Text(
                video
                    ? (ru ? 'Снять видео' : 'Record a video')
                    : (ru ? 'Сделать фото' : 'Take a photo'),
                style: AppText.body.copyWith(color: context.studio.ink),
              ),
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            ListTile(
              leading: Icon(
                Icons.photo_library_outlined,
                color: context.studio.ink,
              ),
              title: Text(
                ru ? 'Выбрать из галереи' : 'Choose from the library',
                style: AppText.body.copyWith(color: context.studio.ink),
              ),
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
            const SizedBox(height: Tokens.s8),
          ],
        ),
      ),
    );
  }

  Future<({int width, int height})?> _dimensions(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final size = (width: frame.image.width, height: frame.image.height);
      frame.image.dispose();
      codec.dispose();
      return size;
    } catch (_) {
      return null;
    }
  }

  Future<void> _publish() async {
    final ru = _ru;
    final body = _text.text.trim();
    if (body.length > PostComposer.maxLength) {
      setState(
        () => _error = ru
            ? 'Слишком длинный текст (до ${PostComposer.maxLength} символов)'
            : 'Text is too long (up to ${PostComposer.maxLength} characters)',
      );
      return;
    }
    if (ContentSafetyFilter.hasBlockedText(body)) {
      setState(
        () => _error = ContentSafetyFilter.message(
          isRussian: ru,
          fieldLabel: ru ? 'Текст поста' : 'Post text',
        ),
      );
      return;
    }
    final sb = ref.read(supabaseProvider);
    final uid = sb.auth.currentUser?.id;
    if (uid == null) return;

    setState(() {
      _busy = true;
      _progress = 0;
      _error = null;
    });
    try {
      final storage = ProfileMediaStorage(sb);
      final uploaded = <Map<String, dynamic>>[];
      final stamp = DateTime.now().millisecondsSinceEpoch;
      for (var i = 0; i < _photos.length; i++) {
        final p = _photos[i];
        final dims = await _dimensions(p.bytes);
        final url = await storage.uploadPhoto(
          bucket: kProfileMediaBucket,
          uid: uid,
          file: p.file,
          pathSeed: 'post_${stamp}_$i',
          onProgress: (v) {
            if (!mounted) return;
            setState(() => _progress = (i + v) / _photos.length);
          },
        );
        uploaded.add({
          'position': i,
          'media_type': 'image',
          'url': url,
          if (dims != null) 'width': dims.width,
          if (dims != null) 'height': dims.height,
        });
        if (mounted) setState(() => _progress = (i + 1) / _photos.length);
      }
      final video = _video;
      if (video != null) {
        if (mounted) setState(() => _progress = 0);
        final result = await storage.uploadVideo(
          bucket: kProfileMediaBucket,
          uid: uid,
          file: video,
          pathSeed: 'post_${stamp}_video',
          onProgress: (v) {
            if (mounted) setState(() => _progress = v);
          },
        );
        uploaded.add({
          'position': uploaded.length,
          'media_type': 'video',
          'url': result.videoUrl,
          'thumbnail_url': result.previewUrl,
        });
      }

      final inserted = await sb
          .from('posts')
          .insert({
            'author_id': uid,
            'kind': uploaded.isEmpty ? 'text' : 'media',
            'body': body,
            'visibility': _visibility,
          })
          .select('id')
          .single();
      final postId = (inserted['id'] ?? '').toString();
      if (uploaded.isNotEmpty && postId.isNotEmpty) {
        await sb.from('post_media').insert([
          for (final m in uploaded) {...m, 'post_id': postId},
        ]);
      }

      if (!mounted) return;
      // Drop the keyboard first, then collapse: unfocusing after the
      // rebuild left the keyboard open on iOS.
      _focus.unfocus();
      FocusManager.instance.primaryFocus?.unfocus();
      await SystemChannels.textInput.invokeMethod<void>('TextInput.hide');
      if (!mounted) return;
      setState(() {
        _text.clear();
        _photos.clear();
        _video = null;
        _progress = 0;
      });
      reachGoal(Goals.feedPost, {'photos': uploaded.length});
      await ref.read(feedControllerProvider('home').notifier).refresh();
      if (!mounted) return;
      setState(() => _busy = false);
      widget.onPublished?.call();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = ru
            ? 'Не удалось опубликовать. Попробуйте ещё раз.'
            : 'Could not publish. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ru = _ru;
    final c = context.studio;
    final me = ref.watch(accountOwnerProfileProvider).asData?.value;
    final avatar = me?.avatarUrl.trim() ?? '';

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Tokens.s16,
          Tokens.s12,
          Tokens.s16,
          Tokens.s12,
        ),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    ru ? 'Новая публикация' : 'New post',
                    style: AppText.h2.copyWith(
                      color: c.ink,
                      letterSpacing: -.5,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: _busy ? null : _close,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _MeAvatar(url: avatar),
                const SizedBox(width: Tokens.s12),
                Expanded(
                  child: TextField(
                    textCapitalization: TextCapitalization.sentences,
                    controller: _text,
                    focusNode: _focus,
                    enabled: !_busy,
                    autofocus: true,
                    minLines: 3,
                    maxLines: 12,
                    maxLength: PostComposer.maxLength,
                    onChanged: (_) => setState(() {}),
                    style: AppText.body.copyWith(color: context.studio.ink),
                    decoration: InputDecoration(
                      hintText: ru ? 'Что нового?' : "What's new?",
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(Tokens.radiusMd),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(Tokens.radiusMd),
                        borderSide: BorderSide(color: c.line),
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.all(12),
                      counterStyle: AppText.caption.copyWith(color: c.muted),
                    ),
                  ),
                ),
              ],
            ),
            if (_photos.isNotEmpty) ...[
              const SizedBox(height: Tokens.s8),
              _PhotoStrip(
                photos: _photos,
                enabled: !_busy,
                onRemove: (i) => setState(() => _photos.removeAt(i)),
                onAdd: _photos.length < PostComposer.maxPhotos
                    ? _pickPhotos
                    : null,
              ),
            ],
            if (_video != null) ...[
              const SizedBox(height: Tokens.s8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: Tokens.s12,
                  vertical: Tokens.s8,
                ),
                decoration: BoxDecoration(
                  border: Border.all(color: context.studio.line),
                  borderRadius: BorderRadius.circular(Tokens.radiusSm),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.videocam_outlined,
                      size: 18,
                      color: context.studio.muted,
                    ),
                    const SizedBox(width: Tokens.s8),
                    Expanded(
                      child: Text(
                        _video!.name.isEmpty
                            ? (ru ? 'Видео' : 'Video')
                            : _video!.name,
                        style: AppText.small.copyWith(
                          color: context.studio.ink,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (!_busy)
                      IconButton(
                        tooltip: ru ? 'Убрать' : 'Remove',
                        onPressed: () => setState(() => _video = null),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ),
            ],
            if (_busy) ...[
              const SizedBox(height: Tokens.s8),
              ClipRRect(
                borderRadius: BorderRadius.circular(Tokens.radiusPill),
                child: LinearProgressIndicator(
                  value: _photos.isEmpty && _video == null ? null : _progress,
                  minHeight: 3,
                  color: context.studio.ink,
                  backgroundColor: context.studio.veil,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: Tokens.s8),
              Text(
                _error!,
                style: AppText.small.copyWith(color: context.studio.accent),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: ru ? 'Добавить фото' : 'Add photos',
                      onPressed:
                          _busy || _photos.length >= PostComposer.maxPhotos
                          ? null
                          : _pickPhotos,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                    ),
                    IconButton(
                      tooltip: ru ? 'Добавить видео' : 'Add a video',
                      onPressed: _busy || _video != null ? null : _pickVideo,
                      icon: const Icon(Icons.videocam_outlined),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (key, label) in [
                      ('public', ru ? 'Все' : 'Everyone'),
                      ('followers', ru ? 'Подписчики' : 'Followers'),
                    ])
                      ChoiceChip(
                        showCheckmark: false,
                        label: Text(label),
                        labelStyle: AppText.smallStrong.copyWith(
                          color: _visibility == key ? c.paper : c.muted,
                        ),
                        selected: _visibility == key,
                        selectedColor: c.accent,
                        backgroundColor: c.veil,
                        side: BorderSide.none,
                        shape: const StadiumBorder(),
                        onSelected: _busy
                            ? null
                            : (_) => setState(() => _visibility = key),
                      ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _canPublish ? _publish : null,
                child: Text(
                  _busy
                      ? (ru ? 'Публикуем…' : 'Publishing…')
                      : (ru ? 'Опубликовать' : 'Publish'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoStrip extends StatelessWidget {
  const _PhotoStrip({
    required this.photos,
    required this.enabled,
    required this.onRemove,
    required this.onAdd,
  });

  final List<_PickedPhoto> photos;
  final bool enabled;
  final ValueChanged<int> onRemove;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    const size = 88.0;
    return SizedBox(
      height: size,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (var i = 0; i < photos.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: Tokens.s8),
              child: Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(Tokens.radiusSm),
                    child: Image.memory(
                      photos[i].bytes,
                      width: size,
                      height: size,
                      fit: BoxFit.cover,
                      cacheWidth: (size * 2).round(),
                    ),
                  ),
                  if (enabled)
                    Positioned(
                      top: 4,
                      right: 4,
                      child: InkWell(
                        onTap: () => onRemove(i),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: const BoxDecoration(
                            color: Colors.black54,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (onAdd != null)
            InkWell(
              onTap: onAdd,
              borderRadius: BorderRadius.circular(Tokens.radiusSm),
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  border: Border.all(color: context.studio.line),
                  borderRadius: BorderRadius.circular(Tokens.radiusSm),
                ),
                child: Icon(Icons.add_rounded, color: context.studio.muted),
              ),
            ),
        ],
      ),
    );
  }
}

class _MeAvatar extends StatelessWidget {
  const _MeAvatar({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: SizedBox(
        width: 40,
        height: 40,
        child: url.isEmpty
            ? ColoredBox(
                color: context.studio.veil,
                child: Icon(
                  Icons.person_outline_rounded,
                  size: 20,
                  color: context.studio.muted,
                ),
              )
            : CachedNetworkImage(
                imageUrl: storageImageVariant(url, width: 80),
                fit: BoxFit.cover,
                errorWidget: (_, _, _) =>
                    CachedNetworkImage(imageUrl: url, fit: BoxFit.cover),
              ),
      ),
    );
  }
}
