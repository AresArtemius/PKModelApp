import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/admin_dashboard_counts_provider.dart';
import '../../core/router.dart';
import '../../core/supabase_compat.dart';
import '../../core/supabase_provider.dart';
import '../../ui/brand/appearance_button.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';
import '../castings/casting_project_stage.dart';
import '../castings/casting_reference_media.dart';
import '../castings/casting_requirements_editor.dart';
import '../castings/castings_provider.dart';
import '../profile/publication_service.dart';
import 'admin_shell_v2.dart';
import 'casting_draft.dart';
import 'selection_providers.dart';

part 'casting_editor_widgets.dart';

class CastingEditorStudio extends ConsumerStatefulWidget {
  const CastingEditorStudio({super.key, this.castingId});
  final String? castingId;
  @override
  ConsumerState<CastingEditorStudio> createState() => _EditorState();
}

enum _Screen { overview, form, preview }

class _EditorState extends ConsumerState<CastingEditorStudio> {
  final requirements = GlobalKey<CastingRequirementsEditorState>();
  late final CastingEditorExit exit;
  late final CastingEditorSession session;
  late CastingDraft original, draft;
  CastingDraft? snapshot;
  late _Screen screen;
  int step = 0;
  bool loading = false,
      saving = false,
      picking = false,
      saved = false,
      rolesDirty = false;
  bool conflict = false, submittedTitle = false;
  Object? failure;
  Future<bool>? _asking;
  bool get editing => widget.castingId != null;
  bool get ru => Localizations.localeOf(context).languageCode == 'ru';
  StudioPalette get c => context.studio;
  bool get busy => picking || saving;
  bool get dirty => rolesDirty || draft.differsFrom(original);
  bool get form => screen == _Screen.form;
  bool get preview => screen == _Screen.preview;
  bool get canPreview =>
      !preview && (!editing || !form) && !(form && step == 2 && rolesDirty);
  String get back => ru ? 'Назад' : 'Back';
  String get review => ru ? 'Сверить требования' : 'Review requirements';
  String get previewLabel => ru ? 'Предпросмотр' : 'Preview';
  String get stage => castingProjectStageLabel(context, draft.stage);
  String get header => preview
      ? previewLabel
      : editing
      ? (form
            ? sections[step]
            : ru
            ? 'Редактор кастинга'
            : 'Casting editor')
      : ru
      ? 'Новый кастинг'
      : 'New casting';
  List<String> get sections => [
    ru ? 'О проекте' : 'Project',
    ru ? 'Гонорар и права' : 'Fee and rights',
    ru ? 'Требования к участникам' : 'Participant requirements',
    ru ? 'Даты и этап' : 'Dates and stage',
  ];

  @override
  void initState() {
    super.initState();
    exit = ref.read(castingEditorExitProvider)..confirm = _confirmExit;
    session = CastingEditorSession(
      ref.read(supabaseProvider),
      id: widget.castingId,
    );
    original = CastingDraft();
    draft = original.copy();
    screen = editing ? _Screen.overview : _Screen.form;
    if (editing) _load();
  }

