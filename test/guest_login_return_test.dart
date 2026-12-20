import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/go_router_provider.dart';
import 'package:modelapp/core/router.dart';

/// FEED-09, ACC-11: a visitor who opened a shared link to a post, or to an
/// account by id, was sent to sign in and afterwards landed on the feed. The
/// link is remembered now; other closed pages behave as before.
void main() {
  String? next(String location) =>
      Uri.parse(loginForGuest(Uri.parse(location))).queryParameters['next'];

  test('a shared post link is remembered through sign-in', () {
    expect(loginForGuest(Uri.parse('/post/demo')), '/login?next=%2Fpost%2Fdemo');
    expect(next('/post/demo'), '/post/demo');
  });

  test('an account opened by id is remembered through sign-in', () {
    expect(next('/u/00000000-0000-4000-8000-0000000000a1'),
        '/u/00000000-0000-4000-8000-0000000000a1');
  });

  test('other closed pages lead to plain sign-in as before', () {
    for (final location in [
      Routes.admin,
      Routes.accountProfile,
      Routes.billing,
      '/postscript',
      '/unknown',
    ]) {
      expect(loginForGuest(Uri.parse(location)), Routes.login, reason: location);
    }
  });
}
