import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:modelapp/core/public_links.dart';
import 'package:modelapp/features/catalog/model_data.dart';
import 'package:modelapp/features/catalog/profile_composite_pdf_service.dart';
import 'package:modelapp/features/pdf/portfolio_preview.dart';
import 'package:modelapp/features/selection/selection_pdf_options.dart';
import 'package:modelapp/gen_l10n/app_localizations.dart';
import 'package:modelapp/gen_l10n/app_localizations_en.dart';
import 'package:modelapp/gen_l10n/app_localizations_ru.dart';
import 'package:modelapp/ui/brand/studio_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _id = 'demo';
final _bytes = img.encodePng(img.Image(width: 2, height: 3));
final _model = ModelVm.fromMap({
  'id': _id,
  'age': 26,
  'full_name': 'Имя',
  'city': 'Москва',
  'min_daily_fee': 26000,
  'min_hourly_rate': 8000,
  'resume': 'Текст резюме',
  'photo_urls': ['offline'],
});

class _Session {
  int requests = 0;
  bool fail = false;
  bool admin = false;
  bool missing = false;
  final seen = <SelectionPdfOptions>[];
  final keys = <String?>[];
  final pending = Completer<Uint8List>();
  bool stall = false;

  Future<void> start(
    WidgetTester t, {
    double width = 390,
    double height = 844,
    double scale = 1,
    String lang = 'ru',
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, height);
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final cache = const ProfileCompositePdfService().content(
      t: AppLocalizationsRu(),
      model: _model,
    );
    if (!missing) {
      final local = ProfileCompositePdfService(
        loader: (_) async => _bytes,
      ).content(t: AppLocalizationsRu(), model: _model);
      await t.runAsync(() => local.images.prepare(local.urls));
      cache.images.reuseFrom(local.images, local.urls);
      expect(cache.images['offline'], isNotNull);
    }
    final service = ProfileCompositePdfService(
      loader: (_) async => throw StateError("offline"),
    );
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: StudioPalette.lightTheme,
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: ProfilePdfStudio(
            catalogLink: !admin,
            content: (o) {
              final c = service.content(
                t: lang == 'ru' ? AppLocalizationsRu() : AppLocalizationsEn(),
                model: _model,
                options: o,
              );
              if (seen.isEmpty) c.images.reuseFrom(cache.images, c.urls);
              return c;
            },
            createLinks: (ids) async {
              requests++;
              expect(ids.single, _id);
              if (fail) return {};
              return {
                _id: admin
                    ? publicProfileTokenLink(profileId: _id, token: "stub")
                    : publicProfileLink(_id),
              };
            },
            render: (c, {required links}) async {
              seen.add(c.options);
              keys.add(c.link(c.candidates.single, links));
              return (
                bytes: Uint8List.fromList([seen.length]),
                pages: 1,
                filename: c.filename,
              );
            },
            loadPage: (bytes, index) async {
              if (stall) return pending.future;
              return _bytes;
            },
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }
}

Future<void> _tap(WidgetTester t, String label) async {
  final target = find.text(label);
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

void main() {
  // PDF-02, export of several profiles (admin selections). The mat around
  // the paper stayed light in the dark theme, and a one-page document
  // carried a pager "1 / 1" with both arrows off.
  for (final pages in [1, 3]) {
    testWidgets('Group preview in the dark theme – $pages pages', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      final data = ProfileCompositePdfService(
        loader: (_) async => _bytes,
      ).content(t: AppLocalizationsRu(), model: _model);
      await t.runAsync(() => data.images.prepare(data.urls));
      final shown = <int>[];
      await t.pumpWidget(
        MaterialApp(
          theme: StudioPalette.darkTheme,
          locale: const Locale('ru'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: PortfolioPreview(
            data: data,
            createLinks: (ids) async => {},
            render: (c, {required links}) async => (
              bytes: Uint8List.fromList([1]),
              pages: pages,
              filename: c.filename,
            ),
            loadPage: (bytes, index) async {
              shown.add(index);
              return _bytes;
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      final page = find.byType(InteractiveViewer);
      expect(page, findsOneWidget);
      final mat = t.widget<ColoredBox>(
        find.ancestor(of: page, matching: find.byType(ColoredBox)).first,
      );
      expect(mat.color, t.element(page).studio.veil);
      expect(mat.color, isNot(const Color(0xffeae8e6)));

      if (pages == 1) {
        expect(find.text('1 / 1'), findsNothing);
        expect(find.byTooltip('Следующая'), findsNothing);
        expect(find.byTooltip('Предыдущая'), findsNothing);
        expect(find.text('Печать'), findsOneWidget);
        return;
      }
      expect(find.text('1 / 3'), findsOneWidget);
      await t.tap(find.byTooltip('Следующая'));
      await t.pumpAndSettle();
      expect(find.text('2 / 3'), findsOneWidget);
      expect(shown, [0, 1]);
    });
  }

  testWidgets(
    'No links or rates without consent, no extra token on rate change, clear all on photos',
    (t) async {
      final s = _Session()..admin = true;
      await s.start(t);
      expect(s.requests, 0);
      expect(s.seen.single.includeDailyFee, isFalse);
      expect(s.seen.single.includeHourlyRate, isFalse);
      expect(s.keys.single, isNull);
      await _tap(t, 'Ссылка на анкету');
      await _tap(t, 'Гонорары');
      expect(s.requests, 1);
      expect(
        s.keys.last,
        publicProfileTokenLink(profileId: _id, token: 'stub'),
      );
      expect(s.seen.last.includeDailyFee, isTrue);
      expect(s.seen.last.includeHourlyRate, isTrue);
      await _tap(t, 'Только фото');
      expect(s.keys.last, isNull);
      expect(s.seen.last.photosOnly, isTrue);
      expect(find.byType(Switch), findsNothing);
      await _tap(t, 'Портфолио');
      expect(s.keys.last, isNull);
      expect(s.seen.last.includeFullName, isTrue);
      expect(s.seen.last.includeDailyFee, isFalse);
      expect(s.requests, 1);
    },
  );

  testWidgets(
    'An outdated raster cannot replace the current page or enable sharing while loading',
    (t) async {
      final s = _Session();
      await s.start(t);
      s.stall = true;
      await t.tap(find.text('Ссылка на анкету'));
      await t.pump();
      await t.pump();
      expect(s.keys.last, publicProfileLink(_id));
      expect(find.text('Поделиться PDF'), findsNothing);
      expect(find.byTooltip('Печать'), findsNothing);
      s.stall = false;
      // The old load is deliberately pending. Tap without waiting for its spinner.
      await t.tap(find.text('Только фото'));
      await t.pumpAndSettle();
      s.pending.complete(Uint8List.fromList(_bytes));
      await t.pumpAndSettle();
      expect(
        (t.widget<Image>(find.byType(Image)).image as MemoryImage).bytes,
        same(_bytes),
      );
      expect(s.seen.last.photosOnly, isTrue);
      expect(find.text('Поделиться PDF'), findsOneWidget);
    },
  );

  testWidgets('Unavailable temporary link cannot fall back to a public page', (
    t,
  ) async {
    final s = _Session()
      ..admin = true
      ..fail = true;
    await s.start(t);
    await _tap(t, 'Ссылка на анкету');
    expect(s.seen, hasLength(1));
    expect(find.text('Поделиться PDF'), findsNothing);
    await _tap(t, 'Без ссылок на анкеты');
    expect(s.keys.last, isNull);
    expect(s.seen.last.canLink, isFalse);
    s.fail = false;
    await _tap(t, 'Ссылка на анкету');
    expect(s.requests, 2);
    expect(s.keys.last, isNotNull);
  });

  testWidgets(
    'Individual field settings keep a single rate and drop bio and link when name is hidden',
    (t) async {
      final s = _Session();
      await s.start(t);
      await _tap(t, 'Ссылка на анкету');
      await _tap(t, 'Гонорары');
      await t.tap(find.byTooltip('Выбрать поля'));
      await t.pumpAndSettle();
      await _tap(t, 'ФИО');
      expect(find.text('Ссылка на страницу в каталоге'), findsNothing);
      await _tap(t, 'Мин. гонорар в день');
      await _tap(t, 'Применить');
      expect(s.seen.last.includeHourlyRate, isTrue);
      expect(s.seen.last.includeDailyFee, isFalse);
      expect(s.seen.last.includeBio, isFalse);
      expect(s.seen.last.includeFullName, isFalse);
      expect(s.keys.last, isNull);
      expect(find.text('Ссылка на анкету'), findsNothing);
      expect(find.text('8 000 ₽/час'), findsOneWidget);
    },
  );

  testWidgets(
    'Missing photos need confirmation, photos only cannot send an empty document',
    (t) async {
      final s = _Session()..missing = true;
      await s.start(t);
      expect(find.text('Поделиться PDF'), findsNothing);
      await _tap(t, 'Текстовая версия');
      expect(find.text('Поделиться PDF'), findsOneWidget);
      await _tap(t, 'Только фото');
      expect(find.text('Текстовая версия'), findsNothing);
      expect(find.text('Поделиться PDF'), findsNothing);
      expect(s.seen, hasLength(1));
    },
  );

  for (final (w, h) in [(320.0, 640.0), (844.0, 390.0)]) {
    testWidgets(
      'English, large text: return from enlarged proof, keep settings at $w',
      (t) async {
        final s = _Session();
        await s.start(t, width: w, height: h, scale: 1.5, lang: 'en');
        await _tap(t, 'Rates');
        await t.ensureVisible(find.byType(Image));
        await t.pumpAndSettle();
        await t.tap(find.byType(Image));
        await t.pumpAndSettle();
        expect(find.byType(InteractiveViewer), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.text('Profile PDF'), findsOneWidget);
        expect(s.seen.last.includeHourlyRate, isTrue);
        expect(find.byType(InteractiveViewer), findsNothing);
        expect(s.seen.length, 2);
      },
    );
  }
}
