import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:modelapp/core/public_links.dart';
import 'package:modelapp/features/castings/casting_reference_media.dart';
import 'package:modelapp/features/catalog/model_data.dart';
import 'package:modelapp/features/catalog/profile_composite_pdf_service.dart';
import 'package:modelapp/features/pdf/portfolio_layout.dart';
import 'package:modelapp/features/pdf/portfolio_preview.dart';
import 'package:modelapp/features/selection/selection_export_item.dart';
import 'package:modelapp/features/selection/selection_pdf_options.dart';
import 'package:modelapp/features/selection/selection_pdf_options_dialog.dart';
import 'package:modelapp/features/selection/selection_pdf_service.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/gen_l10n/app_localizations_en.dart';
import 'package:modelapp/gen_l10n/app_localizations_ru.dart';

const _name = 'Александра-Екатерина Константинопольская-Волконская';
const _project = 'Sensitive title';
const _refs = [
  CastingReferenceMedia(
    kind: CastingReferenceMediaKind.image,
    url: 'https://example.org/ref',
    name: _name,
  ),
];
const _linkOptions = SelectionPdfOptions(
  includePhoto: false,
  includeFullName: true,
  includeAge: false,
  includeHeight: true,
  includeCity: false,
  includeCountry: false,
  includeEyeColor: false,
  includeHairColor: false,
  includeMeasurements: true,
  includeShoeSize: false,
  includeHourlyRate: true,
  includeDailyFee: true,
  includeModelLink: true,
);
Map<String, dynamic> _row([int count = 3]) => {
  'id': 'private-id',
  'full_name': _name,
  'age': 21,
  'city': 'Москва',
  'bust': 88,
  'hips': 90,
  'height': 178,
  'min_hourly_rate': 8000,
  'min_daily_fee': 26000,
  'resume': 'Биография',
  'photo_urls': [for (int k = 0; k < count; k++) 'photo$k'],
};

