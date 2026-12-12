import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth_providers.dart';
import '../../core/router.dart';
import '../../ui/brand/ui_constants.dart';
import '../feed/feed_service.dart';
import 'publication_service.dart';

class PublicationsPage extends ConsumerWidget {
  const PublicationsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(currentUserIdProvider);
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    return SettingsPageV2(
      title: ru ? 'Приватность и публикации' : 'Privacy and posting',
      subtitle: ru
          ? 'Выберите, чем поделиться в ленте. Настройки не меняют видимость портфолио в каталоге и не удаляют прежние записи.'
          : 'Choose what to share in the feed. This does not change catalogue visibility or remove existing posts.',
      maxWidth: 920,
      onBack: () => context.go(Routes.me),
      backLabel: ru ? 'Профиль' : 'Profile',
      children: [
        if (account != null)
          ref
              .watch(publicationOptionsProvider(account))
              .when(
                skipLoadingOnRefresh: false,
                data: (options) => _Options(
                  key: ValueKey(account),
                  account: account,
                  options: options,
                ),
                loading: () => const LinearProgressIndicator(),
                error: (_, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 20),
                    SettingsNote(
                      tone: SettingsNoteTone.danger,
                      text: ru
                          ? 'Не удалось проверить настройки публикаций. Попробуйте позже.'
                          : 'Could not check publication settings. Try again later.',
                    ),
                    TextButton(
                      onPressed: () =>
                          ref.invalidate(publicationOptionsProvider(account)),
                      child: Text(ru ? 'Повторить' : 'Retry'),
                    ),
                  ],
                ),
              ),
      ],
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
        builder: (context) => AlertDialog(
          elevation: 0,
          scrollable: true,
          title: Text(project.title),
          content: Text(
            ru
                ? 'Подтверждаю, что заказчик разрешил раскрыть название проекта и участие утверждённых моделей в открытой ленте. Владельцы анкет сами решат, публиковать ли новость.'
                : 'I confirm the client allows the project name and approved participants to be announced publicly. Profile owners decide whether to post.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(ru ? 'Отмена' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(ru ? 'Разрешить' : 'Allow'),
            ),
          ],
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
    final options = widget.options;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        SettingsNote(
          tone: SettingsNoteTone.info,
          text: ru
              ? 'Автопубликации выключены. Новые фото, открытие кастинга и утверждения не создают постов.'
              : 'Automatic posts are off. New photos, casting calls and booking decisions do not create posts.',
        ),
        if (busy) const LinearProgressIndicator(),
        SettingsSection(
          title: ru ? 'Мои анкеты' : 'My profiles',
          hint: ru
              ? 'Выберите фото или новость для просмотра. Для детской анкеты нужно подтверждение законного представителя.'
              : 'Select a photo or announcement to preview. A legal guardian must confirm each post for minors.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (options.profiles.isEmpty)
                SettingsNote(
                  text: ru
                      ? 'Нет одобренных анкет с активным размещением.'
                      : 'No approved, active profiles.',
                ),
              for (final (i, profile) in options.profiles.indexed) ...[
                if (i > 0) const Divider(height: 36),
                Text(profile.name, style: AppText.bodyStrong),
                const SizedBox(height: 8),
                if (profile.minor == null)
                  SettingsNote(
                    text: ru
                        ? 'Для публикации укажите дату рождения в анкете.'
                        : 'Add a birth date to the profile before posting.',
                  )
                else ...[
                  if (profile.photos.isEmpty)
                    SettingsNote(
                      text: ru
                          ? 'Нет новых одобренных фото.'
                          : 'No new approved photos.',
                    ),
                  if (profile.photos.isNotEmpty)
                    SizedBox(
                      height: 106,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: profile.photos.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 8),
                        itemBuilder: (_, index) {
                          final url = profile.photos[index];
                          return Semantics(
                            button: true,
                            label: ru
                                ? 'Фото ${index + 1}, предпросмотр'
                                : 'Preview photo ${index + 1}',
                            child: InkWell(
                              onTap: busy
                                  ? null
                                  : () => _review(profile, photo: url),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  Tokens.radiusSm,
                                ),
                                child: Image.network(
                                  url,
                                  width: 84,
                                  fit: BoxFit.cover,
                                  excludeFromSemantics: true,
                                  errorBuilder: (_, _, _) => const SizedBox(
                                    width: 84,
                                    child: Icon(Icons.broken_image_outlined),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  const SizedBox(height: 12),
                  Text(
                    ru ? 'Утверждения на проекты' : 'Bookings',
                    style: AppText.smallStrong,
                  ),
                  const SizedBox(height: 4),
                  if (profile.bookings.isEmpty)
                    SettingsNote(
                      text: ru
                          ? 'Нет новых объявлений с разрешением заказчика.'
                          : 'No new announcements approved by a client.',
                    ),
                  for (final booking in profile.bookings)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(booking.title, style: AppText.body),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: busy
                          ? null
                          : () => _review(profile, booking: booking),
                    ),
                ],
              ],
            ],
          ),
        ),
        if (options.projects.isNotEmpty)
          SettingsSection(
            title: ru ? 'Мои кастинги' : 'My casting calls',
            hint: ru
                ? 'Разрешите утверждённым моделям рассказать об участии в проекте. Отключение запретит новые объявления.'
                : 'Allow approved participants to announce their booking. Turning this off only prevents future announcements.',
            child: Column(
              children: [
                for (final project in options.projects)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(project.title, style: AppText.bodyStrong),
                    subtitle: Text(
                      ru
                          ? 'Разрешить объявления об утверждении'
                          : 'Allow booking announcements',
                    ),
                    value: project.allowed,
                    onChanged: busy
                        ? null
                        : (enabled) => _disclose(project, enabled),
                  ),
              ],
            ),
          ),
      ],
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
    return AlertDialog(
      elevation: 0,
      scrollable: true,
      title: Text(ru ? 'Публикация в ленте' : 'Feed post'),
      content: SizedBox(
        width: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              ru
                  ? 'Запись будет видна всем от имени вашего аккаунта.'
                  : 'This post will be public under your account.',
              style: AppText.small,
            ),
            const SizedBox(height: 16),
            if (widget.photo != null) ...[
              Text(
                ru
                    ? 'Анкета: ${widget.profile.name}'
                    : 'Profile: ${widget.profile.name}',
                style: AppText.smallStrong,
              ),
              const SizedBox(height: 8),
              if (failed)
                SettingsNote(
                  tone: SettingsNoteTone.danger,
                  text: ru
                      ? 'Фото не загрузилось. Откройте его повторно.'
                      : 'Photo unavailable. Try opening it again.',
                )
              else if (preview == null)
                const LinearProgressIndicator()
              else
                RawImage(
                  image: preview!.image,
                  fit: BoxFit.contain,
                  height: 280,
                ),
              const SizedBox(height: 12),
              Text(
                ru
                    ? 'Только это фото, без подписи и ссылки на анкету.'
                    : 'This photo only, with no caption or profile link.',
                style: AppText.small,
              ),
            ] else
              Text(
                ru
                    ? '${widget.profile.name} · Утверждение на проект «${widget.booking!.title}»'
                    : '${widget.profile.name} · Booked for “${widget.booking!.title}”',
                style: AppText.bodyStrong,
              ),
            if (minor)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  ru
                      ? 'Я совершеннолетний законный представитель и разрешаю публикацию именно этой записи.'
                      : 'I am an adult legal guardian and approve this specific post.',
                  style: AppText.smallStrong,
                ),
                value: confirmed,
                onChanged: (v) => setState(() => confirmed = v == true),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(ru ? 'Отмена' : 'Cancel'),
        ),
        FilledButton(
          onPressed: ready ? () => Navigator.pop(context, true) : null,
          child: Text(ru ? 'Опубликовать' : 'Publish'),
        ),
      ],
    );
  }
}
