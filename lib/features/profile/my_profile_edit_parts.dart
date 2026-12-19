part of 'my_profile_edit_page.dart';

class _ProfileQuality {
  const _ProfileQuality({required this.percent, required this.tips});
  final int percent;
  final List<({String label, _StudioSection section})> tips;
  Iterable<String> get missing => tips.map((tip) => tip.label);

  bool get isStrong => percent >= 80;
}

String _profileTypeLabel(AppLocalizations t, ProfessionalProfileType type) {
  return switch (type) {
    ProfessionalProfileType.model => t.profileTypeModel,
    ProfessionalProfileType.actor => t.profileTypeActor,
    ProfessionalProfileType.photographer => t.profileTypePhotographer,
    ProfessionalProfileType.videographer => t.profileTypeVideographer,
    ProfessionalProfileType.stylist => t.profileTypeStylist,
    ProfessionalProfileType.makeupArtist => t.profileTypeMakeupArtist,
    ProfessionalProfileType.hairStylist => t.profileTypeHairStylist,
  };
}

String _professionalExperienceLabel(
  AppLocalizations t,
  ProfessionalProfileType type,
) {
  return switch (type) {
    ProfessionalProfileType.actor => t.profileActingExperience,
    _ => t.profileExperience,
  };
}

String _professionalSkillsLabel(
  AppLocalizations t,
  ProfessionalProfileType type,
) {
  return switch (type) {
    ProfessionalProfileType.actor => t.profileActorSkills,
    _ => t.profileSkills,
  };
}

String _professionalServicesLabel(
  AppLocalizations t,
  ProfessionalProfileType type,
) {
  return switch (type) {
    ProfessionalProfileType.actor => t.profileActorRoles,
    _ => t.profileServices,
  };
}

String _professionalGenresLabel(
  AppLocalizations t,
  ProfessionalProfileType type,
) {
  return switch (type) {
    ProfessionalProfileType.actor => t.profileActingGenres,
    ProfessionalProfileType.photographer => t.profilePhotoGenres,
    ProfessionalProfileType.videographer => t.profileVideoGenres,
    _ => t.profileWorkGenres,
  };
}