Uint8List _portrait() {
  final image = img.Image(width: 20, height: 30);
  image.exif.imageIfd.imageDescription = 'PRIVATE GPS';
  return img.encodeJpg(image);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final people = [SelectionExportItem.fromProfileMap(_row())];
  final link = publicProfileTokenLink(
    profileId: 'private-id',
    token: 'test-token',
  );

  test(
    'photos only drops personal data, references, metadata and link targets before rendering',
    () async {
      final loaded = <String>[];
      final data =
          SelectionPdfService(
            loader: (u) async {
              loaded.add(u);
              return _portrait();
            },
          ).content(
            title: _project,
            items: people,
            options: const SelectionPdfOptions.photos(),
            references: _refs,
          );
      final c = data.candidates.single;
      expect(c.hasText, isFalse);
      expect([c.id, c.name, c.roles, c.bio, data.title], everyElement(isEmpty));
      expect(data.references, isEmpty);
      expect(data.link(c, {'private-id': link}), isNull);
      await data.images.prepare(data.urls);
      expect(loaded, unorderedEquals(['photo0', 'photo1', 'photo2']));
      expect(latin1.decode(_portrait()), contains('PRIVATE GPS'));
      expect(
        latin1.decode(data.images['photo0']!.bytes),
        isNot(contains('PRIVATE GPS')),
      );
      final file = await renderPortfolio(data, links: {'private-id': link});
      expect(file.filename, 'PK-Photos.pdf');
      expect(file.pages, 1);
      expect(latin1.decode(file.bytes), startsWith('%PDF'));
      for (final value in [
        'private-id',
        'test-token',
        'PRIVATE GPS',
        _project,
        '/URI',
      ]) {
        expect(latin1.decode(file.bytes), isNot(contains(value)));
      }
    },
  );

  test('revocable links only, with the right host, token, and profile', () {
    final data = const SelectionPdfService().content(
      title: _project,
      items: people,
      options: _linkOptions,
    );
    final c = data.candidates.single;
    for (final url in [
      publicProfileLink(c.id),
      link.replaceFirst('private-id', 'other'),
      link.replaceFirst('https:', 'http:'),
      'javascript:void(0)',
    ]) {
      expect(data.link(c, {c.id: url}), isNull);
    }
    expect(data.link(c, {c.id: link}), link);
    expect(c.facts.map((f) => f.label), [
      'Рост',
      'Грудь',
      'Бёдра',
      'Мин. за час',
      'Мин. за день',
    ]);
    expect(c.facts.last.value, '26 000 ₽');
    expect(data.urls, isEmpty);
  });
  test(
    'single portfolio links are opt-in and match the exact profile and mode',
    () async {
      final service = ProfileCompositePdfService(
        loader: (_) async => _portrait(),
      );
      final model = ModelVm.fromMap(_row());
      final public = publicProfileLink(model.id);
      const catalogue = SelectionPdfOptions.portfolio(
        includeModelLink: true,
        catalogLink: true,
      );
      const temporary = SelectionPdfOptions.portfolio(includeModelLink: true);
      for (final (options, expected) in [
        (catalogue, public),
        (temporary, link),
      ]) {
        final data = service.content(
          t: AppLocalizationsRu(),
          model: model,
          options: options,
        );
        final c = data.candidates.single;
        expect(data.link(c, {model.id: expected}), expected);
        for (final invalid in [
          publicProfileLink('different'),
          expected.replaceFirst('https:', 'http:'),
          expected.replaceFirst('://', '://fake.'),
          expected == public ? link : public,
        ]) {
          expect(data.link(c, {model.id: invalid}), isNull);
        }
        final pdf = await service.buildComposite(
          t: AppLocalizationsRu(),
          model: model,
          options: options,
          modelLinks: {model.id: expected},
        );
        expect(latin1.decode(pdf), contains(expected));
      }
      for (final options in [
        const SelectionPdfOptions.portfolio(),
        const SelectionPdfOptions.photos(),
      ]) {
        final pdf = await service.buildComposite(
          t: AppLocalizationsEn(),
          model: model,
          options: options,
          modelLinks: {model.id: public},
        );
        expect(latin1.decode(pdf), isNot(contains('/URI')));
      }
      final group = const SelectionPdfService().content(
        title: _project,
        items: people,
        options: catalogue,
      );
      expect(group.link(group.candidates.single, {model.id: public}), isNull);
    },
  );

  test(
    'one A4 page for 0-5 photos with long names and partial measurements in both locales',
    () async {
      final solo = ProfileCompositePdfService(loader: (_) async => _portrait());
      for (final t in <AppLocalizations>[
        AppLocalizationsRu(),
        AppLocalizationsEn(),
      ]) {
        for (int n = 0; n < 6; n++) {
          final data = solo.content(t: t, model: ModelVm.fromMap(_row(n)));
          expect(data.candidates.single.name, _name);
          expect(
            data.candidates.single.facts.where((f) => f.value.contains('000')),
            isEmpty,
          );
          await data.images.prepare(data.urls);
          expect(data.images.missing, isEmpty);
          expect(data.urls.length, n);
          expect((await renderPortfolio(data)).pages, 1);
        }
      }
    },
  );
  test(
    'a large list is paginated, images are loaded once, not once per candidate',
    () async {
      int calls = 0;
      final data =
          SelectionPdfService(
            loader: (_) async {
              calls++;
              return _portrait();
            },
          ).content(
            title: _project,
            items: List.filled(76, people.first),
            options: const SelectionPdfOptions.basic(),
          );
      await data.images.prepare(data.urls);
      expect(calls, 3);
      expect((await renderPortfolio(data)).pages, 26);
    },
  );

  test('missing images are not silently replaced or exported', () async {
    final group = SelectionPdfService(loader: (_) async => Uint8List(3));
    await expectLater(
      group.buildSelectionPdf(
        title: _project,
        items: people,
        options: const SelectionPdfOptions.basic(),
      ),
      throwsStateError,
    );
    await expectLater(
      group.buildSelectionPdf(
        title: _project,
        items: [SelectionExportItem.fromProfileMap(_row(0))],
        options: const SelectionPdfOptions.photos(),
      ),
      throwsStateError,
    );
  });

  testWidgets(
    'catalogue link stays visible on phone and clears when the name is hidden',
    (tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: Locale('ru'),
          home: Scaffold(
            body: SelectionPdfOptionsDialog(
              single: true,
              allowLinks: true,
              catalogLink: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final title = find.text('Ссылка на страницу в каталоге');
      final tile = find.widgetWithText(
        CheckboxListTile,
        'Ссылка на страницу в каталоге',
      );
      expect(title.hitTestable(), findsOneWidget);
      expect(tester.widget<CheckboxListTile>(tile).value, isFalse);
      await tester.tap(title);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(tile).value, isTrue);
      final name = find.text(AppLocalizationsRu().pdfOptionFullName);
      await tester.tap(name);
      await tester.pumpAndSettle();
      expect(title, findsNothing);
      await tester.tap(name);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(tile).value, isFalse);
    },
  );

  testWidgets(
    'photo preset clears link and references, no empty exports on phone',
    (tester) async {
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SelectionPdfOptions? result;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ru'),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await showDialog<SelectionPdfOptions>(
                    context: context,
                    builder: (_) => const SelectionPdfOptionsDialog(
                      hasReferences: true,
                      allowLinks: true,
                    ),
                  );
                },
                child: const Text('PDF'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('PDF'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Только фото'));
      await tester.pumpAndSettle();
      expect(find.text('Временная ссылка на анкету'), findsNothing);
      expect(find.text('Референсы и ссылки на файлы'), findsNothing);
      await tester.tap(find.text('Фото'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.tap(find.text('Только фото'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Предпросмотр'));
      await tester.pumpAndSettle();
      expect(result!.photosOnly, isTrue);
      expect(result!.canLink, isFalse);
    },
  );

  testWidgets('review offers explicit text export when the photo is absent', (
    tester,
  ) async {
    final data = const SelectionPdfService().content(
      title: _project,
      items: [SelectionExportItem.fromProfileMap(_row(0))],
      options: const SelectionPdfOptions.basic(),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PortfolioPreview(
          data: data,
          createLinks: (_) => fail('no links'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Текстовая версия'), findsOneWidget);
    expect(find.text('Поделиться'), findsNothing);
  });

  testWidgets('a failed preview cannot be shared; retry uses the same bytes', (
    tester,
  ) async {
    final data = const SelectionPdfService().content(
      title: _project,
      items: people,
      options: _linkOptions,
    );
    final bytes = Uint8List.fromList([1, 2, 3]);
    var attempts = 0;
    var issued = 0;
    var builds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: PortfolioPreview(
          data: data,
          createLinks: (ids) async {
            issued++;
            return {ids.single: link};
          },
          render: (content, {required links}) async {
            builds++;
            expect(links.values.single, link);
            return (bytes: bytes, pages: 1, filename: content.filename);
          },
          loadPage: (input, index) async {
            expect(input, same(bytes));
            if (++attempts == 1) throw StateError('preview unavailable');
            return _portrait();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Поделиться'), findsNothing);
    expect(find.text('Печать'), findsNothing);
    await tester.tap(find.text('Повторить'));
    await tester.pumpAndSettle();
    expect(find.text('Поделиться'), findsOneWidget);
    expect(find.text('Печать'), findsOneWidget);
    expect([builds, issued, attempts], [1, 1, 2]);
  });

  testWidgets('no public fallback after an access-token error', (tester) async {
    final data = const SelectionPdfService().content(
      title: _project,
      items: people,
      options: _linkOptions,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PortfolioPreview(
          data: data,
          createLinks: (_) async => {
            'private-id': publicProfileLink('private-id'),
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Без ссылок на анкеты'), findsOneWidget);
    expect(find.text('Поделиться'), findsNothing);
  });
}
