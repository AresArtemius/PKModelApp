import 'package:flutter_test/flutter_test.dart';
import 'package:modelapp/core/go_router_provider.dart';
import 'package:modelapp/core/router.dart';

/// FEED-09, ACC-11. A visitor who opened a link to an account by id was sent
/// to sign in and afterwards landed on the feed; the link is remembered now.
/// A post page is open to a guest (decision of 20.12.2026): what the guest
/// sees there is decided by the server.
void main() {
  String? next(String location) =>
      Uri.parse(loginForGuest(Uri.parse(location))).queryParameters['next'];

  test('a guest may open a post page and the pages that were open before', () {
    for (final path in [
      '/post/demo',
      '/p/demo',
      '/s/demo',
      '/@studio',
      '/model/demo',
      Routes.search,
      Routes.castings,
      Routes.privacyPolicy,
      Routes.login,
    ]) {
      expect(guestMayOpen(path), isTrue, reason: path);
    }
  });

  test('the rest stays closed to a guest', () {
    for (final path in [
      Routes.feed,
      Routes.chats,
      Routes.me,
      Routes.following,
      Routes.admin,
      Routes.accountProfile,
      Routes.billing,
      '/u/00000000-0000-4000-8000-0000000000a1',
      '/postscript',
      '/post',
      '/unknown',
    ]) {
      expect(guestMayOpen(path), isFalse, reason: path);
    }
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
      '/post/demo',
      '/postscript',
      '/unknown',
    ]) {
      expect(loginForGuest(Uri.parse(location)), Routes.login, reason: location);
    }
  });
}