class _ProfileRolesSelector extends StatelessWidget {
  const _ProfileRolesSelector({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  final Set<ProfessionalProfileType> selected;
  final ValueChanged<Set<ProfessionalProfileType>> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final isRussian =
        Localizations.localeOf(context).languageCode.toLowerCase() == 'ru';
    final selectedRoles = normalizeProfileRoles(selected);
    final availableRoles = ProfessionalProfileType.values
        .where((role) => !selectedRoles.contains(role))
        .toList(growable: false);

    Future<void> addRole() async {
      if (availableRoles.isEmpty) return;

      final picked = await showModalBottomSheet<ProfessionalProfileType>(
        context: context,
        backgroundColor: Colors.transparent,
        isScrollControlled: true,
        builder: (sheetContext) {
          return SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.78,
                ),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                  decoration: profileCardDecoration(),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        isRussian ? 'ДОБАВИТЬ РОЛЬ' : 'ADD ROLE',
                        textAlign: TextAlign.center,
                        style: BrandTheme.pillText.copyWith(
                          color: kTextDark,
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2,
                        ),
                      ),
                      const SizedBox(height: kGap14),
                      Flexible(
                        child: SingleChildScrollView(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final role in availableRoles) ...[
                                _ProfileRoleOption(
                                  label: _profileTypeLabel(
                                    t,
                                    role,
                                  ).toUpperCase(),
                                  onTap: () =>
                                      Navigator.of(sheetContext).pop(role),
                                ),
                                const SizedBox(height: kGap8),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
      if (picked == null) return;

      onChanged({...selectedRoles, picked});
    }

    if (_editV2) {
      final c = context.studio;
      Widget chip(ProfessionalProfileType role) {
        final active = selectedRoles.contains(role);
        final foreground = active ? c.accent : c.ink;
        return Semantics(
          selected: active,
          button: true,
          child: Material(
            color: active
                ? c.accent.withValues(alpha: c.dark ? 0.16 : .09)
                : c.dark
                ? c.veil
                : c.paper,
            shape: StadiumBorder(
              side: BorderSide(color: active ? Colors.transparent : c.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('role-${role.name}'),
              onTap: () {
                final roles = selectedRoles.toSet();
                if (active) {
                  if (roles.length == 1) return;
                  roles.remove(role);
                } else {
                  roles.add(role);
                }
                onChanged(roles);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 10,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (active) ...[
                      Icon(Icons.check_rounded, color: foreground, size: 15),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        _sentenceCaseEdit(_profileTypeLabel(t, role)),
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: foreground,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      return Wrap(
        spacing: 7,
        runSpacing: 8,
        children: ProfessionalProfileType.values.map(chip).toList(),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionTitle(isRussian ? 'РОЛИ АНКЕТЫ' : 'PROFILE ROLES'),
        const SizedBox(height: kGap10),
        Wrap(
          spacing: kGap8,
          runSpacing: kGap8,
          children: [
            for (final role in selectedRoles)
              _SelectedProfileRoleChip(
                label: _profileTypeLabel(t, role).toUpperCase(),
                canRemove: selectedRoles.length > 1,
                onRemove: () {
                  if (selectedRoles.length == 1) return;
                  final next = Set<ProfessionalProfileType>.from(selectedRoles)
                    ..remove(role);
                  onChanged(next);
                },
              ),
          ],
        ),
        const SizedBox(height: kGap10),
        Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            onTap: availableRoles.isEmpty ? null : addRole,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: pillDecoration(
                isDark: false,
                radius: 999,
              ).copyWith(border: Border.all(color: kBorderColor)),
              child: Text(
                isRussian ? 'ДОБАВИТЬ РОЛЬ' : 'ADD ROLE',
                style: TextStyle(
                  color: availableRoles.isEmpty
                      ? kTextMuted.withValues(alpha: 0.45)
                      : BrandTheme.redTop,
                  fontWeight: FontWeight.w900,
                  fontSize: 11,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SelectedProfileRoleChip extends StatelessWidget {
  const _SelectedProfileRoleChip({
    required this.label,
    required this.canRemove,
    required this.onRemove,
  });

  final String label;
  final bool canRemove;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: pillDecoration(isDark: true, radius: 999),
          child: Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
              fontSize: 12,
              letterSpacing: 0.8,
            ),
          ),
        ),
        if (canRemove)
          Positioned(
            right: -6,
            top: -6,
            child: GestureDetector(
              onTap: onRemove,
              child: Container(
                width: 22,
                height: 22,
                decoration: const BoxDecoration(
                  color: kTextDark,
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.close, color: Colors.white, size: 14),
              ),
            ),
          ),
      ],
    );
  }
}

class _ProfileRoleOption extends StatelessWidget {
  const _ProfileRoleOption({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: pillDecoration(
          isDark: false,
          radius: 18,
        ).copyWith(border: Border.all(color: kBorderColor)),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: kTextDark,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.2,
                ),
              ),
            ),
            const Icon(Icons.add_rounded, color: BrandTheme.redTop),
          ],
        ),
      ),
    );
  }
}

class _ProfileQualityCard extends StatelessWidget {
  const _ProfileQualityCard({required this.quality});

  final _ProfileQuality quality;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final progress = quality.percent / 100;

    if (_editV2) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 6,
                    backgroundColor: Tokens.surfaceAlt,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      quality.isStrong ? Tokens.success : Tokens.ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${quality.percent}%',
                style: AppText.smallStrong.copyWith(color: Tokens.text),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (quality.isStrong)
            Text(
              t.profileQualityReady,
              style: AppText.small.copyWith(color: Tokens.success),
            )
          else
            Wrap(
              spacing: 16,
              runSpacing: 4,
              children: [
                for (final item in quality.missing)
                  Text(
                    '+ $item',
                    style: AppText.small.copyWith(color: Tokens.textSecondary),
                  ),
              ],
            ),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: pillDecoration(
        isDark: false,
        radius: kSearchRadius,
      ).copyWith(border: Border.all(color: kBorderColor)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  t.profileQualityComplete(quality.percent),
                  style: const TextStyle(
                    color: kTextDark,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              Icon(
                quality.isStrong
                    ? Icons.check_circle_rounded
                    : Icons.info_rounded,
                color: quality.isStrong ? BrandTheme.redTop : kTextMuted,
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 8,
              backgroundColor: kBorderColor,
              valueColor: AlwaysStoppedAnimation<Color>(
                quality.isStrong ? BrandTheme.redTop : kTextDark,
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (quality.isStrong)
            _ProfileQualityLine(text: t.profileQualityReady, done: true)
          else
            for (final item in quality.missing)
              _ProfileQualityLine(text: item, done: false),
        ],
      ),
    );
  }
}

class _ProfileQualityLine extends StatelessWidget {
  const _ProfileQualityLine({required this.text, required this.done});

  final String text;
  final bool done;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            done ? Icons.check_rounded : Icons.add_rounded,
            color: done ? BrandTheme.redTop : kTextMuted,
            size: 18,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: kTextMuted,
                fontWeight: FontWeight.w700,
                height: 1.25,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MediaBlock extends StatelessWidget {
  const _MediaBlock({
    this.desktop = false,
    required this.uploading,
    required this.onAddPhoto,
    required this.onAddVideo,
    required this.photoUrls,
    required this.photoCategoryLabels,
    required this.coverPhotoUrl,
    required this.coverPhotoFocalX,
    required this.coverPhotoFocalY,
    required this.videoUrls,
    required this.videoPreviewUrls,
    required this.videoCategoryLabels,
    required this.showreelUrl,
    required this.pendingPhotoUrls,
    required this.pendingPhotoCategoryLabels,
    required this.pendingCoverPhotoUrl,
    required this.pendingCoverPhotoFocalX,
    required this.pendingCoverPhotoFocalY,
    required this.pendingVideoUrls,
    required this.pendingVideoPreviewUrls,
    required this.pendingVideoCategoryLabels,
    required this.pendingShowreelUrl,
    required this.pickedPhotos,
    required this.pickedPhotoCategoryLabels,
    required this.pickedCoverPhotoIndex,
    required this.pickedVideos,
    required this.pickedVideoCategoryLabels,
    required this.pickedShowreelVideoIndex,
    required this.onRemovePhoto,
    required this.onRemoveVideo,
    required this.onMakeCoverPhoto,
    required this.onMakeShowreelVideo,
    required this.onChangePhotoCategory,
    required this.onChangeVideoCategory,
  });

  final bool desktop;
  final bool uploading;
  final VoidCallback onAddPhoto;
  final VoidCallback onAddVideo;

  final List<String> photoUrls;
  final List<String> photoCategoryLabels;
  final String coverPhotoUrl;
  final double coverPhotoFocalX;
  final double coverPhotoFocalY;
  final List<String> videoUrls;
  final List<String> videoPreviewUrls;
  final List<String> videoCategoryLabels;
  final String showreelUrl;
  final List<String> pendingPhotoUrls;
  final List<String> pendingPhotoCategoryLabels;
  final String pendingCoverPhotoUrl;
  final double pendingCoverPhotoFocalX;
  final double pendingCoverPhotoFocalY;
  final List<String> pendingVideoUrls;
  final List<String> pendingVideoPreviewUrls;
  final List<String> pendingVideoCategoryLabels;
  final String pendingShowreelUrl;

  final List<XFile> pickedPhotos;
  final List<String> pickedPhotoCategoryLabels;
  final int? pickedCoverPhotoIndex;
  final List<XFile> pickedVideos;
  final List<String> pickedVideoCategoryLabels;
  final int? pickedShowreelVideoIndex;
  final Future<void> Function(int index, {required bool isPicked})
  onRemovePhoto;
  final Future<void> Function(int index, {required bool isPicked})
  onRemoveVideo;
  final void Function(int index, {required bool isPicked}) onMakeCoverPhoto;
  final void Function(int index, {required bool isPicked}) onMakeShowreelVideo;
  final void Function(
    int index, {
    required bool isPicked,
    required String category,
  })
  onChangePhotoCategory;
  final void Function(
    int index, {
    required bool isPicked,
    required String category,
  })
  onChangeVideoCategory;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final hasAnything =
        photoUrls.isNotEmpty ||
        videoUrls.isNotEmpty ||
        pendingPhotoUrls.isNotEmpty ||
        pendingVideoUrls.isNotEmpty ||
        pickedPhotos.isNotEmpty ||
        pickedVideos.isNotEmpty;
    final hasPhotos =
        photoUrls.isNotEmpty ||
        pendingPhotoUrls.isNotEmpty ||
        pickedPhotos.isNotEmpty;
    final hasVideo =
        videoUrls.isNotEmpty ||
        pendingVideoUrls.isNotEmpty ||
        pickedVideos.isNotEmpty;
    final thumbSize = desktop ? 112.0 : kProfileThumbSize;
    final isRussian =
        Localizations.localeOf(context).languageCode.toLowerCase() == 'ru';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_editV2)
          Row(
            children: [
              OutlinedButton.icon(
                onPressed: uploading ? null : onAddPhoto,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: Text(_sentenceCaseEdit(t.profileAddPhotoUpper)),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: uploading ? null : onAddVideo,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 40),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                icon: const Icon(Icons.video_call_outlined, size: 18),
                label: Text(_sentenceCaseEdit(t.profileAddVideoUpper)),
              ),
            ],
          )
        else
          Row(
            children: [
              Expanded(
                child: BrandPillButton(
                  label: t.profileAddPhotoUpper,
                  style: BrandPillStyle.light,
                  onTap: onAddPhoto,
                ),
              ),
              const SizedBox(width: kGap10),
              Expanded(
                child: BrandPillButton(
                  label: t.profileAddVideoUpper,
                  style: BrandPillStyle.light,
                  onTap: onAddVideo,
                ),
              ),
            ],
          ),
        const SizedBox(height: kGap12),
        Container(
          constraints: BoxConstraints(
            minHeight: desktop ? 250 : kProfileMediaPreviewMinHeight,
          ),
          decoration: _editV2
              ? BoxDecoration(
                  color: Tokens.surface,
                  borderRadius: BorderRadius.circular(Tokens.radiusLg),
                  border: Border.all(color: Tokens.border),
                )
              : profileMediaBoxDecoration(),
          alignment: Alignment.center,
          padding: kProfileMediaInnerPad,
          child: Stack(
            children: [
              if (!hasAnything)
                Center(
                  child: uploading
                      ? const CircularProgressIndicator()
                      : Text(
                          t.profileMediaPreviewPlaceholder,
                          textAlign: TextAlign.center,
                          style: _editV2
                              ? AppText.small.copyWith(
                                  color: Tokens.textTertiary,
                                )
                              : const TextStyle(color: kTextMuted),
                        ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (hasPhotos)
                      _ThumbRow(
                        wrap: desktop,
                        size: thumbSize,
                        urls: photoUrls,
                        categoryLabels: photoCategoryLabels,
                        coverUrl: coverPhotoUrl,
                        coverAlignment: _coverFocalAlignment(
                          coverPhotoFocalX,
                          coverPhotoFocalY,
                        ),
                        pendingUrls: pendingPhotoUrls,
                        pendingCategoryLabels: pendingPhotoCategoryLabels,
                        pendingCoverUrl: pendingCoverPhotoUrl,
                        pendingCoverAlignment: _coverFocalAlignment(
                          pendingCoverPhotoFocalX,
                          pendingCoverPhotoFocalY,
                        ),
                        files: pickedPhotos,
                        fileCategoryLabels: pickedPhotoCategoryLabels,
                        pickedCoverIndex: pickedCoverPhotoIndex,
                        onRemove: onRemovePhoto,
                        onMakeCover: onMakeCoverPhoto,
                        onChangeCategory: onChangePhotoCategory,
                      ),
                    if (hasVideo) ...[
                      const SizedBox(height: kGap10),
                      _VideoThumbRow(
                        wrap: desktop,
                        size: thumbSize,
                        urls: videoUrls,
                        previewUrls: videoPreviewUrls,
                        categoryLabels: videoCategoryLabels,
                        showreelUrl: showreelUrl,
                        pendingUrls: pendingVideoUrls,
                        pendingPreviewUrls: pendingVideoPreviewUrls,
                        pendingCategoryLabels: pendingVideoCategoryLabels,
                        pendingShowreelUrl: pendingShowreelUrl,
                        files: pickedVideos,
                        fileCategoryLabels: pickedVideoCategoryLabels,
                        pickedShowreelIndex: pickedShowreelVideoIndex,
                        onRemove: onRemoveVideo,
                        onMakeShowreel: onMakeShowreelVideo,
                        onChangeCategory: onChangeVideoCategory,
                      ),
                    ],
                  ],
                ),
              if (uploading && hasAnything) ...[
                const Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: LinearProgressIndicator(minHeight: 2),
                ),
                if (desktop)
                  Positioned.fill(
                    child: Container(
                      color: Colors.white.withValues(alpha: 0.72),
                      alignment: Alignment.center,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        decoration: pillDecoration(isDark: true, radius: 999),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              isRussian ? 'ЗАГРУЗКА МЕДИА' : 'UPLOADING MEDIA',
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.2,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _VideoThumbRow extends StatelessWidget {
  const _VideoThumbRow({
    this.wrap = false,
    required this.size,
    required this.urls,
    required this.previewUrls,
    required this.categoryLabels,
    required this.showreelUrl,
    required this.pendingUrls,
    required this.pendingPreviewUrls,
    required this.pendingCategoryLabels,
    required this.pendingShowreelUrl,
    required this.files,
    required this.fileCategoryLabels,
    required this.pickedShowreelIndex,
    required this.onRemove,
    required this.onMakeShowreel,
    required this.onChangeCategory,
  });

  final bool wrap;
  final double size;
  final List<String> urls;
  final List<String> previewUrls;
  final List<String> categoryLabels;
  final String showreelUrl;
  final List<String> pendingUrls;
  final List<String> pendingPreviewUrls;
  final List<String> pendingCategoryLabels;
  final String pendingShowreelUrl;
  final List<XFile> files;
  final List<String> fileCategoryLabels;
  final int? pickedShowreelIndex;
  final Future<void> Function(int index, {required bool isPicked}) onRemove;
  final void Function(int index, {required bool isPicked}) onMakeShowreel;
  final void Function(
    int index, {
    required bool isPicked,
    required String category,
  })
  onChangeCategory;

  @override
  Widget build(BuildContext context) {
    final items = <Widget>[
      for (int i = 0; i < urls.length; i++)
        _VideoThumb(
          size: size,
          url: urls[i],
          previewUrl: i < previewUrls.length ? previewUrls[i] : null,
          category: i < categoryLabels.length ? categoryLabels[i] : 'Видео',
          isShowreel:
              showreelUrl.trim().isNotEmpty &&
              urls[i].trim() == showreelUrl.trim(),
          onMakeShowreel: () => onMakeShowreel(i, isPicked: false),
          onChangeCategory: (category) =>
              onChangeCategory(i, isPicked: false, category: category),
          onRemove: () => onRemove(i, isPicked: false),
        ),
      for (int i = 0; i < pendingUrls.length; i++)
        _VideoThumb(
          size: size,
          url: pendingUrls[i],
          previewUrl: i < pendingPreviewUrls.length
              ? pendingPreviewUrls[i]
              : null,
          category: i < pendingCategoryLabels.length
              ? pendingCategoryLabels[i]
              : 'Видео',
          isShowreel:
              pendingShowreelUrl.trim().isNotEmpty &&
              pendingUrls[i].trim() == pendingShowreelUrl.trim(),
          pending: true,
        ),
      for (int i = 0; i < files.length; i++)
        _VideoThumb(
          size: size,
          file: files[i],
          category: i < fileCategoryLabels.length
              ? fileCategoryLabels[i]
              : 'Видео',
          isShowreel: pickedShowreelIndex == i,
          onMakeShowreel: () => onMakeShowreel(i, isPicked: true),
          onChangeCategory: (category) =>
              onChangeCategory(i, isPicked: true, category: category),
          onRemove: () => onRemove(i, isPicked: true),
        ),
    ];

    if (wrap) {
      return Wrap(spacing: kGap10, runSpacing: kGap10, children: items);
    }

    return SizedBox(
      height: size + 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: kGap10),
        itemBuilder: (_, i) => items[i],
      ),
    );
  }
}

class _VideoThumb extends StatelessWidget {
  const _VideoThumb({
    required this.size,
    this.url,
    this.previewUrl,
    this.file,
    required this.category,
    this.isShowreel = false,
    this.onMakeShowreel,
    this.onChangeCategory,
    this.onRemove,
    this.pending = false,
  });

  final double size;
  final String? url;
  final String? previewUrl;
  final XFile? file;
  final String category;
  final bool isShowreel;
  final VoidCallback? onMakeShowreel;
  final ValueChanged<String>? onChangeCategory;
  final VoidCallback? onRemove;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => _VideoViewerPage(url: url, file: file),
                ),
              );
            },
            child: Container(
              width: size,
              height: size,
              clipBehavior: Clip.antiAlias,
              decoration: profileVideoThumbDecoration(),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _VideoThumbImage(
                    url: url,
                    previewUrl: previewUrl,
                    file: file,
                  ),
                  const Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: kOverlayStrong,
                        shape: BoxShape.circle,
                      ),
                      child: Padding(
                        padding: kProfilePlayBadgePad,
                        child: Icon(
                          Icons.play_arrow,
                          color: Colors.white,
                          size: kProfileVideoPlayIconSize,
                        ),
                      ),
                    ),
                  ),
                  if (isShowreel) const _ShowreelMediaBadge(),
                  if (!pending)
                    Positioned(
                      left: kProfileRemoveButtonInset,
                      top: kProfileRemoveButtonInset,
                      child: _MediaShowreelButton(
                        selected: isShowreel,
                        onTap: onMakeShowreel,
                      ),
                    ),
                  if (pending) const _PendingMediaBadge(),
                  if (onRemove != null)
                    Positioned(
                      top: kProfileRemoveButtonInset,
                      right: kProfileRemoveButtonInset,
                      child: _MediaRemoveButton(onTap: onRemove!),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          _MediaCategoryChip(
            value: category,
            enabled: !pending && onChangeCategory != null,
            onChanged: onChangeCategory,
          ),
        ],
      ),
    );
  }
}

