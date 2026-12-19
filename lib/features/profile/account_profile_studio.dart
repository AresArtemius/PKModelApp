part of 'account_profile_edit_page.dart';

enum _OwnerTab { basics, tag, login }

/// Keep the same actions within reach even when the keyboard is open.
class _OwnerActions extends StatelessWidget {
  const _OwnerActions({
    required this.ru,
    required this.onBack,
    required this.onSave,
    required this.saving,
  });

  final bool ru, saving;
  final VoidCallback? onBack, onSave;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final width = MediaQuery.sizeOf(context).width;
    final compact =
        width < 360 ||
        (width < 460 && MediaQuery.textScalerOf(context).scale(14) > 18);
    final back = ru ? 'Аккаунт' : 'Account';
    const arrow = Icon(Icons.arrow_back_rounded, size: 20);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: compact
                  ? IconButton(
                      tooltip: back,
                      onPressed: onBack,
                      icon: arrow,
                      color: c.accent,
                    )
                  : TextButton.icon(
                      onPressed: onBack,
                      icon: arrow,
                      label: Text(back),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        foregroundColor: c.accent,
                        textStyle: AppText.smallStrong,
                      ),
                    ),
            ),
          ),
          if (width < 900) const AppearanceButton(),
          const SizedBox(width: 6),
          FilledButton(
            onPressed: onSave,
            style: FilledButton.styleFrom(
              shape: const StadiumBorder(),
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              textStyle: AppText.smallStrong,
            ),
            child: saving
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(ru ? 'Сохранить' : 'Save'),
          ),
        ],
      ),
    );
  }
}

class _OwnerCover extends StatelessWidget {
  const _OwnerCover({
    required this.ru,
    required this.name,
    required this.tag,
    required this.company,
    required this.position,
    required this.photo,
    required this.onPhoto,
    required this.uploading,
  });

  final bool ru, uploading;
  final String name, tag, company, position, photo;
  final VoidCallback? onPhoto;

  static const _graphite = Color(0xff282528);

  Widget _fallback() {
    final initials = name
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .take(2)
        .map((part) => part.characters.first)
        .join()
        .toUpperCase();
    return ColoredBox(
      color: const Color(0xff55484e),
      child: Center(
        child: ExcludeSemantics(
          child: initials.isEmpty
              ? const Icon(
                  Icons.person_outline_rounded,
                  size: 60,
                  color: Color(0xffdbcbd0),
                )
              : Text(
                  initials,
                  textScaler: TextScaler.noScaling,
                  style: AppText.h1.copyWith(
                    fontSize: 50,
                    color: const Color(0xfff1e8e8),
                  ),
                ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final role = [position, company].where((s) => s.isNotEmpty).join(' · ');
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 520;
        final portraitWidth = (box.maxWidth * .58).clamp(0.0, 280.0);
        final inset = wide ? 28.0 : 18.0;
        return ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: ColoredBox(
            color: _graphite,
            child: Stack(
              children: [
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: portraitWidth,
                  child: ClipRect(
                    child: photo.isEmpty
                        ? _fallback()
                        : Transform.scale(
                            // Only the avatar editor exports circular PNGs.
                            // Ordinary portraits retain their original framing.
                            scale: photo.contains('/account_avatar/') ? 1.4 : 1,
                            child: CachedNetworkImage(
                              imageUrl: photo,
                              fit: BoxFit.cover,
                              alignment: const Alignment(0, -.4),
                              placeholder: (_, _) => _fallback(),
                              errorWidget: (_, _, _) => _fallback(),
                            ),
                          ),
                  ),
                ),
                Positioned(
                  top: 0,
                  bottom: 0,
                  right: 0,
                  width: portraitWidth + 2,
                  child: const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          _graphite,
                          Color(0xee282528),
                          Color(0x00282528),
                        ],
                        stops: [0, .20, .62],
                      ),
                    ),
                  ),
                ),
                Container(
                  constraints: BoxConstraints(minHeight: wide ? 224 : 180),
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    inset,
                    portraitWidth * .71,
                    inset,
                  ),
                  alignment: Alignment.centerLeft,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty ? (ru ? 'Имя / ФИО' : 'Name') : name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.h1.copyWith(
                          fontSize: wide ? 32 : 25,
                          height: 1.08,
                          letterSpacing: -.85,
                          color: Colors.white,
                        ),
                      ),
                      if (tag.isNotEmpty) ...[
                        const SizedBox(height: 7),
                        Text(
                          '@$tag',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.smallStrong.copyWith(
                            color: const Color(0xffffaea8),
                          ),
                        ),
                      ],
                      if (role.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          role,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.small.copyWith(
                            height: 1.35,
                            fontSize: wide ? 15 : 12.5,
                            color: const Color(0xffeee9eb),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Positioned(
                  bottom: 10,
                  right: 10,
                  child: IconButton.filled(
                    tooltip: ru ? 'Выбрать фото' : 'Choose photo',
                    onPressed: onPhoto,
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: _graphite,
                      disabledBackgroundColor: Colors.white70,
                    ),
                    icon: uploading
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(
                              color: _graphite,
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.photo_camera_outlined, size: 21),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _OwnerTabs extends StatelessWidget {
  const _OwnerTabs({
    required this.ru,
    required this.value,
    required this.onChanged,
  });
  final bool ru;
  final _OwnerTab value;
  final ValueChanged<_OwnerTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    final labels = ru
        ? ['Основное', 'Тэг аккаунта', 'Вход']
        : ['Basics', 'Account tag', 'Sign-in'];
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final tab in _OwnerTab.values)
              Expanded(
                flex: (ru ? const [38, 40, 22] : const [28, 43, 29])[tab.index],
                child: Semantics(
                  selected: tab == value,
                  button: true,
                  child: InkWell(
                    onTap: () => onChanged(tab),
                    child: Container(
                      alignment: Alignment.center,
                      constraints: const BoxConstraints(minHeight: 50),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: value == tab ? c.accent : Colors.transparent,
                            width: 2,
                          ),
                        ),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 10,
                      ),
                      child: Text(
                        labels[tab.index],
                        textAlign: TextAlign.center,
                        style: AppText.smallStrong.copyWith(
                          fontSize: 13,
                          color: value == tab ? c.accent : c.muted,
                        ),
                      ),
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

class _VisibilityChoice extends StatelessWidget {
  const _VisibilityChoice({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.studio;
    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          minimumSize: const Size(0, 44),
          backgroundColor: selected ? c.paper : Colors.transparent,
          foregroundColor: selected ? c.accent : c.muted,
          textStyle: AppText.smallStrong.copyWith(fontSize: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Text(label),
      ),
    );
  }
}
