import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth_providers.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../feed/feed_service.dart';
import 'audience_frame.dart';
import 'publication_service.dart';

class PublicationsPage extends ConsumerWidget {
  const PublicationsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(currentUserIdProvider);
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final c = context.studio;
    return AudienceFrame(
      tab: AudienceTab.publications,
      body: account == null
          ? const SizedBox.shrink()
          : ref
                .watch(publicationOptionsProvider(account))
                .when(
                  skipLoadingOnRefresh: false,
                  data: (options) => SingleChildScrollView(
                    padding: const EdgeInsets.only(top: 18, bottom: 36),
                    child: _Options(
                      key: ValueKey(account),
                      account: account,
                      options: options,
                    ),
                  ),
                  loading: () =>
                      Center(child: CircularProgressIndicator(color: c.accent)),
                  error: (_, _) => ListView(
                    padding: const EdgeInsets.only(top: 32),
                    children: [
                      Text(
                        ru
                            ? 'Не удалось проверить настройки публикаций. Попробуйте позже.'
                            : 'Could not check publication settings. Try again later.',
                        style: AppText.small.copyWith(color: c.accent),
                        textAlign: TextAlign.center,
                      ),
                      TextButton(
                        onPressed: () =>
                            ref.invalidate(publicationOptionsProvider(account)),
                        child: Text(ru ? 'Повторить' : 'Retry'),
                      ),
                    ],
                  ),
                ),
    );
  }
}

class _Options extends ConsumerStatefulWidget {
  const _Options({super.key, required this.account, required this.options});
  final String account;
  final PublicationOptions options;
  @override
  ConsumerState<_Options> createState() => _OptionsState();
}

class _OptionsState extends ConsumerState<_Options> {
  bool busy = false;
  bool get ru => Localizations.localeOf(context).languageCode == 'ru';

