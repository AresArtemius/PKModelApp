// Opt-in: use only local demo media and a stub page loader. Never share or print.
import 'dart:typed_data';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/appearance_provider.dart';
import 'package:modelapp/core/public_links.dart';
import 'package:modelapp/features/catalog/model_data.dart';
import 'package:modelapp/features/catalog/profile_composite_pdf_service.dart';
import 'package:modelapp/features/pdf/portfolio_layout.dart';
import 'package:modelapp/features/pdf/portfolio_preview.dart';
import 'package:modelapp/features/selection/selection_pdf_options.dart';
import 'package:modelapp/features/selection/selection_pdf_options_dialog.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/gen_l10n/app_localizations_ru.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'editor_review.dart' as fixture;

const _dir = String.fromEnvironment('STUDIO_PREVIEWS');
const _sample = String.fromEnvironment('PDF_FIXTURES');
const _proofs = String.fromEnvironment('PDF_PROOFS');
const _key = ValueKey('pdf-review');
final _model = ModelVm.fromMap({
  'id': 'demo-portfolio',
  'full_name': 'Анна Орлова',
  'age': 26,
  'city': 'Москва',
  'country': 'Россия',
  'height': 176,
  'bust': 84,
  'waist': 62,
  'hips': 90,
  'shoe_size': 38,
  'eye_color': 'Карие',
  'hair_color': 'Каштановые',
  'min_hourly_rate': 8000,
  'min_daily_fee': 26000,
  'resume': 'Каталоги одежды, рекламные кампании и съёмки для журналов.',
  'photo_urls': ['0', '1', '2'],
});

void _renderPages() {
  test(
    'render offline profile fixtures using the actual export service',
    () async {
      final service = ProfileCompositePdfService(
        loader: (i) => File('$_sample/$i.jpg').readAsBytes(),
      );
      for (final name in ['basic', 'link', 'rates', 'both', 'photos']) {
        final linked = name == 'link' || name == 'both';
        final rates = name == 'rates' || name == 'both';
        final data = service.content(
          t: AppLocalizationsRu(),
          model: _model,
          options: name == 'photos'
              ? const SelectionPdfOptions.photos()
              : SelectionPdfOptions(
                  includePhoto: true,
                  includeFullName: true,
                  includeAge: true,
                  includeHeight: true,
                  includeCity: true,
                  includeCountry: true,
                  includeEyeColor: true,
                  includeHairColor: true,
                  includeMeasurements: true,
                  includeShoeSize: true,
                  includeBio: true,
                  includeHourlyRate: rates,
                  includeDailyFee: rates,
                  includeModelLink: linked,
                  catalogLink: true,
                ),
        );
        await data.images.prepare(data.urls);
        expect(data.images.missing, isEmpty);
        final file = await renderPortfolio(
          data,
          links: {if (linked) _model.id: publicProfileLink(_model.id)},
        );
        expect(file.pages, 1);
        await File('$_proofs/$name.pdf').writeAsBytes(file.bytes);
      }
    },
  );
}

Future<void> _save(WidgetTester t, String name) async {
  if (_dir.isEmpty) return;
  await t.pumpAndSettle();
  final screen = t.renderObject<RenderRepaintBoundary>(find.byKey(_key));
  final image = await screen.toImage();
  try {
    await expectLater(image, matchesGoldenFile('$_dir/PDF-After/$name.png'));
  } finally {
    image.dispose();
  }
}

Future<void> _mount(
  WidgetTester t,
  Widget page,
  int width,
  bool dark, {
  String lang = 'ru',
  double scale = 1,
  int height = 844,
}) async {
  t.view.physicalSize = Size(width.toDouble(), height.toDouble());
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        initialAppearanceProvider.overrideWithValue(
          dark ? ThemeMode.dark : ThemeMode.light,
        ),
      ],
      child: RepaintBoundary(
        key: _key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? StudioPalette.darkTheme : StudioPalette.lightTheme,
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () {
                    if (page is SelectionPdfOptionsDialog) {
                      showDialog<SelectionPdfOptions>(
                        context: context,
                        builder: (_) => page,
                      );
                    } else {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          fullscreenDialog: true,
                          builder: (_) => page,
                        ),
                      );
                    }
                  },
                  child: const Text("PDF"),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text("PDF"));
  await t.pumpAndSettle();
}