  @override
  void dispose() {
    if (exit.confirm == _confirmExit) exit.confirm = null;
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      failure = null;
    });
    try {
      final data = await session.load();
      if (!mounted) return;
      setState(() {
        original = data;
        draft = original.copy();
        screen = _Screen.overview;
        conflict = false;
        snapshot = null;
      });
    } catch (e) {
      if (!mounted) return;
      if (conflict) {
        // Reload is optional: don't hide the local copy if the network fails.
        _message(
          ru
              ? 'Не удалось обновить. Черновик сохранён на экране.'
              : 'Reload failed. Your draft is still open.',
        );
      } else {
        setState(() => failure = e);
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<bool> _ask(String title, String message, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(ru ? 'Продолжить работу' : 'Keep editing'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action, style: TextStyle(color: c.accent)),
            ),
          ],
        ),
      ) ??
      false;

  Future<bool> _confirmExit() async {
    if (saved || !mounted) return true;
    if (busy) return false;
    if (!dirty) return true;
    return _asking ??= _ask(
      ru ? 'Выйти из редактора?' : 'Leave the editor?',
      ru
          ? 'Несохранённые изменения будут потеряны.'
          : 'Unsaved changes will be lost.',
      ru ? 'Выйти без сохранения' : 'Discard changes',
    ).whenComplete(() => _asking = null);
  }

  void _leave() {
    if (context.canPop()) {
      context.pop(saved ? true : null);
    } else {
      final from = GoRouterState.of(context).uri.queryParameters['from'];
      context.go(switch (from) {
        'admin' => Routes.admin,
        'admin_castings' => Routes.adminCastings,
        _ => Routes.castings,
      });
    }
  }

  void _go(_Screen target, [int? index]) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      if (target == _Screen.form && editing) snapshot = draft.copy();
      if (index != null) step = index;
      screen = target;
      rolesDirty = false;
      submittedTitle = false;
    });
  }

  Future<void> _back({bool cancel = false}) async {
    if (busy) return;
    if (preview) {
      _go(editing ? _Screen.overview : _Screen.form);
    } else if (editing && form) {
      if (!cancel && (rolesDirty || draft.differsFrom(snapshot!))) {
        if (!await _ask(
              ru ? 'Отменить правки раздела?' : 'Discard section changes?',
              ru
                  ? 'Остальные разделы не изменятся.'
                  : 'Other sections will not change.',
              ru ? 'Отменить правки' : 'Discard',
            ) ||
            !mounted) {
          return;
        }
      }
      draft = snapshot!;
      _go(_Screen.overview);
    } else if (!editing && step > 0) {
      if (rolesDirty &&
          (!await _ask(
                ru ? 'Вернуться назад?' : 'Go back?',
                ru
                    ? 'Неподтверждённые условия будут потеряны.'
                    : 'Unconfirmed requirements will be discarded.',
                ru ? 'Вернуться' : 'Go back',
              ) ||
              !mounted)) {
        return;
      }
      _go(_Screen.form, step - 1);
    } else {
      _leave();
    }
  }

  void _next() {
    if (editing) {
      _go(_Screen.overview);
    } else if (step == 3) {
      _go(_Screen.preview);
    } else {
      _go(_Screen.form, step + 1);
    }
  }

  void _advance() {
    if (busy) return;
    if (form) {
      if (step == 0 && draft.title.trim().isEmpty) {
        setState(() => submittedTitle = true);
      } else if (step == 2) {
        requirements.currentState!.confirm();
      } else {
        _next();
      }
    } else if (draft.title.trim().isEmpty) {
      _go(_Screen.form, 0);
    } else if (!draft.verified) {
      _go(_Screen.form, 2);
    } else if (preview) {
      _save();
    } else {
      _go(_Screen.preview);
    }
  }

  String _error(Object e) {
    if (e is PostgrestException) {
      if (e.message == 'casting_not_found') {
        return ru
            ? 'Кастинг больше не доступен.'
            : 'Casting no longer available.';
      }
      if (e.code == '42501') {
        return ru
            ? 'Нужны права администратора.'
            : 'Administrator access required.';
      }
      if (e.code == 'PGRST202' ||
          e.code == '42883' ||
          SupabaseCompat.isMissingColumn(e, 'casting_requirements')) {
        return ru
            ? 'Сначала обновите схему кастингов в Supabase.'
            : 'Update the Supabase casting schema first.';
      }
    }
    if (e is FormatException) {
      return ru
          ? 'Не удалось прочитать все поля. Изменения заблокированы.'
          : 'Cannot read all fields. Editing is disabled.';
    }
    if (failure != null) {
      return ru ? 'Не удалось загрузить кастинг.' : 'Could not load casting.';
    }
    return ru
        ? 'Сохранение не подтверждено. Проверьте соединение и список кастингов.'
        : 'Save not confirmed. Check your connection and casting list.';
  }

  void _message(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _save() async {
    if (busy || conflict || saved) return;
    setState(() => saving = true);
    try {
      await session.save(draft);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        conflict =
            e is PostgrestException && e.message == 'casting_edit_conflict';
      });
      if (!conflict) _message(_error(e));
      return;
    }
    if (!mounted) return;
    saved = true;
    ref
      ..invalidate(castingsProvider)
      ..invalidate(publicationOptionsProvider)
      ..invalidate(myCastingResponseStatusesProvider)
      ..invalidate(actionableCastingsCountProvider)
      ..invalidate(adminSelectionListProvider)
      ..invalidate(adminSelectionCountProvider)
      ..invalidate(adminDashboardCountsProvider);
    _message(
      editing
          ? (ru ? 'Изменения сохранены' : 'Changes saved')
          : (ru ? 'Кастинг опубликован' : 'Casting published'),
    );
    _leave();
  }

  Future<void> _pick() async {
    if (busy) return;
    setState(() => picking = true);
    try {
      final refs = await pickCastingReferenceMedia();
      if (mounted) setState(() => draft.pending.addAll(refs));
    } catch (_) {
      if (mounted) {
        _message(ru ? 'Не удалось добавить файлы.' : 'Could not add files.');
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  String get primary {
    if (preview && conflict) {
      return ru ? 'Загрузить актуальную версию' : 'Reload latest version';
    }
    if (form) {
      if (step == 2) return ru ? 'Подтвердить' : 'Confirm';
      if (editing) return ru ? 'Готово' : 'Done';
      if (step == 3) return previewLabel;
      return ru ? 'Далее' : 'Next';
    }
    if (draft.title.trim().isEmpty) {
      return ru ? 'Указать название' : 'Enter title';
    }
    if (!draft.verified) return review;
    if (!preview) return ru ? 'Проверить изменения' : 'Review changes';
    if (!editing) return ru ? 'Опубликовать' : 'Publish';
    if (!dirty) return ru ? 'К редактированию' : 'Back to editor';
    return ru ? 'Сохранить изменения' : 'Save changes';
  }

  Widget _toolbar(bool wide) {
    final root = !preview && (editing ? !form : step == 0);
    final from = GoRouterState.of(context).uri.queryParameters['from'];
    final label = !root
        ? back
        : from == 'admin'
        ? (ru ? 'Админка' : 'Admin')
        : (ru ? 'Кастинги' : 'Castings');
    return Row(
      children: [
        Expanded(
          child: Align(
            alignment: wide ? Alignment.centerRight : Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: c.accent,
                padding: EdgeInsets.zero,
                textStyle: AppText.smallStrong.copyWith(fontSize: 15),
              ),
              onPressed: busy ? null : () => _back(),
              icon: const Icon(Icons.arrow_back_rounded, size: 20),
              label: Text(label, overflow: TextOverflow.ellipsis, maxLines: 1),
            ),
          ),
        ),
        if (!loading && failure == null && canPreview)
          IconButton(
            tooltip: previewLabel,
            onPressed: busy ? null : () => _go(_Screen.preview),
            icon: Icon(Icons.visibility_outlined, color: c.ink),
          ),
        if (MediaQuery.sizeOf(context).width < 900) const AppearanceButton(),
      ],
    );
  }

  Widget _footer() {
    final secondary = form && (editing || step > 0);
    final narrow =
        MediaQuery.textScalerOf(context).scale(16) > 19 ||
        MediaQuery.sizeOf(context).width < 360;
    final check = preview || form && (editing || step == 2);
    final action = FilledButton(
      key: const ValueKey('casting-primary'),
      style: FilledButton.styleFrom(
        backgroundColor: c.action,
        foregroundColor: c.paper,
        minimumSize: const Size(0, 52),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      onPressed: busy
          ? null
          : preview && conflict
          ? _reload
          : preview && editing && !dirty
          ? () => _go(_Screen.overview)
          : _advance,
      child: saving
          ? const SizedBox.square(
              dimension: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    primary,
                    textAlign: TextAlign.center,
                    style: AppText.button.copyWith(
                      color: c.paper,
                      fontSize: 15,
                    ),
                  ),
                ),
                if (!narrow) ...[
                  const SizedBox(width: 8),
                  Icon(
                    check
                        ? Icons.check_rounded
                        : form
                        ? Icons.arrow_forward_rounded
                        : Icons.visibility_outlined,
                    size: 19,
                  ),
                ],
              ],
            ),
    );
    final cancel = OutlinedButton(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 52),
        side: BorderSide(color: c.line),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      onPressed: busy ? null : () => _back(cancel: true),
      child: Text(
        editing ? (ru ? 'Отмена' : 'Cancel') : back,
        textAlign: TextAlign.center,
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: !secondary
          ? action
          : narrow
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [action, const SizedBox(height: 6), cancel],
            )
          : Row(
              children: [
                Expanded(flex: 2, child: cancel),
                const SizedBox(width: 10),
                Expanded(flex: 3, child: action),
              ],
            ),
    );
  }

  Widget _form() {
    final heading = AppText.h2.copyWith(
      color: c.ink,
      letterSpacing: -.45,
      fontSize: 20,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!editing) ...[
          Row(
            children: [
              for (int i = 0; i < 4; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Expanded(
                  child: Container(
                    height: 4,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: i <= step ? c.accent : c.line,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              Expanded(child: Text(sections[step], style: heading)),
              const SizedBox(width: 8),
              Text(
                ru ? '${step + 1} из 4' : '${step + 1} of 4',
                style: AppText.smallStrong.copyWith(color: c.accent),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ] else if (draft.title.trim().isNotEmpty) ...[
          Text(draft.title, style: AppText.body.copyWith(color: c.muted)),
          const SizedBox(height: 20),
        ],
        ...switch (step) {
          0 => [
            _field(
              ru ? 'Название кастинга' : 'Casting title',
              draft.title,
              (v) => setState(() {
                draft.title = v;
                submittedTitle = false;
              }),
            ),
            _field(
              ru ? 'Описание проекта' : 'Project description',
              draft.description,
              (v) => draft.description = v,
              3,
            ),
            _field(
              ru ? 'Дополнительная информация' : 'Additional information',
              draft.extra,
              (v) => draft.extra = v,
              2,
            ),
            const SizedBox(height: 8),
            Text(
              ru ? 'Референсы' : 'References',
              style: AppText.bodyStrong.copyWith(color: c.ink),
            ),
            const SizedBox(height: 10),
            _Gallery(
              draft: draft,
              pick: _pick,
              picking: picking,
              changed: () => setState(() {}),
            ),
          ],
          1 => [
            _field(ru ? 'Гонорар' : 'Fee', draft.fee, (v) => draft.fee = v),
            _field(
              ru ? 'Права на материалы' : 'Usage rights',
              draft.rights,
              (v) => draft.rights = v,
              4,
            ),
          ],
          2 => [
            if (!draft.verified || rolesDirty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  ru
                      ? 'Сверьте требования с описанием.'
                      : 'Check requirements against the brief.',
                  style: AppText.smallStrong.copyWith(color: c.accent),
                ),
              ),
            CastingRequirementsEditor(
              key: requirements,
              description: draft.briefText,
              initial: draft.roles ?? const [],
              unrestricted: draft.roles?.isEmpty == true,
              onChange: () {
                if (!rolesDirty) setState(() => rolesDirty = true);
              },
              onConfirm: (value) {
                draft.confirm(value);
                _next();
              },
            ),
            Text(
              ru
                  ? 'Пожелания не мешают отклику. Все обязательные параметры должны совпасть в рамках одной роли.'
                  : 'Preferences do not block applications. Mandatory conditions must match within one role.',
              style: AppText.small.copyWith(color: c.muted),
            ),
          ],
          _ => [_Schedule(draft: draft)],
        },
      ],
    );
  }

  Widget _field(
    String label,
    String text,
    ValueChanged<String> change, [
    int lines = 1,
  ]) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(15),
      borderSide: BorderSide(color: c.line),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextFormField(
        key: ValueKey((step, label)),
        initialValue: text,
        onChanged: change,
        style: AppText.body.copyWith(color: c.ink, height: 1.38),
        minLines: lines,
        maxLines: lines == 1 ? 1 : null,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: lines == 1
            ? TextInputAction.next
            : TextInputAction.newline,
        decoration: InputDecoration(
          labelText:
              lines == 2 && MediaQuery.textScalerOf(context).scale(16) > 19
              ? (ru ? 'Доп. информация' : 'Additional info')
              : label,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          labelStyle: AppText.body.copyWith(color: c.muted),
          floatingLabelStyle: AppText.bodyStrong.copyWith(color: c.muted),
          errorText: step == 0 && lines == 1 && submittedTitle
              ? (ru ? 'Укажите название' : 'Enter a title')
              : null,
          filled: true,
          fillColor: c.dark ? c.veil : c.paper,
          alignLabelWithHint: true,
          contentPadding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: c.accent, width: 1.4),
          ),
        ),
      ),
    );
  }

  Widget _summary() {
    final count = draft.existing.length + draft.pending.length;
    final dates = _dateText(context, draft.dates);
    final brief = draft.description.split(' · ').first.trim();
    final roles = draft.roles ?? const [];
    final unrestricted = ru ? 'Без ограничений' : 'No restrictions';
    final values = [
      if (count > 0)
        [
          ru ? 'Референсы: $count' : 'References: $count',
          if (brief.isNotEmpty) brief,
        ].join(' · ')
      else
        ru ? 'Описание и референсы' : 'Description and references',
      draft.fee.trim().isNotEmpty
          ? draft.fee
          : ru
          ? 'Не указан'
          : 'Not specified',
      !draft.verified
          ? (ru ? 'Нужно сверить условия' : 'Review needed')
          : roles.isEmpty
          ? unrestricted
          : '${roles.map((r) => r.name).join(', ')} · ${ru ? 'Подтверждено' : 'Confirmed'}',
      '$dates · $stage',
    ];
    const icons = [
      Icons.article_outlined,
      Icons.payments_outlined,
      Icons.tune_rounded,
      Icons.calendar_today_outlined,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Cover(draft: draft),
        const SizedBox(height: 12),
        if (preview &&
            editing &&
            (draft.title.trim() != original.title.trim() ||
                draft.stage == CastingProjectStage.completed &&
                    original.stage != draft.stage))
          Text(
            ru
                ? 'При смене названия или завершении проекта разрешение на анонс в ленте сбрасывается.'
                : 'Renaming or completing a project resets permission to announce it in the feed.',
            style: AppText.small.copyWith(color: c.accent),
          ),
        for (final i in preview ? [1, 0, 2, 3] : [0, 1, 2, 3]) ...[
          if (!preview)
            InkWell(
              key: ValueKey('casting-section-$i'),
              onTap: () => _go(_Screen.form, i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 17),
                child: Row(
                  children: [
                    Icon(icons[i], size: 22, color: c.accent),
                    const SizedBox(width: 15),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            sections[i],
                            style: AppText.bodyStrong.copyWith(
                              color: c.ink,
                              letterSpacing: -.25,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            values[i],
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: AppText.small.copyWith(
                              color: i == 2 && !draft.verified
                                  ? c.accent
                                  : c.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(Icons.chevron_right_rounded, size: 22, color: c.muted),
                  ],
                ),
              ),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    sections[i],
                    style: AppText.bodyStrong.copyWith(color: c.ink),
                  ),
                ),
                IconButton(
                  tooltip: '${ru ? 'Изменить' : 'Edit'}: ${sections[i]}',
                  onPressed: () => _go(_Screen.form, i),
                  icon: Icon(Icons.edit_outlined, color: c.accent, size: 19),
                ),
              ],
            ),
            if (i == 2 && roles.isNotEmpty)
              CastingRequirementsView(roles: roles),
            for (final line in switch (i) {
              0 => [
                if (draft.title.trim().isNotEmpty) draft.title,
                draft.description,
                draft.extra,
              ],
              1 => [values[i], draft.rights],
              2 => [if (roles.isEmpty || !draft.verified) values[i]],
              _ => [values[i]],
            })
              if (line.trim().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    line.trim(),
                    style: AppText.body.copyWith(color: c.ink),
                  ),
                ),
            if (i == 0 && count > 0) _Gallery(draft: draft),
            const SizedBox(height: 8),
          ],
          Divider(color: c.line, height: 1),
        ],
      ],
    );
  }

  Future<void> _reload() async {
    if (await _ask(
          ru ? 'Загрузить новую версию?' : 'Load the latest version?',
          ru
              ? 'Ваши несохранённые правки будут заменены.'
              : 'This replaces your unsaved changes.',
          ru ? 'Загрузить' : 'Reload',
        ) &&
        mounted) {
      await _load();
    }
  }

  Widget _body(bool wide) {
    if (loading) return const Center(child: CircularProgressIndicator());
    if (failure != null) {
      return Center(
        child: SingleChildScrollView(
          child: Column(
            children: [
              Text(
                _error(failure!),
                textAlign: TextAlign.center,
                style: AppText.body.copyWith(color: c.ink),
              ),
              TextButton(
                onPressed: _load,
                child: Text(ru ? 'Повторить' : 'Retry'),
              ),
            ],
          ),
        ),
      );
    }
    final content = form ? _form() : _summary();
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxHeight < 380;
        final split = box.maxWidth >= 820 && form;
        final scroll = SingleChildScrollView(
          key: ValueKey((screen, step)),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.only(top: 6, bottom: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!wide) ...[
                Text(
                  header,
                  style: AppText.h1.copyWith(
                    color: c.ink,
                    fontSize: 27,
                    letterSpacing: -1,
                  ),
                ),
                const SizedBox(height: 20),
              ],
              if (conflict) ...[
                Text(
                  ru
                      ? 'Этот кастинг уже изменили. Ваши правки остались в черновике.'
                      : 'This casting has changed. Your edits are still in this draft.',
                  style: AppText.smallStrong.copyWith(color: c.accent),
                ),
                if (!preview)
                  TextButton(
                    onPressed: _reload,
                    child: Text(
                      ru
                          ? 'Загрузить актуальную версию'
                          : 'Reload latest version',
                    ),
                  ),
              ],
              content,
              if (compact) _footer(),
            ],
          ),
        );
        final main = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: scroll),
            if (!compact) _footer(),
          ],
        );
        if (split) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: main),
              const SizedBox(width: 44),
              Expanded(
                flex: 4,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _Cover(draft: draft),
                      const SizedBox(height: 14),
                      for (int i = 0; i < sections.length; i++)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Row(
                            children: [
                              Text(
                                '0${i + 1}',
                                style: AppText.smallStrong.copyWith(
                                  color: i == step ? c.accent : c.muted,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Text(
                                  sections[i],
                                  style: AppText.bodyStrong.copyWith(
                                    color: i == step ? c.ink : c.muted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        }
        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: main,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= kAdminShellWideBreakpoint;
    final body = AbsorbPointer(absorbing: saving, child: _body(wide));
    return PopScope(
      canPop: !busy && !preview && (!form || !editing && step == 0),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: wide
          ? AdminShellV2(
              title: header,
              actions: [SizedBox(width: 250, child: _toolbar(true))],
              body: body,
            )
          : Scaffold(
              backgroundColor: c.canvas,
              body: SafeArea(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      child: Column(
                        children: [
                          _toolbar(false),
                          Expanded(child: body),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