  Future<void> _submit(
    Future<void> Function(PublicationService) action,
    String success,
  ) async {
    if (busy || ref.read(currentUserIdProvider) != widget.account) return;
    setState(() => busy = true);
    var message = success;
    try {
      await action(ref.read(publicationServiceProvider));
      if (!mounted) return;
      ref.invalidate(feedControllerProvider);
    } catch (_) {
      message = ru
          ? 'Не удалось подтвердить действие. Проверьте обновлённый список.'
          : 'Could not confirm the action. Check the refreshed list.';
    }
    if (!mounted || ref.read(currentUserIdProvider) != widget.account) return;
    setState(() => busy = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    ref.invalidate(publicationOptionsProvider(widget.account));
  }

  Future<void> _review(
    PublicationProfile profile, {
    String? photo,
    ProjectDisclosure? booking,
  }) async {
    if (busy || profile.minor == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _Review(
        account: widget.account,
        profile: profile,
        photo: photo,
        booking: booking,
      ),
    );
    if (!mounted || ok != true) return;
    await _submit(
      (service) => service.publish(
        widget.account,
        profile,
        photo: photo,
        booking: booking,
        representative: profile.minor == true,
        english: !ru,
      ),
      ru ? 'Запись опубликована в ленте' : 'Post published',
    );
  }

  Future<void> _disclose(ProjectDisclosure project, bool enabled) async {
    if (enabled) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AudienceDialog(
          title: project.title,
          action: ru ? 'Разрешить' : 'Allow',
          child: Text(
            ru
                ? 'Подтверждаю, что заказчик разрешил раскрыть название проекта и участие утверждённых моделей в открытой ленте. Это разрешение не создаёт пост. Владельцы анкет сами решат, публиковать ли новость.'
                : 'I confirm the client allows the project name and approved participants to be announced publicly. This does not create a post. Profile owners decide whether to publish.',
          ),
        ),
      );
      if (!mounted || ok != true) return;
    }
    await _submit(
      (service) => service.allow(widget.account, project, enabled),
      enabled
          ? (ru ? 'Объявления разрешены' : 'Announcements allowed')
          : (ru ? 'Новые объявления запрещены' : 'New announcements disabled'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final options = widget.options;
    final note = AppText.small.copyWith(color: c.muted, fontSize: 13);
    final name = AppText.bodyStrong.copyWith(color: c.ink, letterSpacing: -.35);
    Widget heading(String text) => Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 6),
      child: Semantics(
        header: true,
        child: Text(
          text.toUpperCase(),
          style: AppText.label.copyWith(color: c.muted, letterSpacing: 1),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Notice(ru ? 'Автопубликации выключены' : 'Automatic posts are off'),
        const SizedBox(height: 4),
        Text(
          ru
              ? 'Вы сами подтверждаете каждую запись. Видимость в каталоге и старые посты не меняются.'
              : 'You confirm each post. Catalogue visibility and previous posts stay the same.',
          style: note,
        ),
        if (busy) LinearProgressIndicator(color: c.accent),
        heading(ru ? 'Мои анкеты' : 'My profiles'),
        if (options.profiles.isEmpty)
          Text(
            ru
                ? 'Нет одобренных анкет с активным размещением.'
                : 'No approved, active profiles.',
            style: note,
          ),
        for (final profile in options.profiles) ...[
          const SizedBox(height: 8),
          Semantics(header: true, child: Text(profile.name, style: name)),
          const SizedBox(height: 8),
          if (profile.minor == null) ...[
            _Notice(
              ru ? 'Публикация недоступна' : 'Posting unavailable',
              icon: Icons.lock_outline_rounded,
            ),
            const SizedBox(height: 4),
            Text(
              ru
                  ? 'Укажите дату рождения в анкете.'
                  : 'Add a birth date to the profile before posting.',
              style: note,
            ),
          ] else ...[
            if (profile.minor!) ...[
              _Notice(ru ? 'Детская анкета' : 'Child profile'),
              const SizedBox(height: 4),
              Text(
                ru
                    ? 'Каждую запись подтверждает законный представитель.'
                    : 'A legal guardian must confirm each post.',
                style: note,
              ),
              const SizedBox(height: 8),
            ],
            if (profile.photos.isNotEmpty)
              _Photos(
                key: ValueKey(profile.id),
                photos: profile.photos,
                onPhoto: busy ? null : (url) => _review(profile, photo: url),
              )
            else if (profile.bookings.isEmpty)
              Text(
                ru ? 'Нет новых одобренных фото.' : 'No new approved photos.',
                style: note,
              ),
            if (profile.bookings.isNotEmpty) ...[
              heading(ru ? 'Утверждение на проект' : 'Bookings'),
              for (final booking in profile.bookings) ...[
                Divider(height: 1, color: c.line),
                InkWell(
                  onTap: busy ? null : () => _review(profile, booking: booking),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Text(
                              booking.title,
                              style: AppText.smallStrong.copyWith(color: c.ink),
                            ),
                          ),
                        ),
                        Icon(Icons.chevron_right, size: 20, color: c.muted),
                      ],
                    ),
                  ),
                ),
              ],
            ] else ...[
              const SizedBox(height: 8),
              Text(
                ru
                    ? 'Нет новых объявлений с разрешением заказчика.'
                    : 'No new announcements approved by a client.',
                style: note,
              ),
            ],
          ],
          Divider(height: 24, color: c.line),
        ],
        if (options.projects.isNotEmpty) ...[
          heading(ru ? 'Мои кастинги' : 'My casting calls'),
          for (final project in options.projects)
            Container(
              decoration: c.card,
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(project.title, style: name),
                  // The row draws its press feedback on the nearest Material.
                  // Without one of its own it would draw under the card fill,
                  // which Flutter 3.44 reports as an error in debug builds.
                  Material(
                    type: MaterialType.transparency,
                    child: SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      activeTrackColor: c.accent,
                      title: Text(
                        ru
                            ? 'Разрешить новости об утверждении'
                            : 'Allow booking announcements',
                        style: AppText.small.copyWith(color: c.ink),
                      ),
                      value: project.allowed,
                      onChanged: busy
                          ? null
                          : (enabled) => _disclose(project, enabled),
                    ),
                  ),
                  Text(
                    ru
                        ? 'Решение о публикации принимает владелец анкеты. Отключение запрещает только новые записи.'
                        : 'Profile owners decide whether to post. Turning this off only prevents future announcements.',
                    style: note,
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text, {this.icon = Icons.verified_user_outlined});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 19, color: context.studio.accent),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          text,
          style: AppText.smallStrong.copyWith(color: context.studio.accent),
        ),
      ),
    ],
  );
}

