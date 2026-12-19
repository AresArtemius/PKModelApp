part of 'my_profile_edit_page.dart';

enum _StudioSection {
  basics(Icons.person_outline_rounded, 'Основное', 'Basics'),
  measurements(Icons.straighten_outlined, 'Параметры', 'Measurements'),
  portfolio(Icons.photo_library_outlined, 'Портфолио', 'Portfolio'),
  videos(Icons.movie_outlined, 'Видео', 'Videos'),
  about(Icons.edit_note_rounded, 'О себе и опыт', 'About & experience'),
  rates(Icons.account_balance_wallet_outlined, 'Ставки', 'Rates'),
  availability(Icons.calendar_month_outlined, 'Занятость', 'Availability');

  const _StudioSection(this.icon, this.ru, this.en);
  final IconData icon;
  final String ru;
  final String en;
  String title(bool russian) => russian ? ru : en;
}

class _StudioInput extends StatelessWidget {
  const _StudioInput({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.studio;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(13),
      borderSide: BorderSide(color: c.line),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w500,
            color: c.muted,
          ),
        ),
        const SizedBox(height: 7),
        Semantics(
          label: label,
          child: Theme(
            data: theme.copyWith(
              inputDecorationTheme: theme.inputDecorationTheme.copyWith(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 14,
                ),
                enabledBorder: border,
                disabledBorder: border,
                fillColor: c.dark ? c.veil : c.paper,
                focusedBorder: border.copyWith(
                  borderSide: BorderSide(color: c.accent, width: 1.5),
                ),
                hintStyle: TextStyle(
                  fontSize: 14,
                  color: c.muted,
                  fontWeight: FontWeight.w400,
                ),
              ),
            ),
            child: child,
          ),
        ),
      ],
    );
  }
}

extension _StudioEditor on _MyProfileEditPageState {
  StudioPalette get _colors => context.studio;
  bool get _ru => Localizations.localeOf(context).languageCode == 'ru';
  String _tr(String ru, String en) => _ru ? ru : en;
  String get _displayName {
    final name = [
      _nameC.text.trim(),
      _surnameC.text.trim(),
    ].where((v) => v.isNotEmpty).join(' ');
    return name.isEmpty ? _tr('Новая анкета', 'New profile') : name;
  }

  String get _rolesLabel => _effectiveProfileRoles
      .map((role) => _sentenceCaseEdit(_profileTypeLabel(_t, role)))
      .join(' · ');
  String get _heightLabel =>
      _usesPhysicalBasics && _intOrZero(_heightC.text) > 0
      ? '${_heightC.text} ${_tr("см", "cm")}'
      : '';
  String _plural(int n, String one, String few, String many) {
    if (n % 100 >= 11 && n % 100 <= 14) return many;
    return switch (n % 10) {
      1 => one,
      2 || 3 || 4 => few,
      _ => many,
    };
  }

  String get _facts {
    final age = _intOrZero(_ageC.text);
    return [
      if (_usesPhysicalBasics && age > 0)
        _ru ? '$age ${_plural(age, "год", "года", "лет")}' : '$age y.o.',
      if (_heightLabel.isNotEmpty) _heightLabel,
      if (_cityC.text.trim().isNotEmpty) _cityC.text.trim(),
    ].join(' · ');
  }

