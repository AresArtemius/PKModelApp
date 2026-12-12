import 'dart:typed_data';

import '../castings/casting_reference_media.dart';
import '../pdf/pdf_content.dart';
import '../pdf/pdf_photos.dart';
import '../pdf/portfolio_layout.dart';
import 'selection_export_item.dart';
import 'selection_pdf_options.dart';

class SelectionPdfService {
  const SelectionPdfService({this.loader});
  final PdfPhotoLoader? loader;
  PdfContent content({
    required String title,
    required List<SelectionExportItem> items,
    required SelectionPdfOptions options,
    List<CastingReferenceMedia> references = const [],
    bool isRussian = true,
  }) => PdfContent(
    options: options,
    title: title,
    references: references,
    ru: isRussian,
    single: false,
    loader: loader,
    candidates: [
      for (final item in items) PdfCandidate(item, options, isRussian),
    ],
  );

  Future<Uint8List> buildSelectionPdf({
    required String title,
    required List<SelectionExportItem> items,
    required SelectionPdfOptions options,
    List<CastingReferenceMedia> references = const [],
    Map<String, String> modelLinks = const {},
    bool isRussian = true,
  }) async {
    final data = content(
      title: title,
      items: items,
      options: options,
      references: references,
      isRussian: isRussian,
    );
    return buildCheckedPdf(data, modelLinks);
  }
}