class _Photos extends StatelessWidget {
  const _Photos({super.key, required this.photos, required this.onPhoto});
  final List<String> photos;
  final ValueChanged<String>? onPhoto;

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return LayoutBuilder(
      builder: (context, box) {
        // Show an edge of the next portrait when the strip can scroll.
        final width = (box.maxWidth - 12) / (photos.length > 3 ? 3.25 : 3);
        return SizedBox(
          height: width * 1.25,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: photos.length,
            separatorBuilder: (_, _) => const SizedBox(width: 6),
            itemBuilder: (_, i) => Semantics(
              button: true,
              label: ru
                  ? 'Фото ${i + 1}, предпросмотр'
                  : 'Preview photo ${i + 1}',
              child: InkWell(
                onTap: onPhoto == null ? null : () => onPhoto!(photos[i]),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.network(
                    photos[i],
                    width: width,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => Container(
                      width: width,
                      color: context.studio.veil,
                      child: Icon(
                        Icons.broken_image_outlined,
                        color: context.studio.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Review extends ConsumerStatefulWidget {
  const _Review({
    required this.account,
    required this.profile,
    this.photo,
    this.booking,
  });
  final String account;
  final PublicationProfile profile;
  final String? photo;
  final ProjectDisclosure? booking;
  @override
  ConsumerState<_Review> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<_Review> {
  bool confirmed = false;
  ImageInfo? preview;
  bool failed = false;
  ImageStream? stream;
  late final listener = ImageStreamListener(
    (image, _) {
      if (!mounted || preview != null) {
        image.dispose();
        return;
      }
      setState(() => preview = image);
    },
    onError: (Object _, StackTrace? _) {
      if (mounted) setState(() => failed = true);
    },
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.photo != null && stream == null) {
      stream = NetworkImage(
        widget.photo!,
      ).resolve(createLocalImageConfiguration(context));
      stream!.addListener(listener);
    }
  }

  @override
  void dispose() {
    stream?.removeListener(listener);
    preview?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    if (ref.watch(currentUserIdProvider) != widget.account) {
      return AlertDialog(
        title: Text(ru ? 'Аккаунт изменился' : 'Account changed'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(ru ? 'Закрыть' : 'Close'),
          ),
        ],
      );
    }
    final minor = widget.profile.minor == true;
    final ready =
        !failed &&
        (widget.photo == null || preview != null) &&
        (!minor || confirmed);
    final c = context.studio;
    return AudienceDialog(
      title: ru ? 'Публикация в ленте' : 'Feed post',
      action: ru ? 'Опубликовать' : 'Publish',
      enabled: ready,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Notice(ru ? 'Видно всем' : 'Public', icon: Icons.public_rounded),
          const SizedBox(height: 4),
          Text(
            minor
                ? (ru
                      ? 'От имени вашего аккаунта · без города и комментариев'
                      : 'From your account · no city or comments')
                : (ru ? 'От имени вашего аккаунта' : 'From your account'),
          ),
          const SizedBox(height: 16),
          if (widget.photo != null) ...[
            Text(
              ru
                  ? 'Анкета: ${widget.profile.name}'
                  : 'Profile: ${widget.profile.name}',
              style: AppText.smallStrong.copyWith(color: c.ink),
            ),
            const SizedBox(height: 8),
            if (failed)
              Text(
                ru
                    ? 'Фото не загрузилось. Откройте его повторно.'
                    : 'Photo unavailable. Try opening it again.',
                style: AppText.small.copyWith(color: c.accent),
              )
            else if (preview == null)
              LinearProgressIndicator(color: c.accent)
            else
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: RawImage(
                  image: preview!.image,
                  fit: BoxFit.contain,
                  height: (MediaQuery.sizeOf(context).height * .38).clamp(
                    120,
                    320,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              ru
                  ? 'Только это фото, без подписи и ссылки на анкету.'
                  : 'This photo only, with no caption or profile link.',
            ),
          ] else
            Text(
              ru
                  ? '${widget.profile.name} · Утверждение на проект «${widget.booking!.title}»'
                  : '${widget.profile.name} · Booked for “${widget.booking!.title}”',
              style: AppText.bodyStrong.copyWith(color: c.ink),
            ),
          if (minor)
            CheckboxListTile(
              contentPadding: const EdgeInsets.only(top: 10),
              controlAffinity: ListTileControlAffinity.leading,
              activeColor: c.accent,
              checkColor: c.paper,
              title: Text(
                ru
                    ? 'Я совершеннолетний законный представитель и разрешаю публикацию именно этой записи.'
                    : 'I am an adult legal guardian and approve this specific post.',
                style: AppText.smallStrong.copyWith(color: c.ink),
              ),
              value: confirmed,
              onChanged: (v) => setState(() => confirmed = v == true),
            ),
        ],
      ),
    );
  }
}