class _PickedXFileImage extends StatefulWidget {
  const _PickedXFileImage({
    required this.file,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  final XFile file;
  final BoxFit fit;
  final Alignment alignment;

  @override
  State<_PickedXFileImage> createState() => _PickedXFileImageState();
}

class _PickedXFileImageState extends State<_PickedXFileImage> {
  // A desktop preview rebuilds on each keystroke. Read the selected file once
  // per mounted thumbnail and never show the previous photo if the slot changes.
  late Future<Uint8List> _bytes = widget.file.readAsBytes();

  @override
  void didUpdateWidget(_PickedXFileImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.file != oldWidget.file) _bytes = widget.file.readAsBytes();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List>(
      key: ObjectKey(widget.file),
      future: _bytes,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return const _EmptyProfileImagePlaceholder();
        }

        return Image.memory(
          bytes,
          fit: widget.fit,
          alignment: widget.alignment,
          errorBuilder: (_, _, _) => const _EmptyProfileImagePlaceholder(),
        );
      },
    );
  }
}

class _PickedPhotoViewerPage extends StatelessWidget {
  const _PickedPhotoViewerPage({this.url, this.file});

  final String? url;
  final XFile? file;

  @override
  Widget build(BuildContext context) {
    final imageUrl = url?.trim() ?? '';
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: Center(
                child: InteractiveViewer(
                  minScale: 1,
                  maxScale: 5,
                  child: file != null
                      ? _PickedXFileImage(file: file!, fit: BoxFit.contain)
                      : imageUrl.isNotEmpty
                      ? CachedNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.contain,
                          placeholder: (_, _) => const Center(
                            child: CircularProgressIndicator(
                              color: Colors.white,
                            ),
                          ),
                          errorWidget: (_, _, _) => const Icon(
                            Icons.broken_image_rounded,
                            color: Colors.white,
                            size: 42,
                          ),
                        )
                      : const Icon(
                          Icons.broken_image_rounded,
                          color: Colors.white,
                          size: 42,
                        ),
                ),
              ),
            ),
            Positioned(
              top: kProfileViewerBackInset,
              left: kProfileViewerBackInset,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _VideoThumbImage extends StatefulWidget {
  const _VideoThumbImage({this.url, this.previewUrl, this.file});

  final String? url;
  final String? previewUrl;
  final XFile? file;

  @override
  State<_VideoThumbImage> createState() => _VideoThumbImageState();
}

class _VideoThumbImageState extends State<_VideoThumbImage> {
  VideoPlayerController? _controller;
  Future<void>? _init;

  @override
  void initState() {
    super.initState();
    _setup();
  }

  @override
  void didUpdateWidget(covariant _VideoThumbImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.previewUrl != widget.previewUrl ||
        oldWidget.file?.path != widget.file?.path) {
      _disposeController();
      _setup();
    }
  }

  // A stored preview picture is all a thumbnail needs. The player is started
  // only for a video without one, such as a file that was just picked.
  bool get _showsPreview =>
      widget.file == null && (widget.previewUrl?.trim() ?? '').isNotEmpty;

  void _setup() {
    if (_showsPreview) return;
    final controller = _videoControllerFor(file: widget.file, url: widget.url);
    _controller = controller;
    if (controller == null) return;

    _init = controller.initialize().then((_) async {
      await controller.setVolume(0);
      await controller.pause();
      if (mounted) setState(() {});
    });
  }

  void _disposeController() {
    final controller = _controller;
    _controller = null;
    _init = null;
    controller?.dispose();
  }

  @override
  void dispose() {
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (_showsPreview) {
      return _NetworkThumbImage(url: widget.previewUrl!.trim());
    }

    final init = _init;

    if (controller == null || init == null) {
      return const _VideoThumbFallback(showProgress: false);
    }

    return FutureBuilder<void>(
      future: init,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const _VideoThumbFallback(showProgress: true);
        }
        // The video did not open. A plain tile says so; the spinner would
        // keep turning for as long as the page stays open.
        if (snap.hasError || !controller.value.isInitialized) {
          return const _VideoThumbFallback(showProgress: false);
        }

        final aspectRatio = controller.value.aspectRatio;
        return FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(
            width: aspectRatio >= 1 ? kProfileVideoThumbMaxWidth : 96,
            height: aspectRatio >= 1
                ? kProfileVideoThumbMaxWidth / aspectRatio
                : 96 / aspectRatio.clamp(0.2, 5),
            child: VideoPlayer(controller),
          ),
        );
      },
    );
  }
}

