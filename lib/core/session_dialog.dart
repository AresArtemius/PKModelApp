import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'auth_providers.dart';

/// Hide private details immediately on sign-out or account switch. Remove
/// only this dialog, even if a different route is now on top of it.
Future<T?> showSessionDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final scope = ProviderScope.containerOf(context, listen: false);
  final owner = scope.read(currentUserIdProvider);
  if (owner == null || owner.isEmpty) return Future.value();
  return showDialog<T>(
    context: context,
    builder: (dialog) => UncontrolledProviderScope(
      container: scope,
      child: Consumer(
        builder: (context, ref, _) {
          if (ref.watch(currentUserIdProvider) == owner) {
            return builder(context);
          }
          final route = ModalRoute.of(dialog)!;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (route.isActive) route.navigator?.removeRoute(route);
          });
          return const SizedBox.shrink();
        },
      ),
    ),
  );
}
