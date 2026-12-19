import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

/// Keep all shoot dates and the year. Don't reinterpret free-form dates or
/// normalize an invalid calendar day to a different day.
String formatCastingDates(BuildContext context, String raw) {
  final format = DateFormat.yMMMMd(
    Localizations.localeOf(context).languageCode,
  );
  return raw
      .split(', ')
      .map((part) {
        final date = DateTime.tryParse(part);
        if (date == null || date.toIso8601String().split('T').first != part) {
          return part;
        }
        return format.format(date);
      })
      .join(' · ');
}