VideoPlayerController? _videoControllerFor({String? url, XFile? file}) {
  final videoUrl = url?.trim() ?? '';

  if (file != null) {
    final path = file.path.trim();
    if (path.isEmpty) return null;
    if (kIsWeb) {
      return VideoPlayerController.networkUrl(Uri.parse(path));
    }
    return VideoPlayerController.file(File(path));
  }

  if (videoUrl.isEmpty) return null;
  return VideoPlayerController.networkUrl(Uri.parse(videoUrl));
}

class _VideoThumbFallback extends StatelessWidget {
  const _VideoThumbFallback({required this.showProgress});

  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: kVideoFallbackBg,
      alignment: Alignment.center,
      child: showProgress
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : const Icon(
              Icons.videocam,
              color: kVideoFallbackIcon,
              size: kProfileVideoFallbackIconSize,
            ),
    );
  }
}

class _MediaRemoveButton extends StatelessWidget {
  const _MediaRemoveButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: kProfileRemoveButtonSize,
        height: kProfileRemoveButtonSize,
        decoration: profileRemoveButtonDecoration(),
        child: const Center(
          child: Icon(
            Icons.close,
            size: kProfileRemoveIconSize,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

class _MediaShowreelButton extends StatelessWidget {
  const _MediaShowreelButton({required this.selected, this.onTap});

  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isRussian =
        Localizations.localeOf(context).languageCode.toLowerCase() == 'ru';
    final message = selected
        ? (isRussian ? 'Снять showreel' : 'Remove showreel')
        : (isRussian ? 'Сделать showreel' : 'Make showreel');
    return Tooltip(
      message: message,
      waitDuration: const Duration(milliseconds: 350),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Semantics(
          button: true,
          selected: selected,
          label: message,
          child: Container(
            width: kProfileRemoveButtonSize,
            height: kProfileRemoveButtonSize,
            decoration: BoxDecoration(
              color: selected
                  ? (_editV2 ? context.studio.accent : BrandTheme.redTop)
                  : kOverlayStrong,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.86)),
            ),
            child: Icon(
              selected ? Icons.movie_filter : Icons.movie_filter_outlined,
              size: 15,
              color: _editV2 && selected ? context.studio.paper : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaCategoryChip extends StatelessWidget {
  const _MediaCategoryChip({
    required this.value,
    required this.enabled,
    this.onChanged,
  });

  final String value;
  final bool enabled;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final label = value.trim().isEmpty ? 'Портфолио' : value.trim();
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final chip = Container(
      width: double.infinity,
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: _editV2
          ? BoxDecoration(
              color: context.studio.paper,
              borderRadius: BorderRadius.circular(Tokens.radiusSm),
              border: Border.all(color: context.studio.line),
            )
          : pillDecoration(
              isDark: false,
              radius: 999,
            ).copyWith(border: Border.all(color: kBorderColor)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              _profileMediaCategoryDisplayLabel(label, ru),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _editV2
                  ? AppText.caption.copyWith(color: context.studio.muted)
                  : const TextStyle(
                      color: kTextMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.6,
                    ),
            ),
          ),
          if (enabled) ...[
            const SizedBox(width: 3),
            const Icon(Icons.expand_more_rounded, size: 13, color: kTextMuted),
          ],
        ],
      ),
    );

    if (!enabled) return chip;

    return PopupMenuButton<String>(
      padding: EdgeInsets.zero,
      tooltip: '',
      onSelected: onChanged,
      itemBuilder: (_) => [
        if (!_kProfileMediaCategories.contains(label))
          PopupMenuItem<String>(
            value: label,
            child: Text(
              _profileMediaCategoryDisplayLabel(label, ru),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        for (final category in _kProfileMediaCategories)
          PopupMenuItem<String>(
            value: category,
            child: Text(
              _profileMediaCategoryDisplayLabel(category, ru),
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
      ],
      child: chip,
    );
  }
}

class _MediaCoverButton extends StatelessWidget {
  const _MediaCoverButton({required this.selected, this.onTap});

  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isRussian =
        Localizations.localeOf(context).languageCode.toLowerCase() == 'ru';
    final message = selected
        ? (isRussian ? 'Главное фото анкеты' : 'Profile cover photo')
        : (isRussian ? 'Сделать главным фото' : 'Make cover photo');
    return Tooltip(
      message: message,
      waitDuration: const Duration(milliseconds: 350),
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Semantics(
          button: true,
          selected: selected,
          label: message,
          child: Container(
            width: kProfileRemoveButtonSize,
            height: kProfileRemoveButtonSize,
            decoration: BoxDecoration(
              color: selected
                  ? (_editV2 ? context.studio.accent : BrandTheme.redTop)
                  : kOverlayStrong,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white.withValues(alpha: 0.86)),
            ),
            child: Icon(
              selected ? Icons.star_rounded : Icons.star_border_rounded,
              size: 17,
              color: _editV2 && selected ? context.studio.paper : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

class _CoverMediaBadge extends StatelessWidget {
  const _CoverMediaBadge();

  @override
  Widget build(BuildContext context) {
    final isRussian =
        Localizations.localeOf(context).languageCode.toLowerCase() == 'ru';
    if (_editV2) {
      // Web: a quiet dark label instead of the red capitals pill.
      return Positioned(
        left: 6,
        bottom: 6,
        child: IgnorePointer(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Tokens.ink.withValues(alpha: 0.82),
              borderRadius: BorderRadius.circular(Tokens.radiusSm),
            ),
            child: Text(
              isRussian ? 'Обложка' : 'Cover',
              style: AppText.caption.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                height: 1,
              ),
            ),
          ),
        ),
      );
    }
    return Positioned(
      left: 6,
      right: 6,
      bottom: 6,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: BrandTheme.redTop.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.72)),
          ),
          child: Text(
            isRussian ? 'ГЛАВНОЕ ФОТО' : 'COVER PHOTO',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 9,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

class _ShowreelMediaBadge extends StatelessWidget {
  const _ShowreelMediaBadge();

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 6,
      right: 6,
      bottom: 6,
      child: IgnorePointer(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
          decoration: BoxDecoration(
            color: BrandTheme.redTop.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: Colors.white.withValues(alpha: 0.72)),
          ),
          child: const Text(
            'SHOWREEL',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 9,
              fontWeight: FontWeight.w900,
              letterSpacing: 0.8,
              height: 1,
            ),
          ),
        ),
      ),
    );
  }
}

class _VideoViewerPage extends StatefulWidget {
  const _VideoViewerPage({this.url, this.file});

  final String? url;
  final XFile? file;

  @override
  State<_VideoViewerPage> createState() => _VideoViewerPageState();
}

class _VideoViewerPageState extends State<_VideoViewerPage> {
  VideoPlayerController? _controller;
  Future<void>? _init;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _setup();
  }

  void _setup() {
    final controller = _videoControllerFor(file: widget.file, url: widget.url);
    if (controller == null) return;

    _controller = controller;
    _init = controller.initialize().then((_) async {
      await controller.setLooping(true);
      await controller.setVolume(1);
      await controller.play();
      if (mounted) setState(() => _playing = true);
    });
  }

  Future<void> _togglePlay() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;

    if (c.value.isPlaying) {
      await c.pause();
      if (mounted) setState(() => _playing = false);
    } else {
      await c.play();
      if (mounted) setState(() => _playing = true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    final init = _init;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: Center(
                child: (c == null || init == null)
                    ? const Icon(
                        Icons.videocam_off,
                        color: Colors.white,
                        size: kProfileVideoViewerFallbackIconSize,
                      )
                    : FutureBuilder<void>(
                        future: init,
                        builder: (context, snap) {
                          if (snap.connectionState != ConnectionState.done ||
                              !c.value.isInitialized) {
                            return const CircularProgressIndicator(
                              color: Colors.white,
                            );
                          }

                          return GestureDetector(
                            onTap: _togglePlay,
                            child: AspectRatio(
                              aspectRatio: c.value.aspectRatio == 0
                                  ? kProfileVideoAspectFallback
                                  : c.value.aspectRatio,
                              child: VideoPlayer(c),
                            ),
                          );
                        },
                      ),
              ),
            ),
            Positioned(
              top: kProfileViewerBackInset,
              left: kProfileViewerBackInset,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: Colors.white,
                ),
              ),
            ),
            if (c != null && c.value.isInitialized)
              Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: AnimatedOpacity(
                      duration: kProfilePlusContainerDuration,
                      opacity: _playing ? 0 : 1,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          color: kOverlayMedium,
                          shape: BoxShape.circle,
                        ),
                        child: Padding(
                          padding: kProfileViewerPlayBadgePad,
                          child: Icon(
                            Icons.play_arrow,
                            color: Colors.white,
                            size: kProfileViewerPlayIconSize,
                          ),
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

class _ThumbRow extends StatelessWidget {
  const _ThumbRow({
    this.wrap = false,
    required this.size,
    required this.urls,
    required this.categoryLabels,
    required this.coverUrl,
    required this.coverAlignment,
    required this.pendingUrls,
    required this.pendingCategoryLabels,
    required this.pendingCoverUrl,
    required this.pendingCoverAlignment,
    required this.files,
    required this.fileCategoryLabels,
    required this.pickedCoverIndex,
    required this.onRemove,
    required this.onMakeCover,
    required this.onChangeCategory,
  });

  final bool wrap;
  final double size;
  final List<String> urls;
  final List<String> categoryLabels;
  final String coverUrl;
  final Alignment coverAlignment;
  final List<String> pendingUrls;
  final List<String> pendingCategoryLabels;
  final String pendingCoverUrl;
  final Alignment pendingCoverAlignment;
  final List<XFile> files;
  final List<String> fileCategoryLabels;
  final int? pickedCoverIndex;
  final Future<void> Function(int index, {required bool isPicked}) onRemove;
  final void Function(int index, {required bool isPicked}) onMakeCover;
  final void Function(
    int index, {
    required bool isPicked,
    required String category,
  })
  onChangeCategory;

  @override
  Widget build(BuildContext context) {
    final selectedCoverUrl = coverUrl.trim();
    final fallbackCoverUrl = selectedCoverUrl.isNotEmpty
        ? selectedCoverUrl
        : (urls.isNotEmpty ? urls.first.trim() : '');
    final selectedPendingCoverUrl = pendingCoverUrl.trim();
    final hasPickedCover = pickedCoverIndex != null;
    final items = <Widget>[
      for (int i = 0; i < urls.length; i++)
        _Thumb(
          size: size,
          image: _NetworkThumbImage(
            url: urls[i],
            fit: BoxFit.cover,
            alignment: urls[i].trim() == fallbackCoverUrl
                ? coverAlignment
                : Alignment.center,
          ),
          category: i < categoryLabels.length ? categoryLabels[i] : 'Портфолио',
          isCover: !hasPickedCover && urls[i].trim() == fallbackCoverUrl,
          onMakeCover: !hasPickedCover && urls[i].trim() == fallbackCoverUrl
              ? null
              : () => onMakeCover(i, isPicked: false),
          onRemove: () => onRemove(i, isPicked: false),
          onChangeCategory: (category) =>
              onChangeCategory(i, isPicked: false, category: category),
        ),
      for (int i = 0; i < pendingUrls.length; i++)
        _Thumb(
          size: size,
          image: _NetworkThumbImage(
            url: pendingUrls[i],
            fit: BoxFit.cover,
            alignment: pendingUrls[i].trim() == selectedPendingCoverUrl
                ? pendingCoverAlignment
                : Alignment.center,
          ),
          category: i < pendingCategoryLabels.length
              ? pendingCategoryLabels[i]
              : 'Портфолио',
          isCover:
              !hasPickedCover &&
              selectedPendingCoverUrl.isNotEmpty &&
              pendingUrls[i].trim() == selectedPendingCoverUrl,
          pending: true,
        ),
      for (int i = 0; i < files.length; i++)
        _Thumb(
          size: size,
          image: _PickedXFileImage(
            file: files[i],
            fit: BoxFit.cover,
            alignment:
                (hasPickedCover
                    ? pickedCoverIndex == i
                    : urls.isEmpty && pendingUrls.isEmpty && i == 0)
                ? pendingCoverAlignment
                : Alignment.center,
          ),
          category: i < fileCategoryLabels.length
              ? fileCategoryLabels[i]
              : 'Портфолио',
          isCover: hasPickedCover
              ? pickedCoverIndex == i
              : urls.isEmpty && pendingUrls.isEmpty && i == 0,
          onMakeCover:
              (hasPickedCover
                  ? pickedCoverIndex == i
                  : urls.isEmpty && pendingUrls.isEmpty && i == 0)
              ? null
              : () => onMakeCover(i, isPicked: true),
          onRemove: () => onRemove(i, isPicked: true),
          onChangeCategory: (category) =>
              onChangeCategory(i, isPicked: true, category: category),
        ),
    ];

    if (wrap) {
      return Wrap(spacing: kGap10, runSpacing: kGap10, children: items);
    }

    return SizedBox(
      height: size + 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: kGap10),
        itemBuilder: (_, i) => items[i],
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.size,
    required this.image,
    required this.category,
    this.isCover = false,
    this.onMakeCover,
    this.onChangeCategory,
    this.onRemove,
    this.pending = false,
  });

  final double size;
  final Widget image;
  final String category;
  final bool isCover;
  final VoidCallback? onMakeCover;
  final ValueChanged<String>? onChangeCategory;
  final VoidCallback? onRemove;
  final bool pending;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            onTap: () {
              final network = image is _NetworkThumbImage
                  ? (image as _NetworkThumbImage).url
                  : null;
              final picked = image is _PickedXFileImage
                  ? (image as _PickedXFileImage).file
                  : null;
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      _PickedPhotoViewerPage(url: network, file: picked),
                ),
              );
            },
            child: Container(
              width: size,
              height: _editV2 ? size * 4 / 3 : size,
              clipBehavior: Clip.antiAlias,
              decoration: _editV2
                  ? BoxDecoration(
                      color: context.studio.veil,
                      borderRadius: BorderRadius.circular(13),
                    )
                  : profileThumbDecoration(),
              foregroundDecoration: _editV2 && isCover && !pending
                  ? BoxDecoration(
                      border: Border.all(
                        width: 2,
                        color: context.studio.accent,
                      ),
                      borderRadius: BorderRadius.circular(13),
                    )
                  : null,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  image,
                  if (isCover && !pending) const _CoverMediaBadge(),
                  if (!pending)
                    Positioned(
                      left: _kMediaRemoveInset,
                      top: _kMediaRemoveInset,
                      child: _MediaCoverButton(
                        selected: isCover,
                        onTap: onMakeCover,
                      ),
                    ),
                  if (pending) const _PendingMediaBadge(),
                  if (onRemove != null)
                    Positioned(
                      top: _kMediaRemoveInset,
                      right: _kMediaRemoveInset,
                      child: _MediaRemoveButton(onTap: onRemove!),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          _MediaCategoryChip(
            value: category,
            enabled: !pending && onChangeCategory != null,
            onChanged: onChangeCategory,
          ),
        ],
      ),
    );
  }
}

