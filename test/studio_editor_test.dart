import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'editor_review.dart' as fixture;
import 'studio_video_stub.dart';

Finder item(String key) => find.byKey(ValueKey(key));

Future<void> tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  fixture.setupEditor();
  for (final (width, lang, scale, theme) in [
    (320, 'ru', 1.5, Brightness.light),
    (320, 'en', 1.5, Brightness.dark),
    (768, 'en', 1.0, Brightness.light),
    (970, 'ru', 1.25, Brightness.dark),
    (1024, 'en', 1.0, Brightness.light),
  ]) {
    testWidgets('Studio – $width $lang ×$scale, tabs, roles and calendar', (
      tester,
    ) async {
      await fixture.showEditor(
        tester,
        theme,
        width.toDouble(),
        fresh: false,
        lang: lang,
        scale: scale,
      );
      for (final key in [
        'basics',
        'measurements',
        'rates',
        'portfolio',
        'videos',
        'about',
        'availability',
      ]) {
        await tap(tester, item('studio-$key'));
        if (width < 970) {
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(item('studio-$key'), findsOneWidget);
        }
      }
    });
  }

  // EDT-02: the arrow and system back used to close the editor and drop the
  // edits. A changed form now asks first; an unchanged one closes at once.
  for (final theme in [Brightness.light, Brightness.dark]) {
    testWidgets('Leaving with unsaved changes asks first – ${theme.name}', (
      tester,
    ) async {
      await fixture.showEditor(tester, theme, 390, fresh: false);
      await tap(tester, item('studio-basics'));
      await tester.enterText(find.byType(TextField).first, 'Другая');
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('Анкета'));
      await tap(tester, find.byTooltip('Аккаунт'));
      expect(find.text('Выйти без сохранения?'), findsOneWidget);
      expect(find.text('Account'), findsNothing);
      await tap(tester, find.text('Остаться'));
      expect(find.text('Выйти без сохранения?'), findsNothing);
      expect(find.text('Account'), findsNothing);
      await tap(tester, item('studio-basics'));
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .controller
            .text,
        'Другая',
        reason: 'Staying keeps the entered value.',
      );
      if (theme == Brightness.dark) return;
      // System back: first out of the section, then the same question.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Выйти без сохранения?'), findsOneWidget);
      await tap(tester, find.text('Выйти'));
      expect(find.text('Account'), findsOneWidget);
    });
  }

  // EDT-06: in the dark theme the way out of the editor used to stop on the
  // change of button themes between the editor and the account page. Both
  // themes now leave the editor all the way to the account.
  for (final theme in Brightness.values) {
    testWidgets('An unchanged editor closes without a question – '
        '${theme.name}', (tester) async {
      await fixture.showEditor(tester, theme, 390, fresh: false);
      await tap(tester, item('studio-basics'));
      await tap(tester, find.byTooltip('Анкета'));
      await tap(tester, find.byTooltip('Аккаунт'));
      expect(find.text('Выйти без сохранения?'), findsNothing);
      expect(find.text('Account'), findsOneWidget);
    });
  }

  // EDT-01: the reason of a refused submission used to stay far above the
  // visible part of the form. It is shown on screen, and what was entered
  // stays in the form.
  for (final (width, scale) in [(390, 1.0), (320, 1.5)]) {
    testWidgets('Submitting without a surname shows the reason – '
        '$width ×$scale', (tester) async {
      await fixture.showEditor(
        tester,
        Brightness.light,
        width.toDouble(),
        fresh: true,
        scale: scale,
      );
      await tester.enterText(find.byType(TextField).at(1), 'Вера');
      await tester.pumpAndSettle();
      await tap(tester, find.text('К разделам анкеты'));
      await tap(tester, find.text('Отправить на модерацию'));
      expect(find.text('Заполни фамилию').hitTestable(), findsOneWidget);
      await tap(tester, item('studio-basics'));
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).at(1))
            .controller
            .text,
        'Вера',
        reason: 'A refused submission keeps the entered values.',
      );
      expect(
        find.text('Заполни фамилию').hitTestable(),
        findsOneWidget,
        reason: 'The reason stays on screen inside a section too.',
      );
    });
  }

  // EDT-10: a failed save used to add the exception code and type to the
  // message. The form shows the reason and the next step in the person's
  // language and nothing from the inside of the app. The fixture has no
  // signed-in account, so the save stops before any request is made.
  for (final (lang, save, reason) in [
    ('ru', 'Сохранить', 'Вход не выполнен. Войдите в аккаунт и повторите.'),
    ('en', 'Save', 'You’re signed out. Sign in and try again.'),
  ]) {
    testWidgets('A failed save shows the reason without internals – $lang', (
      tester,
    ) async {
      await fixture.showEditor(
        tester,
        Brightness.light,
        390,
        fresh: false,
        lang: lang,
      );
      await tap(tester, find.text(save));
      expect(find.text(reason).hitTestable(), findsOneWidget);
      for (final internal in ['code:', 'type:', 'Exception', 'noUser']) {
        expect(find.textContaining(internal), findsNothing, reason: internal);
      }
    });
  }

  // EDT-08: every saved video started a player of its own for the thumbnail,
  // even when a preview picture was stored, and a video that did not open
  // left a spinner turning for as long as the page stayed open.
  testWidgets('A video with a stored preview does not start a player', (
    tester,
  ) async {
    final player = useVideoStub();
    await fixture.showEditor(
      tester,
      Brightness.light,
      390,
      fresh: false,
      profile: {
        'video_urls': ['https://example.invalid/clip.mp4'],
        'video_preview_urls': ['https://example.invalid/photo.jpg?look'],
      },
    );
    // Settles only when nothing on the page keeps animating.
    await tap(tester, item('studio-videos'));
    expect(player.urls, isEmpty);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.play_arrow), findsWidgets);
  });

  testWidgets('A video that does not open shows a plain tile', (tester) async {
    const clip = 'https://example.invalid/clip.mp4';
    final player = useVideoStub();
    await fixture.showEditor(
      tester,
      Brightness.light,
      390,
      fresh: false,
      profile: {
        'video_urls': [clip],
      },
    );
    final section = item('studio-videos');
    await tester.ensureVisible(section);
    await tester.pumpAndSettle();
    await tester.tap(section);
    // The video is opening: the spinner turns, so the page never settles.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(player.urls, [clip]);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    player.events.addError(
      PlatformException(code: 'VideoError', message: 'Test error'),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byIcon(Icons.videocam), findsOneWidget);
  });

  testWidgets('Casting shortcut goes directly to measurements', (tester) async {
    await fixture.showEditor(
      tester,
      Brightness.light,
      390,
      fresh: false,
      focusField: 'height',
    );
    expect(find.text('175').hitTestable(), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '179');
    await tap(tester, find.byTooltip('Анкета'));
    expect(find.text('179 см'), findsOneWidget);
    await tap(tester, find.text('Добавить видеовизитку'));
    expect(find.text('Видео'), findsOneWidget);
  });

  testWidgets('Admin creation uses save instead of owner submission', (
    tester,
  ) async {
    await fixture.showEditor(
      tester,
      Brightness.light,
      390,
      fresh: true,
      admin: true,
    );
    await tap(tester, find.text('К разделам анкеты'));
    expect(find.text('Сохранить'), findsOneWidget);
    expect(find.text('Отправить на модерацию'), findsNothing);
  });
  testWidgets(
    'Moderation comments stay in editor; pending files are not in preview',
    (tester) async {
      await fixture.showEditor(
        tester,
        Brightness.dark,
        390,
        fresh: false,
        profile: {
          'status': 'rejected',
          'moderation_comment': 'Замените фото',
          'pending_photo_urls': ['https://example.invalid/photo.jpg?look'],
          'photo_urls': ['https://example.invalid/photo.jpg'],
        },
      );
      expect(find.text('Отклонено'), findsOneWidget);
      expect(find.text('Замените фото'), findsOneWidget);
      await tap(tester, item('studio-portfolio'));
      expect(find.text('НА МОДЕРАЦИИ'), findsOneWidget);
      await tap(tester, find.byTooltip('Предпросмотр анкеты'));
      expect(find.text('Фото 1'), findsOneWidget);
      expect(find.text('Замените фото'), findsNothing);
    },
  );

  testWidgets(
    'Incomplete profile: tips lead to the missing section and do not submit',
    (tester) async {
      await fixture.showEditor(
        tester,
        Brightness.light,
        390,
        fresh: false,
        profile: {'height': 0, 'city': '', 'eye_color': ''},
      );
      await tap(tester, find.text('Заполнено').first);
      expect(find.text('Дополнить основные данные'), findsOneWidget);
      await tap(tester, find.text('Дополнить параметры'));
      expect(find.text('Параметры'), findsOneWidget);
      expect(find.byType(TextField), findsNWidgets(7));
    },
  );

  for (final theme in Brightness.values) {
    final mode = theme.name;
    testWidgets('Studio $mode – mobile overview, sections, local preview', (
      tester,
    ) async {
      await fixture.showEditor(tester, theme, 390, fresh: false);
      expect(find.text('В каталоге'), findsOneWidget);
      await fixture.snapshotEditor(tester, 'edit-$mode-390');
      for (final key in [
        'portfolio',
        'videos',
        'measurements',
        'rates',
        'availability',
        'about',
        'basics',
      ]) {
        await tap(tester, item('studio-$key'));
        if (key == 'portfolio') {
          await fixture.snapshotEditor(tester, 'portfolio-$mode-390');
        }
        if (key == 'basics') {
          await tester.enterText(find.byType(TextField).at(1), 'Вера');
          await tester.pumpAndSettle();
          await tap(tester, find.byTooltip('Предпросмотр анкеты'));
          expect(find.textContaining('Вера'), findsOneWidget);
          await tap(tester, item('preview-2'));
          expect(find.textContaining('Съёмки для каталогов'), findsOneWidget);
          await tap(tester, find.byTooltip('Редактор'));
        }
        await tap(tester, find.text('К разделам анкеты'));
      }
      expect(find.textContaining('Вера'), findsOneWidget);
    });

    testWidgets('Studio $mode – create, combine and change professions', (
      tester,
    ) async {
      await fixture.showEditor(tester, theme, 390, fresh: true);
      await fixture.snapshotEditor(tester, 'create-$mode-390');
      expect(find.text('Черновик'), findsOneWidget);
      await tap(tester, item('role-photographer'));
      await tap(tester, item('role-model'));
      await tap(tester, find.text('К разделам анкеты'));
      expect(item('studio-measurements'), findsNothing);
      expect(find.text('Отправить на модерацию'), findsOneWidget);
      await tap(tester, item('studio-about'));
      expect(find.byType(TextField), findsNWidgets(6));
    });

    testWidgets(
      'Studio $mode – desktop live changes, photo and experience tabs',
      (tester) async {
        await fixture.showEditor(tester, theme, 1440, fresh: false);
        await fixture.snapshotEditor(tester, 'edit-$mode-1440');
        await tester.enterText(find.byType(TextField).at(1), 'Вера');
        await tester.pumpAndSettle();
        expect(find.textContaining('Вера'), findsAtLeastNWidgets(2));
        await tap(tester, item('studio-portfolio'));
        await tap(tester, item('preview-2'));
        expect(find.textContaining('Съёмки для каталогов'), findsOneWidget);
        await tap(tester, item('preview-1'));
        expect(find.text('Пока нет видео'), findsOneWidget);
      },
    );
  }
}
