import 'config_local.dart';

/// Szerver címe. Alapérték: config_local.dart; felülírható: flutter run --dart-define=API_BASE=http://192.168.0.5
const apiBase = String.fromEnvironment('API_BASE', defaultValue: localApiBase);
const callbackScheme = 'bookshelf';