class _PendingMediaBadge extends StatelessWidget {
  const _PendingMediaBadge();

  @override
  Widget build(BuildContext context) {
    final isRussian =
        Localizations.localeOf(context).languageCode.toLowerCase() == 'ru';
    return Positioned(
      left: 6,
      right: 6,
      bottom: 6,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.68),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          isRussian ? 'НА МОДЕРАЦИИ' : 'PENDING',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 8,
            fontWeight: FontWeight.w900,
            letterSpacing: 0.5,
          ),
        ),
      ),
    );
  }
}

class _ProfileNameHelper {
  const _ProfileNameHelper._();

  static _NameParts split(String fullName) {
    final normalized = fullName.trim();
    final parts = normalized.isEmpty
        ? <String>[]
        : normalized.split(RegExp(r'\s+'));

    if (parts.length >= 2) {
      return (surname: parts.first, name: parts.sublist(1).join(' '));
    }
    if (parts.length == 1) {
      return (surname: '', name: parts.first);
    }
    return (surname: '', name: '');
  }

  static _NameParts resolveForSave({
    required bool isNewProfile,
    required String surnameInput,
    required String nameInput,
    required String fallbackFullName,
    required AppLocalizations t,
    required void Function(String message) setError,
  }) {
    final surname = surnameInput.trim();
    final name = nameInput.trim();

    if (isNewProfile) {
      if (surname.isEmpty) {
        setError(t.profileErrorSurnameRequired);
        throw const _ProfileNameResolveException();
      }
      if (name.isEmpty) {
        setError(t.profileErrorNameRequired);
        throw const _ProfileNameResolveException();
      }
      return (surname: surname, name: name);
    }

    if (surname.isEmpty && name.isEmpty) {
      final oldFullName = fallbackFullName.trim();
      if (oldFullName.isEmpty) {
        setError(t.profileErrorFullNameRequired);
        throw const _ProfileNameResolveException();
      }
      return split(oldFullName);
    }

    if (surname.isEmpty && name.isNotEmpty) {
      return (surname: '', name: name);
    }

    if (surname.isNotEmpty && name.isEmpty) {
      return (surname: '', name: surname);
    }

    return (surname: surname, name: name);
  }

