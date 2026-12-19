import 'package:flutter/material.dart';
import '../../gen_l10n/app_localizations.dart';
import '../../ui/brand/studio_theme.dart';
import 'selection_pdf_options.dart';

enum _Field {
  photo,
  name,
  age,
  height,
  city,
  country,
  eyes,
  hair,
  measurements,
  shoes,
  hour,
  day,
  bio,
  link,
  refs,
}

class SelectionPdfOptionsDialog extends StatefulWidget {
  const SelectionPdfOptionsDialog({
    super.key,
    this.single = false,
    this.allowLinks = false,
    this.catalogLink = false,
    this.hasReferences = false,
    this.initial,
  });
  final SelectionPdfOptions? initial;
  final bool single, allowLinks, catalogLink, hasReferences;

  @override
  State<SelectionPdfOptionsDialog> createState() =>
      _SelectionPdfOptionsDialogState();
}

class _SelectionPdfOptionsDialogState extends State<SelectionPdfOptionsDialog> {
  late Set<_Field> fields = _selected(widget.initial);
  Set<_Field> _selected(SelectionPdfOptions? o) => o == null
      ? _standard()
      : {
          if (o.includePhoto) _Field.photo,
          if (o.includeFullName) _Field.name,
          if (o.includeAge) _Field.age,
          if (o.includeHeight) _Field.height,
          if (o.includeCity) _Field.city,
          if (o.includeCountry) _Field.country,
          if (o.includeEyeColor) _Field.eyes,
          if (o.includeHairColor) _Field.hair,
          if (o.includeMeasurements) _Field.measurements,
          if (o.includeShoeSize) _Field.shoes,
          if (o.includeHourlyRate) _Field.hour,
          if (o.includeDailyFee) _Field.day,
          if (o.includeFullName && o.includeBio) _Field.bio,
          if (o.canLink) _Field.link,
          if (o.canAttachReferences) _Field.refs,
        };
  Set<_Field> _standard() => {
    _Field.photo,
    _Field.name,
    _Field.age,
    _Field.height,
    if (widget.single) ...{
      _Field.city,
      _Field.country,
      _Field.eyes,
      _Field.hair,
      _Field.measurements,
      _Field.shoes,
      _Field.bio,
    },
  };

  SelectionPdfOptions get options => SelectionPdfOptions(
    includePhoto: fields.contains(_Field.photo),
    includeFullName: fields.contains(_Field.name),
    includeAge: fields.contains(_Field.age),
    includeHeight: fields.contains(_Field.height),
    includeCity: fields.contains(_Field.city),
    includeCountry: fields.contains(_Field.country),
    includeEyeColor: fields.contains(_Field.eyes),
    includeHairColor: fields.contains(_Field.hair),
    includeMeasurements: fields.contains(_Field.measurements),
    includeShoeSize: fields.contains(_Field.shoes),
    includeHourlyRate: fields.contains(_Field.hour),
    includeDailyFee: fields.contains(_Field.day),
    includeBio: fields.contains(_Field.bio),
    includeModelLink: widget.allowLinks && fields.contains(_Field.link),
    catalogLink: widget.single && widget.catalogLink,
    includeReferences: fields.contains(_Field.refs),
  );

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context)!;
    final ru = t.localeName.startsWith('ru');
    final model = options;
    Widget row(_Field field, String title, {String? hint}) => CheckboxListTile(
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: Text(title, style: const TextStyle(fontSize: 15)),
      subtitle: hint == null ? null : Text(hint),
      activeColor: context.studio.accent,
      checkColor: context.studio.paper,
      value: fields.contains(field),
      onChanged: (on) => setState(() {
        if (on == true) {
          fields.add(field);
        } else {
          fields.remove(field);
          if (field == _Field.name) {
            fields.removeAll({_Field.bio, _Field.link, _Field.refs});
          }
        }
      }),
    );
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                ru ? 'Что включить в PDF' : 'Include in PDF',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 10),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            selectedColor: context.studio.veil,
                            checkmarkColor: context.studio.accent,
                            label: Text(ru ? 'Основное' : 'Standard'),
                            selected:
                                fields.length == _standard().length &&
                                fields.containsAll(_standard()),
                            onSelected: (_) =>
                                setState(() => fields = _standard()),
                          ),
                          ChoiceChip(
                            selectedColor: context.studio.veil,
                            checkmarkColor: context.studio.accent,
                            label: Text(ru ? 'Только фото' : 'Photos only'),
                            selected: model.photosOnly,
                            onSelected: (_) =>
                                setState(() => fields = {_Field.photo}),
                          ),
                        ],
                      ),
                      if (!model.includeFullName)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            ru
                                ? 'Без имён, названия проекта, резюме и ссылок. На фото человека можно узнать.'
                                : 'No names, project title, bios or links. People can still be recognized in photos.',
                          ),
                        ),
                      const Divider(),
                      row(_Field.photo, t.pdfOptionPhoto),
                      row(_Field.name, t.pdfOptionFullName),
                      if (widget.allowLinks && model.includeFullName)
                        row(
                          _Field.link,
                          widget.catalogLink
                              ? (ru
                                    ? 'Ссылка на страницу в каталоге'
                                    : 'Catalogue profile link')
                              : (ru
                                    ? 'Временная ссылка на анкету'
                                    : 'Temporary profile link'),
                          hint: ru
                              ? 'Кнопка «Открыть анкету» покажет полную страницу, включая сведения, скрытые в PDF.'
                              : '“Open profile” shows the full page, including details hidden in the PDF.',
                        ),
                      row(_Field.age, t.age),
                      row(_Field.height, t.height),
                      row(_Field.city, t.city),
                      row(_Field.country, t.country),
                      row(_Field.eyes, t.eyeColor),
                      row(_Field.hair, t.hairColor),
                      row(_Field.measurements, t.pdfOptionMeasurements),
                      row(_Field.shoes, t.shoeSize),
                      if (widget.single && model.includeFullName)
                        row(
                          _Field.bio,
                          ru ? 'Опыт и резюме' : 'Experience and bio',
                        ),
                      row(_Field.hour, t.profileMinHourlyRate),
                      row(_Field.day, t.profileMinDailyFee),
                      if (widget.hasReferences && model.includeFullName)
                        row(
                          _Field.refs,
                          ru
                              ? 'Референсы и ссылки на файлы'
                              : 'References and file links',
                        ),
                    ],
                  ),
                ),
              ),
              const Divider(),
              OverflowBar(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(ru ? 'Отмена' : 'Cancel'),
                  ),
                  FilledButton(
                    onPressed: model.isValid
                        ? () => Navigator.pop(context, model)
                        : null,
                    child: Text(
                      widget.initial != null
                          ? (ru ? 'Применить' : 'Apply')
                          : (ru ? 'Предпросмотр' : 'Preview'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