void main() {
  fixture.setupEditor();
  final hasFixtures = _sample.isNotEmpty && _proofs.isNotEmpty;
  const readyPages = bool.fromEnvironment('PDF_RASTER_READY');
  if (hasFixtures && !readyPages) _renderPages();
  for (final (w, h, dark, scale, lang) in [
    (390, 844, false, 1.0, 'ru'),
    (390, 844, true, 1.0, 'ru'),
    (1440, 900, false, 1.0, 'ru'),
    (768, 1024, true, 1.0, 'en'),
    (320, 640, false, 1.5, 'ru'),
    (844, 390, true, 1.0, 'ru'),
  ]) {
    final id = '${dark ? "dark" : "light"}-$w';
    testWidgets('options $id', (t) async {
      await _mount(
        t,
        const SelectionPdfOptionsDialog(
          initial: SelectionPdfOptions.portfolio(catalogLink: true),
          single: true,
          allowLinks: true,
          catalogLink: true,
        ),
        w,
        dark,
        lang: lang,
        scale: scale,
        height: h,
      );
      expect(find.text(lang == 'ru' ? 'Применить' : 'Apply'), findsOneWidget);
      await _save(t, 'options-$id');
      await t.tap(find.text(lang == 'ru' ? 'Только фото' : 'Photos only'));
      await t.pumpAndSettle();
      expect(
        find.text(
          lang == 'ru'
              ? 'Ссылка на страницу в каталоге'
              : 'Catalogue profile link',
        ),
        findsNothing,
      );
      await _save(t, 'photos-$id');
    });
  }
  if (hasFixtures && readyPages) {
    for (final (w, h, dark, scale) in [
      (390, 844, true, 1.0),
      (390, 844, false, 1.0),
      (1440, 900, false, 1.0),
      (320, 640, true, 1.5),
      (844, 390, true, 1.0),
    ]) {
      final id = '${dark ? "dark" : "light"}-$w';
      testWidgets('preview $id', (t) async {
        final service = ProfileCompositePdfService(
          loader: (i) => File('$_sample/$i.jpg').readAsBytes(),
        );
        final seed = service.content(t: AppLocalizationsRu(), model: _model);
        final pages = <String, Uint8List>{};
        await t.runAsync(() async {
          await seed.images.prepare(seed.urls);
          expect(seed.images.missing, isEmpty);
          for (final name in ['basic', 'link', 'both', 'rates', 'photos']) {
            final bytes = await File('$_proofs/$name.jpg').readAsBytes();
            final image = await decodeImageFromList(bytes);
            final provider = MemoryImage(bytes);
            imageCache.putIfAbsent(
              provider,
              () => OneFrameImageStreamCompleter(
                Future.value(ImageInfo(image: image)),
              ),
            );
            pages[name] = bytes;
          }
        });
        addTearDown(() {
          for (final bytes in pages.values) {
            imageCache.evict(MemoryImage(bytes));
          }
        });
        var mode = '';
        await _mount(
          t,
          ProfilePdfStudio(
            catalogLink: true,
            content: (o) {
              final c = service.content(
                t: AppLocalizationsRu(),
                model: _model,
                options: o,
              );
              if (mode.isEmpty) c.images.reuseFrom(seed.images, c.urls);
              return c;
            },
            createLinks: (_) async => {_model.id: publicProfileLink(_model.id)},
            render: (c, {required links}) async {
              mode = c.options.photosOnly
                  ? 'photos'
                  : c.options.includeDailyFee
                  ? (c.options.canLink ? 'both' : 'rates')
                  : c.options.canLink
                  ? 'link'
                  : 'basic';
              expect(c.images[c.urls.first], isNotNull);
              return (bytes: Uint8List(1), pages: 1, filename: c.filename);
            },
            loadPage: (_, index) async => pages[mode]!,
          ),
          w,
          dark,
          height: h,
          scale: scale,
        );
        expect(find.text('Поделиться PDF'), findsOneWidget);
        expect(mode, 'basic');
        await _save(t, 'studio-$id');
        if (w == 320) {
          await t.ensureVisible(find.text('Гонорары'));
          await t.pumpAndSettle();
          await t.tap(find.text('Гонорары'));
          await t.pumpAndSettle();
          expect(find.text('Гонорары').hitTestable(), findsOneWidget);
          await _save(t, 'rates-$id');
        }
        if (w == 390) {
          for (final (title, next) in [
            ('Ссылка на анкету', 'link'),
            ('Гонорары', 'both'),
            ('Только фото', 'photos'),
          ]) {
            await t.tap(find.text(title));
            await t.pumpAndSettle();
            expect(mode, next);
            await _save(t, '$next-$id');
            if (next == 'both') {
              await t.tap(find.byType(Image));
              await t.pumpAndSettle();
              expect(find.text('Просмотр PDF'), findsOneWidget);
              await _save(t, 'zoom-$id');
              await t.tap(find.byTooltip('К настройкам'));
              await t.pumpAndSettle();
            }
          }
        }
      });
    }
  }
}