  static String buildFullName(_NameParts parts) {
    return [
      parts.surname,
      parts.name,
    ].where((e) => e.trim().isNotEmpty).join(' ').trim();
  }
}

class _ProfileNameResolveException implements Exception {
  const _ProfileNameResolveException();
}

class _Header extends StatelessWidget {
  const _Header({required this.status, required this.comment});
  final ProfileStatus status;
  final String? comment;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    String title;
    String subtitle;
    Color tone;

    switch (status) {
      case ProfileStatus.pending:
        title = t.profileStatusPendingUpper;
        subtitle = t.profileStatusPendingSubtitle;
        tone = kProfileStatusNeutral;
        break;
      case ProfileStatus.approved:
        title = t.profileStatusApprovedUpper;
        subtitle = t.profileStatusApprovedSubtitle;
        tone = BrandTheme.redTop;
        break;
      case ProfileStatus.rejected:
        title = t.profileStatusRejectedUpper;
        subtitle = (comment ?? '').trim().isEmpty
            ? t.profileStatusRejectedSubtitleDefault
            : comment!.trim();
        tone = kProfileStatusRejected;
        break;
      case ProfileStatus.draft:
        title = t.profileStatusDraftUpper;
        subtitle = t.profileStatusDraftSubtitle;
        tone = kProfileStatusNeutral;
        break;
    }

