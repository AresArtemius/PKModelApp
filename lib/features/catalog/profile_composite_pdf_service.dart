import 'dart:typed_data';

import '../../gen_l10n/app_localizations.dart';
import '../pdf/pdf_content.dart';
import '../pdf/pdf_photos.dart';
import '../pdf/portfolio_layout.dart';
import '../profile/profile_model.dart';
import '../selection/selection_export_item.dart';
import '../selection/selection_pdf_options.dart';
import 'model_data.dart';

class ProfileCompositePdfService {
  const ProfileCompositePdfService({this.loader});
  final PdfPhotoLoader? loader;
  PdfContent content({
    required AppLocalizations t,
    required ModelVm model,
    SelectionPdfOptions options = const SelectionPdfOptions.portfolio(),
  }) {
    final item = SelectionExportItem(
      id: model.id,
      fullName: model.fullName,
      age: model.usesPhysicalBasics ? model.age : 0,
      height: model.usesPhysicalBasics ? model.height : 0,
      city: model.city,
      country: model.country,
      eyeColor: model.eyeColor,
      hairColor: model.hairColor,
      bust: model.usesModelMeasurements ? model.bust : 0,
      waist: model.usesModelMeasurements ? model.waist : 0,
      hips: model.usesModelMeasurements ? model.hips : 0,
      shoeSize: model.shoeSize ?? 0,
      minHourlyRate: model.minHourlyRate ?? 0,
      minDailyFee: model.minDailyFee ?? 0,
      photoUrl: model.primaryPhotoUrl ?? '',
      photoUrls: model.displayPhotoUrls,
    );
    final ru = t.localeName.startsWith('ru');
    final roles = model.effectiveProfileRoles
        .map(
          (role) => switch (role) {
            ProfessionalProfileType.model => t.profileTypeModel,
            ProfessionalProfileType.actor => t.profileTypeActor,
            ProfessionalProfileType.photographer => t.profileTypePhotographer,
            ProfessionalProfileType.videographer => t.profileTypeVideographer,
            ProfessionalProfileType.stylist => t.profileTypeStylist,
            ProfessionalProfileType.makeupArtist => t.profileTypeMakeupArtist,
            ProfessionalProfileType.hairStylist => t.profileTypeHairStylist,
          },
        )
        .join(' / ');
    return PdfContent(
      options: options,
      candidates: [
        PdfCandidate(
          item,
          options,
          ru,
          bio: model.resume.trim().isEmpty ? model.experience : model.resume,
          roles: roles,
        ),
      ],
      ru: ru,
      single: true,
      loader: loader,
    );
  }

  Future<Uint8List> buildComposite({
    required AppLocalizations t,
    required ModelVm model,
    SelectionPdfOptions options = const SelectionPdfOptions.portfolio(),
    Map<String, String> modelLinks = const {},
  }) async {
    final data = content(t: t, model: model, options: options);
    return buildCheckedPdf(data, modelLinks);
  }
}
