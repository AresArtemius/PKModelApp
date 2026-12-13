import 'dart:ui' show Locale;

import '../../core/public_links.dart';
import '../../ui/brand/appearance_lookups.dart';
import '../castings/casting_reference_media.dart';
import '../selection/selection_export_item.dart';
import '../selection/selection_pdf_options.dart';
import 'pdf_photos.dart';

typedef PdfFact = ({String label, String value});
typedef PdfLinkBuilder =
    Future<Map<String, String>> Function(Iterable<String> ids);

class PdfCandidate {
  PdfCandidate(
    SelectionExportItem item,
    SelectionPdfOptions options,
    bool ru, {
    String bio = '',
    String roles = '',
  }) : id = options.canLink ? item.id.trim() : '',
       name = options.includeFullName ? item.fullName.trim() : '',
       bio = options.includeBio && options.includeFullName ? bio.trim() : '',
       roles = options.includeFullName ? roles : '',
       photos = options.includePhoto
           ? {
               for (final url in [item.photoUrl, ...item.photoUrls])
                 if (url.trim().isNotEmpty) url.trim(),
             }.take(5).toList()
           : const [],
       facts = _facts(item, options, ru, roles.isNotEmpty);

  final String id, name, bio, roles;
  final List<String> photos;
  final List<PdfFact> facts;
  bool get hasText =>
      name.isNotEmpty || bio.isNotEmpty || roles.isNotEmpty || facts.isNotEmpty;

  static List<PdfFact> _facts(
    SelectionExportItem i,
    SelectionPdfOptions o,
    bool ru,
    bool combineMeasurements,
  ) {
    final locale = Locale(ru ? 'ru' : 'en');
    final unit = ru ? 'см' : 'cm';
    final facts = <PdfFact>[];
    void add(String label, String value) {
      if (value.trim().isNotEmpty) {
        facts.add((label: label, value: value.trim()));
      }
    }

    if (o.includeAge && i.age > 0) {
      final n = i.age;
      final age = n % 100 >= 11 && n % 100 <= 14
          ? 'лет'
          : switch (n % 10) {
              1 => 'год',
              2 || 3 || 4 => 'года',
              _ => 'лет',
            };
      add(ru ? 'Возраст' : 'Age', ru ? '$n $age' : '$n');
    }
    if (o.includeHeight && i.height > 0) {
      add(ru ? 'Рост' : 'Height', '${i.height} $unit');
    }
    if (o.includeMeasurements) {
      if (combineMeasurements && i.bust > 0 && i.waist > 0 && i.hips > 0) {
        add(
          ru ? 'Грудь / талия / бёдра' : 'Bust / waist / hips',
          '${i.bust} / ${i.waist} / ${i.hips} $unit',
        );
      } else {
        if (i.bust > 0) add(ru ? 'Грудь' : 'Bust', '${i.bust} $unit');
        if (i.waist > 0) add(ru ? 'Талия' : 'Waist', '${i.waist} $unit');
        if (i.hips > 0) add(ru ? 'Бёдра' : 'Hips', '${i.hips} $unit');
      }
    }
    if (o.includeShoeSize && i.shoeSize > 0) {
      add(ru ? 'Обувь' : 'Shoes', '${i.shoeSize}');
    }
    if (o.includeEyeColor && i.eyeColor.trim().isNotEmpty) {
      add(ru ? 'Глаза' : 'Eyes', eyeColorDisplayValue(i.eyeColor, locale));
    }
    if (o.includeHairColor && i.hairColor.trim().isNotEmpty) {
      add(ru ? 'Волосы' : 'Hair', hairColorDisplayValue(i.hairColor, locale));
    }
    if (o.includeCity) add(ru ? 'Город' : 'City', i.city);
    if (o.includeCountry) add(ru ? 'Страна' : 'Country', i.country);
    String rate(int n) {
      final value = n.toString().replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+$)'),
        (m) => '${m[1]} ',
      );
      return ru ? '$value ₽' : '$value RUB';
    }

    if (o.includeHourlyRate && i.minHourlyRate > 0) {
      add(ru ? 'Мин. за час' : 'Hourly min.', rate(i.minHourlyRate));
    }
    if (o.includeDailyFee && i.minDailyFee > 0) {
      add(ru ? 'Мин. за день' : 'Daily min.', rate(i.minDailyFee));
    }
    return facts;
  }
}

class PdfReference {
  PdfReference(CastingReferenceMedia ref, bool ru)
    : title = ref.name.trim().isNotEmpty
          ? ref.name.trim()
          : switch (ref.kind) {
              CastingReferenceMediaKind.image => ru ? 'Фото' : 'Photo',
              CastingReferenceMediaKind.video => ru ? 'Видео' : 'Video',
              CastingReferenceMediaKind.file => ru ? 'Файл' : 'File',
            },
      url = ref.url.trim(),
      preview = switch (ref.kind) {
        CastingReferenceMediaKind.image => ref.url.trim(),
        CastingReferenceMediaKind.video => ref.previewUrl.trim(),
        CastingReferenceMediaKind.file => '',
      };
  final String title, url, preview;
  bool get canOpen {
    final uri = Uri.tryParse(url);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }
}

class PdfContent {
  PdfContent({
    required this.options,
    required this.candidates,
    required this.ru,
    required this.single,
    String title = '',
    List<CastingReferenceMedia> references = const [],
    PdfPhotoLoader? loader,
  }) : title = options.includeFullName ? title.trim() : '',
       references = options.canAttachReferences
           ? [for (final r in references) PdfReference(r, ru)]
           : [],
       images = loader == null
           ? PdfPhotos(longSide: single ? 1600 : 800)
           : PdfPhotos(loader: loader, longSide: single ? 1600 : 800);
  final bool ru, single;
  final SelectionPdfOptions options;
  final List<PdfCandidate> candidates;
  final String title;
  final List<PdfReference> references;
  final PdfPhotos images;

  String get filename => options.photosOnly
      ? 'PK-Photos.pdf'
      : single
      ? 'PK-Portfolio.pdf'
      : 'PK-Selection.pdf';
  Iterable<String> get urls => [
    for (final c in candidates) ...c.photos,
    for (final r in references)
      if (r.preview.isNotEmpty) r.preview,
  ];
  List<PdfCandidate> get visible => candidates
      .where((c) => c.hasText || c.photos.any((p) => images[p] != null))
      .toList();
  int get withoutPhotos => options.includePhoto
      ? candidates.where((c) => !c.photos.any((p) => images[p] != null)).length
      : 0;

  // Catalogue and token links are distinct modes, never fallbacks.
  String? link(PdfCandidate c, Map<String, String> links) {
    if (!options.canLink || c.id.isEmpty) return null;
    final value = links[c.id];
    final uri = value == null ? null : Uri.tryParse(value);
    if (uri == null || uri.scheme != 'https') return null;
    if (options.catalogLink) {
      return single && value == publicProfileLink(c.id) ? value : null;
    }
    final token = uri.queryParameters['t']?.trim() ?? '';
    if (token.isEmpty ||
        value != publicProfileTokenLink(profileId: c.id, token: token)) {
      return null;
    }
    return value;
  }
}
