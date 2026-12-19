import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Also read by web/index.html before the Flutter engine starts.
const _key = 'pk_theme_mode';

Future<ThemeMode> loadAppearance() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return switch (prefs.getString(_key)) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
  } catch (_) {
    // Private browsing or a damaged preference must not block startup.
    return ThemeMode.system;
  }
}

final initialAppearanceProvider = Provider<ThemeMode>((_) => ThemeMode.system);

final appearanceProvider =
    StateNotifierProvider<AppearanceController, ThemeMode>(
      (ref) => AppearanceController(ref.watch(initialAppearanceProvider)),
    );

class AppearanceController extends StateNotifier<ThemeMode> {
  AppearanceController(super.state);

  Future<bool> select(ThemeMode mode) async {
    state = mode;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted || state != mode) return true;
      return await prefs.setString(_key, mode.name);
    } catch (_) {
      return false;
    }
  }
}
