/// Only internal casting routes can carry a private response target.
/// Public links and chat/selection invitations keep their own destinations.
bool isCastingRoute(String route) {
  final uri = Uri.tryParse(route);
  return uri != null &&
      !uri.hasScheme &&
      !uri.hasAuthority &&
      uri.path == '/castings' &&
      !uri.hasFragment;
}

String castingNotificationRoute(String route, dynamic data) {
  if (!isCastingRoute(route) || data is! Map) return route;
  final uri = Uri.parse(route);
  final query = {...uri.queryParameters};
  final casting = data['casting_id']?.toString().trim() ?? '';
  final profile = data['profile_id']?.toString().trim() ?? '';
  if (casting.isNotEmpty) query.putIfAbsent('casting', () => casting);
  if (query['casting'] == null || profile.isEmpty) {
    return query.isEmpty
        ? route
        : uri.replace(queryParameters: query).toString();
  }
  query.putIfAbsent('profile', () => profile);
  return uri.replace(queryParameters: query).toString();
}

bool isCastingActionNotice(Map<String, dynamic> row) {
  if (!isCastingRoute(row['route']?.toString() ?? '')) return false;
  final data = row['data'];
  return switch (row['type']) {
    'casting_invitation' || 'casting_callback' || 'casting_request' => true,
    _ =>
      data is Map &&
          (data['status'] == 'invited' || data['status'] == 'callback'),
  };
}
