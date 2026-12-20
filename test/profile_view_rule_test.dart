import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/features/analytics/profile_analytics.dart';

// ANL-05: which openings of a profile are views of it. The number is shown to
// the owner as interest from others.
void main() {
  bool counts(String owner, String? viewer, {bool fromAdmin = false}) =>
      countsAsProfileView(
        ownerId: owner,
        viewerId: viewer,
        fromAdmin: fromAdmin,
      );

  test('Another account and a guest count', () {
    expect(counts('owner', 'visitor'), isTrue);
    expect(counts('owner', null), isTrue);
    expect(counts('owner', ''), isTrue);
  });

  test('The owner does not count, however the ids are padded', () {
    expect(counts('owner', 'owner'), isFalse);
    expect(counts(' owner ', 'owner'), isFalse);
    expect(counts('owner', ' owner '), isFalse);
  });

  test('From the admin desk nobody counts', () {
    expect(counts('owner', 'staff', fromAdmin: true), isFalse);
    expect(counts('owner', null, fromAdmin: true), isFalse);
    expect(counts('', 'staff', fromAdmin: true), isFalse);
  });

  test('A profile whose owner is unknown still counts', () {
    expect(counts('', 'visitor'), isTrue);
    expect(counts('', null), isTrue);
    expect(counts('  ', ''), isTrue);
  });
}
