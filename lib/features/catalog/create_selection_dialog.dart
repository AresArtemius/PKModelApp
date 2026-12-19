import 'package:flutter/material.dart';

import '../../gen_l10n/app_localizations.dart';
import '../../ui/brand/studio_theme.dart';
import '../../ui/brand/ui_constants.dart';

class SelectionDraft {
  const SelectionDraft({
    required this.title,
    required this.requestVideoIntro,
    required this.videoIntroRequirements,
    this.clientName = '',
    this.brandName = '',
    this.budget = '',
    this.location = '',
    this.projectDates = '',
    this.projectRoles = '',
  });

  final String title;
  final bool requestVideoIntro;
  final String videoIntroRequirements;
  final String clientName;
  final String brandName;
  final String budget;
  final String location;
  final String projectDates;
  final String projectRoles;

  /// Whether the agent filled in anything beyond the title and the video
  /// request.
  bool get hasProjectDetails => [
    clientName,
    brandName,
    budget,
    location,
    projectDates,
    projectRoles,
  ].any((value) => value.trim().isNotEmpty);
}

class CreateSelectionDialog extends StatefulWidget {
  const CreateSelectionDialog({super.key});

  @override
  State<CreateSelectionDialog> createState() => _CreateSelectionDialogState();
}

class _CreateSelectionDialogState extends State<CreateSelectionDialog> {
  late final TextEditingController _titleC;
  late final TextEditingController _clientC;
  late final TextEditingController _brandC;
  late final TextEditingController _budgetC;
  late final TextEditingController _locationC;
  late final TextEditingController _datesC;
  late final TextEditingController _rolesC;
  late final TextEditingController _videoRequirementsC;
  bool _requestVideoIntro = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _titleC = TextEditingController();
    _clientC = TextEditingController();
    _brandC = TextEditingController();
    _budgetC = TextEditingController();
    _locationC = TextEditingController();
    _datesC = TextEditingController();
    _rolesC = TextEditingController();
    _videoRequirementsC = TextEditingController();
  }

  @override
  void dispose() {
    _titleC.dispose();
    _clientC.dispose();
    _brandC.dispose();
    _budgetC.dispose();
    _locationC.dispose();
    _datesC.dispose();
    _rolesC.dispose();
    _videoRequirementsC.dispose();
    super.dispose();
  }

  void _submit() {
    final value = _titleC.text.trim();
    final t = AppLocalizations.of(context)!;
    if (value.isEmpty) {
      setState(() {
        _errorText = t.enterProjectTitleError;
      });
      return;
    }

    Navigator.of(context).pop(
      SelectionDraft(
        title: value,
        clientName: _clientC.text.trim(),
        brandName: _brandC.text.trim(),
        budget: _budgetC.text.trim(),
        location: _locationC.text.trim(),
        projectDates: _datesC.text.trim(),
        projectRoles: _rolesC.text.trim(),
        requestVideoIntro: _requestVideoIntro,
        videoIntroRequirements: _requestVideoIntro
            ? _videoRequirementsC.text.trim()
            : '',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ru = Localizations.localeOf(context).languageCode == 'ru';
    final palette = context.studio;
    final wide =
        MediaQuery.sizeOf(context).width >= 540 &&
        MediaQuery.textScalerOf(context).scale(16) <= 20;

    Widget field(
      TextEditingController controller,
      String label, {
      int lines = 1,
    }) {
      final title = controller == _titleC;
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          autofocus: title,
          textCapitalization: TextCapitalization.sentences,
          minLines: lines > 1 ? 2 : 1,
          maxLines: lines,
          textInputAction: lines > 1
              ? TextInputAction.newline
              : TextInputAction.next,
          onChanged: title
              ? (_) {
                  if (_errorText != null) setState(() => _errorText = null);
                }
              : null,
          style: AppText.body.copyWith(color: palette.ink),
          decoration: InputDecoration(
            label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            labelStyle: AppText.small.copyWith(color: palette.muted),
            errorText: title ? _errorText : null,
            errorMaxLines: 2,
            filled: true,
            fillColor: palette.veil,
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Tokens.radiusMd),
              borderSide: BorderSide(color: palette.line),
            ),
          ),
        ),
      );
    }

    Widget pair(Widget first, Widget second) => wide
        ? Row(
            children: [
              Expanded(child: first),
              const SizedBox(width: 12),
              Expanded(child: second),
            ],
          )
        : Column(children: [first, second]);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      backgroundColor: palette.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: palette.line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 510),
        child: SingleChildScrollView(
          padding: EdgeInsets.all(wide ? 26 : 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                ru ? 'Новая подборка' : 'New selection',
                style: AppText.h1.copyWith(fontSize: 24, color: palette.ink),
              ),
              const SizedBox(height: 20),
              field(_titleC, ru ? 'Название проекта' : 'Project title'),
              pair(
                field(_clientC, t.projectClientHint),
                field(_brandC, t.projectBrandHint),
              ),
              pair(
                field(_budgetC, t.projectBudgetHint),
                field(_locationC, t.projectLocationHint),
              ),
              field(_datesC, t.projectDatesHint),
              field(
                _rolesC,
                ru ? 'Роли и задачи' : 'Roles and tasks',
                lines: 3,
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  t.requestVideoIntro,
                  style: AppText.smallStrong.copyWith(color: palette.ink),
                ),
                activeTrackColor: palette.accent,
                activeThumbColor: palette.paper,
                value: _requestVideoIntro,
                onChanged: (value) =>
                    setState(() => _requestVideoIntro = value),
              ),
              if (_requestVideoIntro)
                field(
                  _videoRequirementsC,
                  t.videoIntroRequirementsHint,
                  lines: 4,
                ),
              const SizedBox(height: 12),
              OverflowBar(
                alignment: MainAxisAlignment.end,
                spacing: 8,
                overflowSpacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(t.cancel),
                  ),
                  FilledButton(onPressed: _submit, child: Text(t.save)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