  TextStyle _type(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w500,
    double? spacing,
  }) => TextStyle(
    color: color ?? _colors.ink,
    fontSize: size,
    fontWeight: weight,
    height: size >= 22 ? 1.09 : 1.35,
    letterSpacing: spacing ?? (size >= 22 ? -0.045 * size : -0.12),
  );

  Widget _heading(String label, {double size = 24}) =>
      Text(label, style: _type(size, weight: FontWeight.w700));
  Widget _caption(String label) => Text(
    label,
    style: _type(13, color: _colors.muted, weight: FontWeight.w400),
  );
  Widget _button(
    String label,
    VoidCallback? onTap, {
    bool accent = false,
    IconData? icon,
    bool small = false,
  }) {
    final c = _colors;
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: accent ? c.accent : c.action,
        foregroundColor: c.paper,
        minimumSize: Size(0, small ? 40 : 48),
        padding: EdgeInsets.symmetric(
          horizontal: small ? 16 : 18,
          vertical: 10,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(small ? 28 : 15),
        ),
      ),
      onPressed: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (icon != null) ...[Icon(icon, size: 18), const SizedBox(width: 8)],
          Flexible(
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: small ? 13 : 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStudio(
    AppLocalizations t,
    MyProfileState base, {
    required bool isAdmin,
    required bool showDelete,
  }) {
    final isNew = widget.startBlank;
    final submit = isNew && !isAdmin;
    final primaryLabel = _isBusy
        ? _tr('Подождите…', 'Please wait…')
        : submit
        ? _tr('Отправить на модерацию', 'Submit for review')
        : _sentenceCaseEdit(t.profileSaveUpper);
    final VoidCallback? primary = _isBusy
        ? null
        : isAdmin
        ? () => _saveAdminProfile(base)
        : isNew
        ? () => _submitNew(base)
        : () => _saveExistingProfile(base);
    final c = _colors;
    final quality = _profileQuality();
    final status = isNew ? ProfileStatus.draft : base.status;
    final title = isNew
        ? _tr('Новая анкета', 'New profile')
        : _tr('Моя анкета', 'My profile');
    final eye = _tr('Предпросмотр анкеты', 'Preview profile');
    void preview() => _setPreview(true);

    Widget delete() => TextButton.icon(
      onPressed: _isBusy ? null : () => _confirmDeleteV2(base),
      style: TextButton.styleFrom(foregroundColor: c.muted),
      icon: const Icon(Icons.delete_outline_rounded, size: 18),
      label: Text(_sentenceCaseEdit(t.profileDeleteUpper)),
    );

    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final wide = box.maxWidth >= 970 && scale <= 1.25;
        final overview = !wide && _section == null;
        final selected = _section ?? _StudioSection.basics;
        final inside = _preview || (!wide && !overview);
        final newBasics = isNew && selected == _StudioSection.basics;
        void back() {
          if (_preview) {
            _setPreview(false);
          } else if (inside) {
            _openSection(null);
          } else {
            _leaveEditor();
          }
        }

        final backLabel = _preview
            ? _tr('Редактор', 'Edit')
            : inside
            ? _tr('Анкета', 'Profile')
            : _tr('Аккаунт', 'Account');
        final backButton = IconButton(
          onPressed: _isBusy ? null : back,
          tooltip: backLabel,
          icon: const Icon(Icons.arrow_back_rounded, size: 21),
        );
        final previewButton = IconButton(
          onPressed: preview,
          tooltip: eye,
          icon: const Icon(Icons.visibility_outlined, size: 20),
        );
        final topBar = Container(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          padding: const EdgeInsets.fromLTRB(2, 5, 14, 5),
          child: Row(
            children: [
              backButton,
              if (inside)
                Expanded(
                  child: Text(
                    backLabel,
                    style: _type(14, color: c.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              else
                Expanded(
                  child: LayoutBuilder(
                    builder: (_, space) => Row(
                      children: [
                        if (space.maxWidth >= 30)
                          Image.asset(
                            'assets/images/pk-logo-red-512.png',
                            width: 30,
                            height: 30,
                          ),
                        if (space.maxWidth >= 170 * scale) ...[
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              'PK MANAGEMENT',
                              style: _type(
                                12,
                                weight: FontWeight.w700,
                                spacing: 1.55,
                              ),
                              maxLines: 1,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (box.maxWidth < 900) const AppearanceButton(),
              if (inside && !_preview) previewButton,
              if (!inside && !submit)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * 0.42),
                  child: _button(
                    primaryLabel,
                    primary,
                    accent: true,
                    small: true,
                  ),
                ),
            ],
          ),
        );
        final statusNote = switch (status) {
          ProfileStatus.rejected =>
            (base.moderationComment ?? '').trim().isNotEmpty
                ? base.moderationComment!.trim()
                : t.profileStatusRejectedSubtitleDefault,
          ProfileStatus.pending => t.profileStatusPendingSubtitle,
          _ => null,
        };

        Widget content() {
          if (_preview) return _previewCard();
          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 24,
                  child: _scroll('nav', [
                    _identity(quality, compact: true),
                    if (_expanded) _tips(quality),
                    const SizedBox(height: 18),
                    _sections(selected),
                    if (showDelete) delete(),
                  ]),
                ),
                const SizedBox(width: 26),
                Expanded(
                  flex: 40,
                  child: _scroll(selected, [
                    _heading(selected.title(_ru)),
                    const SizedBox(height: 20),
                    if (statusNote != null) _notice(statusNote),
                    ..._fields(selected),
                    const SizedBox(height: 20),
                    _button(
                      submit || _isBusy
                          ? primaryLabel
                          : _tr('Сохранить изменения', 'Save changes'),
                      primary,
                    ),
                  ]),
                ),
                const SizedBox(width: 26),
                SizedBox(
                  width: (box.maxWidth * 0.30).clamp(280.0, 318.0),
                  child: Container(
                    padding: const EdgeInsets.only(left: 22),
                    decoration: BoxDecoration(
                      border: Border(left: BorderSide(color: c.line)),
                    ),
                    child: _scroll('live', [_previewCard()]),
                  ),
                ),
              ],
            );
          }
          if (!overview) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (newBasics)
                  _titleRow(title, status, small: true)
                else
                  _heading(selected.title(_ru)),
                const SizedBox(height: 16),
                ..._fields(selected),
                const SizedBox(height: 20),
                _button(
                  _tr('К разделам анкеты', 'All sections'),
                  () => _openSection(null),
                ),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _titleRow(title, status),
              const SizedBox(height: 16),
              _identity(quality),
              if (statusNote != null) ...[
                const SizedBox(height: 14),
                _notice(statusNote),
              ],
              _tips(quality),
              const SizedBox(height: 12),
              _sections(null),
              const SizedBox(height: 12),
              if (submit) ...[
                _button(primaryLabel, primary, accent: true),
                const SizedBox(height: 8),
              ],
              _button(eye, preview, icon: Icons.visibility_outlined),
              if (showDelete) delete(),
            ],
          );
        }

        return PopScope(
          // System back and the back gesture go through the same guard as
          // the arrow: unsaved changes are never dropped silently.
          canPop: !inside && !_hasUnsavedChanges,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) back();
          },
          child: Scaffold(
            backgroundColor: c.canvas,
            body: SafeArea(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: _preview
                        ? 520
                        : wide
                        ? 1376
                        : 570,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!wide || _preview)
                        topBar
                      else
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 18, 24, 18),
                          child: Row(
                            children: [
                              backButton,
                              Expanded(
                                child: _titleRow(title, status, wide: true),
                              ),
                              TextButton.icon(
                                onPressed: preview,
                                style: TextButton.styleFrom(
                                  foregroundColor: c.accent,
                                ),
                                icon: const Icon(
                                  Icons.visibility_outlined,
                                  size: 18,
                                ),
                                label: Text(_tr('Предпросмотр', 'Preview')),
                              ),
                            ],
                          ),
                        ),
                      if (_error != null)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: box.maxHeight * .22,
                          ),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: _notice(_error!, error: true),
                          ),
                        ),
                      Expanded(
                        child: wide && !_preview
                            ? Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 26,
                                ),
                                child: content(),
                              )
                            : _scroll(
                                _preview ? 'preview' : _section ?? 'overview',
                                [content()],
                                inset: 18,
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _scroll(Object id, List<Widget> children, {double inset = 0}) =>
      SingleChildScrollView(
        key: PageStorageKey(id),
        primary: false,
        padding: EdgeInsets.fromLTRB(inset, inset, inset, 24),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      );

  Widget _notice(String message, {bool error = false}) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _colors.accent.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(
            error ? Icons.error_outline_rounded : Icons.info_outline_rounded,
            size: 18,
            color: _colors.accent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message, style: _type(13, color: _colors.accent)),
          ),
        ],
      ),
    ),
  );

  Widget _titleRow(
    String title,
    ProfileStatus status, {
    bool small = false,
    bool wide = false,
  }) {
    final c = _colors;
    final (label, color) = switch (status) {
      ProfileStatus.draft => (_tr('Черновик', 'Draft'), c.muted),
      ProfileStatus.approved => (_tr('В каталоге', 'Published'), c.success),
      ProfileStatus.pending => (_tr('На модерации', 'In review'), c.amber),
      ProfileStatus.rejected => (_tr('Отклонено', 'Rejected'), c.accent),
    };
    return Wrap(
      alignment: wide ? WrapAlignment.start : WrapAlignment.spaceBetween,
      spacing: 10,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _heading(title, size: small ? 23 : 29),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .1),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.circle, size: 6, color: color),
              const SizedBox(width: 6),
              Flexible(
                child: Text(label, style: _type(12, color: color)),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _identity(_ProfileQuality quality, {bool compact = false}) {
    final c = _colors;
    final meter = InkWell(
      onTap: quality.missing.isEmpty ? null : _toggleTips,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: _caption(_tr('Заполнено', 'Complete'))),
                Text(
                  '${quality.percent}%',
                  style: _type(13, color: c.accent, weight: FontWeight.w700),
                ),
                if (quality.missing.isNotEmpty)
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    size: 18,
                    color: c.accent,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: quality.percent / 100,
              minHeight: 5,
              color: c.accent,
              backgroundColor: c.line,
              borderRadius: BorderRadius.circular(6),
            ),
          ],
        ),
      ),
    );
    final picture = Semantics(
      button: true,
      label: _tr('Изменить обложку', 'Change cover'),
      child: GestureDetector(
        onTap: () => _openSection(_StudioSection.portfolio),
        child: AspectRatio(
          aspectRatio: 3 / 4,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(compact ? 11 : 18),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _cover(),
                if (!compact)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor: c.paper,
                      child: Icon(
                        Icons.photo_camera_outlined,
                        color: c.ink,
                        size: 16,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (compact) {
      return Column(
        children: [
          Row(
            children: [
              SizedBox(width: 50, child: picture),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _displayName,
                      style: _type(15, weight: FontWeight.w600),
                    ),
                    _caption(_rolesLabel),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          meter,
        ],
      );
    }
    return Row(
      children: [
        Flexible(flex: 32, child: picture),
        const SizedBox(width: 16),
        Expanded(
          flex: 63,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _rolesLabel.toUpperCase(),
                style: _type(
                  11,
                  color: c.accent,
                  spacing: 1.15,
                  weight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 7),
              _heading(_displayName, size: 25),
              if (_facts.isNotEmpty) ...[
                const SizedBox(height: 7),
                _caption(_facts),
              ],
              const SizedBox(height: 8),
              meter,
            ],
          ),
        ),
      ],
    );
  }

  Widget _tips(_ProfileQuality quality) {
    if (quality.missing.isEmpty) return const SizedBox.shrink();
    final c = _colors;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Material(
        color: c.accent.withValues(alpha: c.dark ? 0.15 : .08),
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (final item in quality.tips.take(
              _expanded ? quality.tips.length : 1,
            ))
              InkWell(
                onTap: () => _openSection(item.section),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Icon(item.section.icon, color: c.accent, size: 17),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          item.section == _StudioSection.videos
                              ? _tr(
                                  'Добавить видеовизитку',
                                  'Add an introduction video',
                                )
                              : item.label,
                          style: _type(13, color: c.accent),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 17,
                        color: c.accent,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _summary(_StudioSection section) {
    final days = _unavailableDays.length;
    final hourly = _intOrZero(_minHourlyRateC.text);
    final rate = hourly > 0 ? hourly : _intOrZero(_minDailyFeeC.text);
    final unit = hourly > 0 ? _tr('ч', 'hr') : _tr('день', 'day');
    final amount = rate.toString().replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'),
      (m) => '${m[1]} ',
    );
    return switch (section) {
      _StudioSection.basics => _cityC.text.trim(),
      _StudioSection.measurements => _heightLabel,
      _StudioSection.portfolio => '',
      _StudioSection.videos => _videoCount > 0 ? '$_videoCount' : '',
      _StudioSection.about =>
        [
              _resumeC,
              if (_hasProfessionalInfoRole) ...[
                _experienceC,
                _skillsC,
                _genresC,
                _servicesC,
              ],
            ].any((v) => v.text.trim().isNotEmpty)
            ? _tr('Заполнено', 'Added')
            : '',
      _StudioSection.rates =>
        rate > 0 ? _tr('от $amount ₽/$unit', 'from ₽$amount/$unit') : '',
      _StudioSection.availability =>
        days == 0
            ? ''
            : _ru
            ? '$days ${_plural(days, "дата", "даты", "дат")}'
            : '$days ${days == 1 ? "day" : "days"}',
    };
  }

  Widget _sections(_StudioSection? selected) {
    final c = _colors;
    final compact = selected != null;
    final items = _StudioSection.values.where(
      (v) =>
          v != _StudioSection.measurements ||
          _usesPhysicalBasics ||
          _usesModelMeasurements,
    );
    Widget row(_StudioSection item) {
      final value = _summary(item);
      final active = selected == item;
      final thumbs = item == _StudioSection.portfolio && _photoCount > 0;
      return InkWell(
        key: ValueKey('studio-${item.name}'),
        onTap: () => _openSection(item),
        child: Container(
          constraints: BoxConstraints(minHeight: compact ? 48 : 49),
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 13,
            vertical: 8,
          ),
          child: Row(
            children: [
              Icon(item.icon, color: active ? c.accent : c.muted, size: 18),
              SizedBox(width: compact ? 7 : 10),
              Expanded(
                child: Text(
                  item.title(_ru),
                  style: _type(
                    compact ? 13 : 14,
                    weight: active || !compact
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: active ? c.accent : c.ink,
                  ),
                ),
              ),
              if (!compact) ...[
                const SizedBox(width: 6),
                if (thumbs)
                  for (int i = 0; i < 3 && i < _photoCount; i++)
                    Padding(
                      padding: const EdgeInsets.only(left: 3),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(5),
                        child: SizedBox(
                          width: 24,
                          height: 32,
                          child: _photoAt(i),
                        ),
                      ),
                    )
                else
                  Expanded(
                    child: Text(
                      value.isEmpty ? _tr('Добавить', 'Add') : value,
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _type(
                        13,
                        color: value.isEmpty ? c.accent : c.muted,
                        weight: FontWeight.w400,
                      ),
                    ),
                  ),
              ],
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right_rounded,
                color: active ? c.accent : c.muted,
                size: 17,
              ),
            ],
          ),
        ),
      );
    }

    return Material(
      color: c.dark ? c.veil : c.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: c.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final v in items) ...[
            if (v != items.first)
              Divider(
                height: 1,
                thickness: 1,
                color: c.line,
                indent: 14,
                endIndent: 14,
              ),
            row(v),
          ],
        ],
      ),
    );
  }

  List<Widget> _fields(_StudioSection section) {
    final t = _t;
    final professionalType = _professionalFieldsType;
    final locale = Localizations.localeOf(context);
    const gap = SizedBox(height: 16);
    switch (section) {
      case _StudioSection.basics:
        final roles = [
          Text(_tr('Роли', 'Roles'), style: _type(16, weight: FontWeight.w600)),
          const SizedBox(height: 12),
          _ProfileRolesSelector(
            key: _anchor('roles'),
            selected: _profileRoles,
            onChanged: _setProfileRoles,
          ),
        ];
        return [
          if (widget.startBlank)
            _notice(
              _tr(
                'Начните с имени и города. Затем выберите роли и заполните остальные разделы.',
                'Start with your name and city, then select your roles and complete the other sections.',
              ),
            )
          else ...[
            ...roles,
            gap,
          ],
          _Row2(
            left: _Field(label: t.profileSurname, controller: _surnameC),
            right: _Field(label: t.profileName, controller: _nameC),
          ),
          if (_usesPhysicalBasics) ...[
            gap,
            _Field(
              label: _birthDateFieldLabel(context),
              key: _anchor('age'),
              controller: _birthDateC,
              readOnly: true,
              onTap: _pickBirthDate,
            ),
          ],
          gap,
          _Row2(
            left: _StudioInput(
              label: t.profileCountry,
              child: SearchableChoiceField(
                hint: t.profileCountry,
                controller: _countryC,
                options: _countryOptions,
                onChanged: _onCountryChanged,
                flat: true,
              ),
            ),
            right: _StudioInput(
              label: t.profileCity,
              child: SearchableChoiceField(
                hint: t.profileCity,
                controller: _cityC,
                options: _cityOptions,
                enabled: _countryC.text.trim().isNotEmpty,
                flat: true,
              ),
            ),
          ),
          if (widget.startBlank) ...[gap, ...roles],
        ];
      case _StudioSection.measurements:
        return [
          _Field(
            label: t.profileHeightCm,
            key: _anchor('height'),
            controller: _heightC,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          ),
          if (_usesModelMeasurements) ...[
            gap,
            _Row2(
              left: _Field(
                label: t.profileBustCm,
                key: _anchor('bust'),
                controller: _bustC,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              right: _Field(
                label: t.profileWaistCm,
                key: _anchor('waist'),
                controller: _waistC,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
            ),
            const SizedBox(height: 18),
            _Row2(
              left: _Field(
                label: t.profileHipsCm,
                key: _anchor('hips'),
                controller: _hipsC,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
              right: _Field(
                label: t.profileShoeSize,
                key: _anchor('shoe_size'),
                controller: _shoeSizeC,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              ),
            ),
            const SizedBox(height: 18),
            _Row2(
              left: _StudioInput(
                label: t.profileEyeColor,
                child: SearchableChoiceField(
                  hint: t.profileEyeColor,
                  controller: _eyeColorC,
                  options: eyeColorOptions(locale),
                  flat: true,
                ),
              ),
              right: _StudioInput(
                label: t.profileHairColor,
                child: SearchableChoiceField(
                  hint: t.profileHairColor,
                  controller: _hairColorC,
                  options: hairColorOptions(locale),
                  flat: true,
                ),
              ),
            ),
          ],
        ];
      case _StudioSection.portfolio:
      case _StudioSection.videos:
        return _mediaFields(section == _StudioSection.videos);
      case _StudioSection.about:
        return [
          _Field(label: t.profileAboutHint, controller: _resumeC, maxLines: 7),
          if (_hasProfessionalInfoRole) ...[
            gap,
            _Field(
              label: _professionalExperienceLabel(t, professionalType),
              controller: _experienceC,
              maxLines: 4,
            ),
            const SizedBox(height: 18),
            _Row2(
              left: _Field(
                label: _professionalSkillsLabel(t, professionalType),
                controller: _skillsC,
                maxLines: 3,
              ),
              right: _Field(
                label: _professionalServicesLabel(t, professionalType),
                controller: _servicesC,
                maxLines: 3,
              ),
            ),
            const SizedBox(height: 18),
            _Row2(
              left: _Field(
                label: _professionalGenresLabel(t, professionalType),
                controller: _genresC,
                maxLines: 3,
              ),
              right:
                  _hasProfileRole(ProfessionalProfileType.photographer) ||
                      _hasProfileRole(ProfessionalProfileType.videographer)
                  ? _Field(
                      label: t.profileEquipment,
                      controller: _equipmentC,
                      maxLines: 3,
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ];
      case _StudioSection.rates:
        return [
          _caption(
            _tr(
              'Минимальные ставки в рублях. Поля можно оставить пустыми.',
              'Minimum rates in roubles. Both fields are optional.',
            ),
          ),
          gap,
          _Row2(
            left: _Field(
              label: t.profileMinHourlyRate,
              controller: _minHourlyRateC,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            ),
            right: _Field(
              label: t.profileMinDailyFee,
              controller: _minDailyFeeC,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            ),
          ),
        ];
      case _StudioSection.availability:
        return [
          _caption(
            _tr(
              'Отметьте дни, когда вы недоступны для съёмок.',
              'Select the days you are unavailable.',
            ),
          ),
          gap,
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: BrandCalendar(
                selectionMode: BrandCalendarSelectionMode.multiple,
                selectedDates: _unavailableDays,
                allowPastDates: false,
                allowPreviousMonths: false,
                onDateToggled: _toggleUnavailableDay,
                flat: true,
              ),
            ),
          ),
        ];
    }
  }

  List<Widget> _mediaFields(bool video) {
    final hasMedia = video
        ? _videoCount + _pendingVideoUrls.length > 0
        : _photoCount + _pendingPhotoUrls.length > 0;
    return [
      if (!video && _photoCount > 0) ...[
        Text(
          _tr('Обложка', 'Cover'),
          style: _type(16, weight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        Align(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 252),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: AspectRatio(aspectRatio: 3 / 4, child: _cover()),
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
      if (!hasMedia) ...[
        Material(
          color: _colors.veil,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: _isBusy
                ? null
                : video
                ? _pickVideo
                : _pickPhotos,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 20),
              child: Column(
                children: [
                  Icon(
                    video
                        ? Icons.videocam_outlined
                        : Icons.add_photo_alternate_outlined,
                    color: _colors.accent,
                    size: 32,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    video
                        ? _tr('Видеовизитка', 'Introduction video')
                        : _tr('Обложка', 'Cover'),
                    style: _type(17, weight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
      ],
      _caption(
        !hasMedia
            ? (video
                  ? _tr(
                      'Коротко представьтесь и расскажите об опыте съёмок.',
                      'Introduce yourself and describe your experience.',
                    )
                  : _tr(
                      'Первое фото станет обложкой. Его можно заменить позже.',
                      'Your first photo becomes the cover. You can change it later.',
                    ))
            : video
            ? _tr(
                'Нажмите на значок хлопушки, чтобы выбрать шоурил.',
                'Tap the clapperboard to select your showreel.',
              )
            : _tr(
                'Нажмите на фото для просмотра. Звёздочкой выберите обложку в каталоге.',
                'Tap a photo to view it. Use the star to choose the catalogue cover.',
              ),
      ),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: _isBusy
            ? null
            : video
            ? _pickVideo
            : _pickPhotos,
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
        icon: Icon(
          video
              ? Icons.video_call_outlined
              : Icons.add_photo_alternate_outlined,
          size: 20,
        ),
        label: Text(
          _sentenceCaseEdit(
            video ? _t.profileAddVideoUpper : _t.profileAddPhotoUpper,
          ),
        ),
      ),
      if (hasMedia) ...[
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, box) {
            final minTile = MediaQuery.textScalerOf(context).scale(112);
            final columns = (box.maxWidth / minTile).floor().clamp(1, 3);
            final thumbSize = (box.maxWidth - kGap10 * (columns - 1)) / columns;
            if (video) {
              return _VideoThumbRow(
                wrap: true,
                size: thumbSize,
                urls: _videoUrls,
                previewUrls: _videoPreviewUrls,
                categoryLabels: _videoCategoryLabels,
                showreelUrl: _showreelUrl,
                pendingUrls: _pendingVideoUrls,
                pendingPreviewUrls: _pendingVideoPreviewUrls,
                pendingCategoryLabels: _pendingVideoCategoryLabels,
                pendingShowreelUrl: _pendingShowreelUrl,
                files: _pickedVideos,
                fileCategoryLabels: _pickedVideoCategoryLabels,
                pickedShowreelIndex: _pickedShowreelVideoIndex,
                onRemove: _removeVideoAt,
                onMakeShowreel: _makeShowreelVideoAt,
                onChangeCategory: _changeVideoCategory,
              );
            }
            return _ThumbRow(
              wrap: true,
              size: thumbSize,
              urls: _photoUrls,
              categoryLabels: _photoCategoryLabels,
              coverUrl: _coverPhotoUrl,
              coverAlignment: _coverFocalAlignment(
                _coverPhotoFocalX,
                _coverPhotoFocalY,
              ),
              pendingUrls: _pendingPhotoUrls,
              pendingCategoryLabels: _pendingPhotoCategoryLabels,
              pendingCoverUrl: _pendingCoverPhotoUrl,
              pendingCoverAlignment: _coverFocalAlignment(
                _pendingCoverPhotoFocalX,
                _pendingCoverPhotoFocalY,
              ),
              files: _pickedPhotos,
              fileCategoryLabels: _pickedPhotoCategoryLabels,
              pickedCoverIndex: _pickedCoverPhotoIndex,
              onRemove: _removePhotoAt,
              onMakeCover: _makeCoverPhotoAt,
              onChangeCategory: _changePhotoCategory,
            );
          },
        ),
      ],
    ];
  }

  // Pending moderation stays in the editor grid, not the catalogue preview.
  int get _photoCount => _photoUrls.length + _pickedPhotos.length;
  int get _videoCount => _videoUrls.length + _pickedVideos.length;
  Widget _photoAt(int i) => i < _photoUrls.length
      ? _NetworkThumbImage(url: _photoUrls[i])
      : _PickedXFileImage(file: _pickedPhotos[i - _photoUrls.length]);

  Widget _cover() {
    final picked =
        _pickedCoverPhotoIndex ??
        (_photoUrls.isEmpty && _pickedPhotos.isNotEmpty ? 0 : null);
    if (picked != null && picked >= 0 && picked < _pickedPhotos.length) {
      return _PickedXFileImage(
        file: _pickedPhotos[picked],
        alignment: _coverFocalAlignment(
          _pendingCoverPhotoFocalX,
          _pendingCoverPhotoFocalY,
        ),
      );
    }
    if (_photoUrls.isNotEmpty) {
      return _NetworkThumbImage(
        url: _coverPhotoUrl.isEmpty ? _photoUrls.first : _coverPhotoUrl,
        alignment: _coverFocalAlignment(_coverPhotoFocalX, _coverPhotoFocalY),
      );
    }
    return ColoredBox(
      color: _colors.veil,
      child: Center(
        child: Icon(
          Icons.person_outline_rounded,
          color: _colors.muted,
          size: 32,
        ),
      ),
    );
  }

  Widget _previewTile(int i, {required bool video}) {
    final urls = video ? _videoUrls : _photoUrls;
    final files = video ? _pickedVideos : _pickedPhotos;
    final url = i < urls.length ? urls[i] : null;
    final file = url == null ? files[i - urls.length] : null;
    final poster = i < _videoPreviewUrls.length ? _videoPreviewUrls[i] : '';
    return Semantics(
      label: video
          ? _tr('Открыть видео', 'Play video')
          : _tr('Открыть фото', 'Open photo'),
      button: true,
      child: GestureDetector(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => video
                ? _VideoViewerPage(url: url, file: file)
                : _PickedPhotoViewerPage(url: url, file: file),
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: 3 / 4,
            child: video
                ? ColoredBox(
                    color: _colors.veil,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (poster.isNotEmpty) _NetworkThumbImage(url: poster),
                        const Center(
                          child: CircleAvatar(
                            radius: 17,
                            backgroundColor: Colors.black54,
                            child: Icon(
                              Icons.play_arrow_rounded,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : _photoAt(i),
          ),
        ),
      ),
    );
  }

  Widget _previewCard() {
    final c = _colors;
    final labels = [
      _tr('Фото $_photoCount', 'Photos $_photoCount'),
      _tr('Видео $_videoCount', 'Videos $_videoCount'),
      _tr('Опыт', 'Experience'),
    ];
    final info = [
      (_tr('О себе', 'About'), _resumeC.text),
      if (_hasProfessionalInfoRole) ...[
        (
          _professionalExperienceLabel(_t, _professionalFieldsType),
          _experienceC.text,
        ),
        (_professionalSkillsLabel(_t, _professionalFieldsType), _skillsC.text),
        (
          _professionalServicesLabel(_t, _professionalFieldsType),
          _servicesC.text,
        ),
        (_professionalGenresLabel(_t, _professionalFieldsType), _genresC.text),
        if (_hasProfileRole(ProfessionalProfileType.photographer) ||
            _hasProfileRole(ProfessionalProfileType.videographer))
          (_t.profileEquipment, _equipmentC.text),
      ],
    ].where((v) => v.$2.trim().isNotEmpty);
    final video = _previewTab == 1;
    final count = video ? _videoCount : _photoCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          _tr('КАК ВЫГЛЯДИТ АНКЕТА', 'PROFILE PREVIEW'),
          style: _type(
            11,
            color: c.muted,
            weight: FontWeight.w600,
            spacing: 1.4,
          ),
        ),
        const SizedBox(height: 14),
        ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: AspectRatio(aspectRatio: 3 / 4, child: _cover()),
        ),
        const SizedBox(height: 16),
        _heading(_displayName, size: 23),
        const SizedBox(height: 9),
        _caption([_rolesLabel, if (_facts.isNotEmpty) _facts].join(' · ')),
        const SizedBox(height: 14),

        Wrap(
          spacing: 18,
          children: [
            for (int i = 0; i < labels.length; i++)
              Semantics(
                selected: i == _previewTab,
                button: true,
                child: InkWell(
                  key: ValueKey('preview-$i'),
                  onTap: () => _selectPreviewTab(i),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: i == _previewTab
                              ? c.accent
                              : Colors.transparent,
                          width: 2,
                        ),
                      ),
                    ),
                    child: Text(
                      labels[i],
                      style: _type(
                        14,
                        weight: FontWeight.w600,
                        color: i == _previewTab ? c.ink : c.muted,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (_previewTab == 2) ...[
          if (info.isEmpty)
            _caption(_tr('Опыт пока не указан', 'No experience added yet')),
          for (final (label, value) in info) ...[
            _caption(label),
            const SizedBox(height: 6),
            Text(value.trim(), style: _type(15, weight: FontWeight.w400)),
            const SizedBox(height: 14),
          ],
        ] else if (count == 0)
          _caption(
            video
                ? _tr('Пока нет видео', 'No videos yet')
                : _tr('Пока нет фото', 'No photos yet'),
          )
        else
          LayoutBuilder(
            builder: (_, box) => Wrap(
              spacing: 9,
              runSpacing: 9,
              children: [
                for (int i = 0; i < count; i++)
                  SizedBox(
                    width: (box.maxWidth - 18) / 3,
                    child: _previewTile(i, video: video),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
