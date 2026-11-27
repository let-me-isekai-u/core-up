import 'package:flutter/material.dart';
import '../core/storage/local_storage_service.dart';

/// Device preference shared by Guest and signed-in users. No account/API writes.
class ThemeProvider extends ChangeNotifier {
  ThemeProvider(this.storage);
  final LocalStorageService storage;
  ThemeMode _mode = ThemeMode.dark;
  bool _saving = false;
  ThemeMode get mode => _mode;
  bool get saving => _saving;

  Future<void> load() async {
    ThemeMode savedMode;
    try {
      savedMode = await storage.themeMode() == 'light'
          ? ThemeMode.light
          : ThemeMode.dark;
    } catch (_) {
      savedMode = ThemeMode.dark;
    }
    if (_mode == savedMode) return;
    _mode = savedMode;
    notifyListeners();
  }

  Future<bool> select(ThemeMode mode) async {
    if (_saving) return false;
    if (_mode == mode) return true;
    _saving = true;
    notifyListeners();
    try {
      await storage.saveThemeMode(mode == ThemeMode.light ? 'light' : 'dark');
      _mode = mode;
      return true;
    } catch (_) {
      return false;
    } finally {
      _saving = false;
      notifyListeners();
    }
  }
}