    if (_editV2) {
      final dot = switch (status) {
        ProfileStatus.approved => Tokens.success,
        ProfileStatus.pending => Tokens.warning,
        ProfileStatus.rejected => Tokens.danger,
        ProfileStatus.draft => Tokens.textTertiary,
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SettingsStatus(text: _sentenceCaseEdit(title), color: dot),
          const SizedBox(height: 6),
          Text(
            subtitle,
            style: AppText.small.copyWith(
              color: status == ProfileStatus.rejected
                  ? Tokens.text
                  : Tokens.textSecondary,
              height: 1.45,
            ),
          ),
        ],
      );
    }

    return _Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontWeight: FontWeight.w800,
              letterSpacing: 1.6,
              color: tone,
            ),
          ),
          const SizedBox(height: kGap8),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: kProfileHeaderSubtitleTextStyle,
          ),
        ],
      ),
    );
  }
}

String _sentenceCaseEdit(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return trimmed;
  final lower = trimmed.toLowerCase();
  return lower[0].toUpperCase() + lower.substring(1);
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    if (_editV2) {
      return Text(
        text.toUpperCase(),
        style: AppText.label.copyWith(color: Tokens.textTertiary),
      );
    }
    return Text(text, style: kProfileSectionTitleStyle);
  }
}

