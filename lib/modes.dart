import 'package:flutter/foundation.dart';

/// Az app részei. A belépés utáni választó állítja be; null = a választó látszik.
enum AppMode { books, media, home, files }

final appMode = ValueNotifier<AppMode?>(null);
