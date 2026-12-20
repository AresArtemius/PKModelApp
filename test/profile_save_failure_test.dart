import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/features/profile/my_profile_controller.dart';
import 'package:modelapp/features/profile/profile_save_failure.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// EDT-10: the form no longer shows why a save failed, so the cause is
/// reported for diagnostics. The report must not carry what the person typed.
void main() {
  test('a database refusal keeps its code and message, not the row', () {
    const error = PostgrestException(
      message:
          'new row for relation "profiles" violates check constraint '
          '"profiles_cover_photo_focal_x_check"',
      code: '23514',
      details: 'Failing row contains (Fixture Surname, 2001-02-01, private).',
      hint: 'private hint',
    );

    final summary = profileSaveFailureSummary(error);

    expect(
      summary,
      'database 23514 – new row for relation "profiles" violates check '
      'constraint "profiles_cover_photo_focal_x_check"',
    );
    expect(summary, isNot(contains('Fixture Surname')));
    expect(summary, isNot(contains('private')));
    expect(ProfileSaveFailure(error).toString(), 'ProfileSaveFailure: $summary');
  });

  test('a rejected value quoted after a colon is left out', () {
    const error = PostgrestException(
      message: 'invalid input syntax for type integer: "typed by a person"',
      code: '22P02',
    );

    expect(
      profileSaveFailureSummary(error),
      'database 22P02 – invalid input syntax for type integer',
    );
  });

  test('a storage refusal keeps its status and message', () {
    const error = StorageException(
      'Payload too large',
      statusCode: '413',
      error: 'private',
    );

    expect(profileSaveFailureSummary(error), 'storage 413 – Payload too large');
  });

  test('a long or multi-line message is cut', () {
    final error = PostgrestException(message: '${'a' * 400}\nsecond line');

    final summary = profileSaveFailureSummary(error);

    expect(summary, 'database – ${'a' * 160}');
    expect(summary, isNot(contains('second line')));
  });

  test('any other failure is reported by its kind only', () {
    expect(profileSaveFailureSummary(StateError('typed by a person')), 'StateError');
    expect(
      profileSaveFailureSummary(MyProfileException(MyProfileError.noUser)),
      'profile noUser',
    );
  });
}
