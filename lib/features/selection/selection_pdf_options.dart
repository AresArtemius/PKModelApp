class SelectionPdfOptions {
  final bool includePhoto;
  final bool includeFullName;
  final bool includeAge;
  final bool includeHeight;
  final bool includeCity;
  final bool includeCountry;
  final bool includeEyeColor;
  final bool includeHairColor;
  final bool includeMeasurements;
  final bool includeShoeSize;
  final bool includeHourlyRate;
  final bool includeDailyFee;
  final bool includeModelLink;
  final bool catalogLink;
  final bool includeBio;
  final bool includeReferences;

  bool get hasDetails =>
      includeFullName ||
      includeAge ||
      includeHeight ||
      includeCity ||
      includeCountry ||
      includeEyeColor ||
      includeHairColor ||
      includeMeasurements ||
      includeShoeSize ||
      includeHourlyRate ||
      includeDailyFee ||
      includeBio;
  bool get photosOnly => includePhoto && !hasDetails;
  bool get canLink => includeFullName && includeModelLink;
  bool get canAttachReferences => includeFullName && includeReferences;
  bool get isValid => includePhoto || hasDetails;

  SelectionPdfOptions withExtras({bool? link, bool? hourly, bool? daily}) =>
      SelectionPdfOptions(
        includePhoto: includePhoto,
        includeFullName: includeFullName,
        includeAge: includeAge,
        includeHeight: includeHeight,
        includeCity: includeCity,
        includeCountry: includeCountry,
        includeEyeColor: includeEyeColor,
        includeHairColor: includeHairColor,
        includeMeasurements: includeMeasurements,
        includeShoeSize: includeShoeSize,
        includeHourlyRate: hourly ?? includeHourlyRate,
        includeDailyFee: daily ?? includeDailyFee,
        includeModelLink: includeFullName && (link ?? includeModelLink),
        catalogLink: catalogLink,
        includeBio: includeBio,
        includeReferences: includeReferences,
      );

  const SelectionPdfOptions({
    required this.includePhoto,
    required this.includeFullName,
    required this.includeAge,
    required this.includeHeight,
    required this.includeCity,
    required this.includeCountry,
    required this.includeEyeColor,
    required this.includeHairColor,
    required this.includeMeasurements,
    required this.includeShoeSize,
    required this.includeHourlyRate,
    required this.includeDailyFee,
    required this.includeModelLink,
    this.catalogLink = false,
    this.includeBio = false,
    this.includeReferences = false,
  });

  const SelectionPdfOptions.basic()
    : catalogLink = false,
      includePhoto = true,
      includeFullName = true,
      includeAge = true,
      includeHeight = true,
      includeCity = false,
      includeCountry = false,
      includeEyeColor = false,
      includeHairColor = false,
      includeMeasurements = false,
      includeShoeSize = false,
      includeHourlyRate = false,
      includeDailyFee = false,
      includeModelLink = false,
      includeBio = false,
      includeReferences = false;

  const SelectionPdfOptions.portfolio({
    this.includeModelLink = false,
    this.catalogLink = false,
  }) : includePhoto = true,
       includeFullName = true,
       includeAge = true,
       includeHeight = true,
       includeCity = true,
       includeCountry = true,
       includeEyeColor = true,
       includeHairColor = true,
       includeMeasurements = true,
       includeShoeSize = true,
       includeHourlyRate = false,
       includeDailyFee = false,
       includeBio = true,
       includeReferences = false;

  const SelectionPdfOptions.photos()
    : catalogLink = false,
      includePhoto = true,
      includeFullName = false,
      includeAge = false,
      includeHeight = false,
      includeCity = false,
      includeCountry = false,
      includeEyeColor = false,
      includeHairColor = false,
      includeMeasurements = false,
      includeShoeSize = false,
      includeHourlyRate = false,
      includeDailyFee = false,
      includeModelLink = false,
      includeBio = false,
      includeReferences = false;
}
