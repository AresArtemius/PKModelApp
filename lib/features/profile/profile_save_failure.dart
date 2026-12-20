import 'package:supabase_flutter/supabase_flutter.dart';

import 'my_profile_controller.dart';

/// A failed profile save as it is reported for diagnostics.
///
/// Only the kind of failure, its code and the short message are kept. The
/// details of a database error are left out on purpose: they can quote the
/// whole row with a person's name, date of birth and resume. So is anything
/// after a colon in the message, where a rejected value is quoted.
class ProfileSaveFailure implements Exception {
  ProfileSaveFailure(Object error) : summary = profileSaveFailureSummary(error);

  final String summary;

  @override
  String toString() => 'ProfileSaveFailure: $summary';
}

String profileSaveFailureSummary(Object error) {
  if (error is MyProfileException) return 'profile ${error.code.name}';
  if (error is PostgrestException) {
    return _summary('database', error.code, error.message);
  }
  if (error is StorageException) {
    return _summary('storage', error.statusCode, error.message);
  }
  return '${error.runtimeType}';
}

String _summary(String kind, String? code, String message) {
  final cleanCode = (code ?? '').trim();
  var text = message.split('\n').first;
  final colon = text.indexOf(':');
  if (colon >= 0) text = text.substring(0, colon);
  text = text.trim();
  if (text.length > 160) text = text.substring(0, 160);
  return [
    kind,
    if (cleanCode.isNotEmpty) cleanCode,
    if (text.isNotEmpty) '– $text',
  ].join(' ');
}