class _Row2 extends StatelessWidget {
  const _Row2({required this.left, required this.right});
  final Widget left;
  final Widget right;

  @override
  Widget build(BuildContext context) {
    final row = Row(
      children: [
        Expanded(child: left),
        const SizedBox(width: kGap12),
        Expanded(child: right),
      ],
    );
    if (!_editV2) return row;
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= MediaQuery.textScalerOf(context).scale(280)) {
          return row;
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [left, const SizedBox(height: 14), right],
        );
      },
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    super.key,
    required this.label,
    required this.controller,
    this.keyboardType,
    this.inputFormatters,
    this.maxLines = 1,
    this.readOnly = false,
    this.onTap,
  });

  final String label;
  final TextEditingController controller;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final int maxLines;
  final bool readOnly;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (_editV2) {
      return _StudioInput(
        label: label,
        child: TextField(
          textCapitalization: TextCapitalization.sentences,
          controller: controller,
          keyboardType: keyboardType,
          inputFormatters: inputFormatters,
          maxLines: maxLines,
          minLines: maxLines > 1 ? 3 : null,
          readOnly: readOnly,
          onTap: onTap,
          style: AppText.body.copyWith(
            color: context.studio.ink,
            fontSize: 15,
            fontWeight: FontWeight.w400,
          ),
          decoration: InputDecoration(
            hintText: readOnly
                ? (Localizations.localeOf(context).languageCode == 'ru'
                      ? 'дд.мм.гггг'
                      : 'dd.mm.yyyy')
                : maxLines == 1
                ? label
                : null,
            alignLabelWithHint: maxLines > 1,
            suffixIcon: readOnly && onTap != null
                ? const Icon(Icons.calendar_today_outlined, size: 18)
                : null,
          ),
        ),
      );
    }
    return TextField(
      textCapitalization: TextCapitalization.sentences,
      controller: controller,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      maxLines: maxLines,
      readOnly: readOnly,
      onTap: onTap,
      style: const TextStyle(color: kTextDark),
      decoration: profileFieldDecoration(label: label),
    );
  }
}

class _BrandedDialog extends StatelessWidget {
  const _BrandedDialog({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (_editV2) {
      return Dialog(
        backgroundColor: Tokens.bg,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tokens.radiusLg),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Padding(padding: const EdgeInsets.all(24), child: child),
        ),
      );
    }
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: kProfileDialogInsetPad,
      child: Container(
        padding: kProfileDialogPad,
        decoration: profileDialogDecoration(),
        child: child,
      ),
    );
  }
}

class _NetworkThumbImage extends StatelessWidget {
  const _NetworkThumbImage({
    required this.url,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
  });

  final String url;
  final BoxFit fit;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    const fallback = _EmptyProfileImagePlaceholder();
    final trimmedUrl = url.trim();

    if (trimmedUrl.isEmpty) return fallback;

    return CachedNetworkImage(
      imageUrl: trimmedUrl,
      fit: fit,
      alignment: alignment,
      memCacheWidth: 360,
      maxWidthDiskCache: 720,
      fadeInDuration: const Duration(milliseconds: 180),
      placeholder: (_, _) => Container(
        color: kSurfaceLoading,
        alignment: Alignment.center,
        child: const SizedBox(
          width: kProfileFallbackSpinnerSize,
          height: kProfileFallbackSpinnerSize,
          child: CircularProgressIndicator(
            strokeWidth: kProfileFallbackSpinnerStroke,
          ),
        ),
      ),
      errorWidget: (_, _, _) => fallback,
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (_editV2) return child;
    return Container(
      padding: kLoginCardPad,
      decoration: profileCardDecoration(),
      child: child,
    );
  }
}
