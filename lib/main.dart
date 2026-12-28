import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'api.dart';
import 'audio.dart';
import 'auth.dart';
import 'catalog.dart';
import 'library_state.dart';
import 'media/shell.dart';
import 'media/state.dart';
import 'modes.dart';
import 'settings.dart';
import 'screens/categories.dart';
import 'screens/chooser.dart';
import 'screens/files.dart';
import 'screens/home.dart';
import 'screens/home_assistant.dart';
import 'screens/library.dart';
import 'screens/player.dart';
import 'screens/search.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = Settings();
  try { await settings.load().timeout(const Duration(seconds: 3)); } catch (_) {}
  final api = Api();
  final auth = AuthState(api)..init();
  // Háttér-lejátszás: értesítés + lezárt képernyős vezérlők a hangoskönyvekhez.
  try {
    await JustAudioBackground.init(androidNotificationChannelId: 'org.thomaswolf.bookshelf.audio', androidNotificationChannelName: 'Hangoskönyv', androidNotificationOngoing: true);
  } catch (_) {}
  final lib = LibraryState(api);
  runApp(MultiProvider(providers: [
    Provider<Api>.value(value: api),
    Provider<Catalog>.value(value: Catalog()),
    ChangeNotifierProvider.value(value: auth),
    ChangeNotifierProvider.value(value: settings),
    ChangeNotifierProvider.value(value: lib),
    ChangeNotifierProvider(create: (_) => AudioState(lib)),
    ChangeNotifierProvider(create: (_) => MediaState(api)),
  ], child: const BookshelfApp()));
}

const accent = Color(0xFFE5A00D);
const bg = Color(0xFF0B0B0F);
const surface = Color(0xFF16161D);
const placeholder = Color(0xFF1E1E28);

final appTheme = ThemeData(
  brightness: Brightness.dark,
  scaffoldBackgroundColor: bg,
  colorScheme: const ColorScheme.dark(
    primary: accent, onPrimary: Colors.black, secondary: accent, onSecondary: Colors.black, surface: surface,
    // ezek nélkül a Flutter türkiz alapszíne jelenne meg a gombokon és a folyamatjelzőkön
    secondaryContainer: Color(0xFF2A2A35), onSecondaryContainer: Colors.white, outline: Colors.white24, outlineVariant: Colors.white12, onSurfaceVariant: Colors.white70,
  ),
  progressIndicatorTheme: const ProgressIndicatorThemeData(linearTrackColor: Colors.white12),
  appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, elevation: 0, scrolledUnderElevation: 0),
  navigationBarTheme: const NavigationBarThemeData(backgroundColor: Color(0xFF111116), indicatorColor: Color(0x33E5A00D)),
  inputDecorationTheme: InputDecorationTheme(
    filled: true, fillColor: surface,
    border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
  ),
  pageTransitionsTheme: const PageTransitionsTheme(builders: {
    TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
  }),
  useMaterial3: true,
);

class BookshelfApp extends StatelessWidget {
  const BookshelfApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'MediaHub',
        debugShowCheckedModeBanner: false,
        theme: appTheme,
        home: const Root(),
      );
}

class Root extends StatelessWidget {
  const Root({super.key});
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AuthState>();
    return switch (a.phase) {
      AuthPhase.loading => const Scaffold(body: Center(child: CircularProgressIndicator())),
      AuthPhase.signedOut => (() {
          final au = context.read<AudioState>();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (au.current != null) au.stop(); // kijelentkezéskor a régi tokenes stream leáll
            appMode.value = null; // új belépés után ismét a választó jön
            if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst); // ne maradjon nyitva aloldal a belépő felett
          });
          return _Login(a);
        })(),
      AuthPhase.ready => a.me?.status == 'Approved' ? const _Modes() : const Scaffold(body: Center(child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('A fiókod jóváhagyásra vár.\nAz adminisztrátor hamarosan engedélyezi.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70, fontSize: 16))))),
    };
  }
}

/// Belépés után a választó, majd a kiválasztott rész; a rendszer Vissza gombja a választóhoz visz.
class _Modes extends StatelessWidget {
  const _Modes();
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppMode?>(
        valueListenable: appMode,
        builder: (_, m, _) => switch (m) {
          null => const ModeChooser(),
          AppMode.home => const HomeAssistantScreen(), // saját Vissza-kezelés (WebView előzmények)
          _ => PopScope(
              canPop: false,
              onPopInvokedWithResult: (didPop, _) { if (!didPop) appMode.value = null; },
              child: switch (m) { AppMode.media => const MediaShell(), AppMode.files => const FilesScreen(), _ => const Shell() },
            ),
        },
      );
}

class _Login extends StatelessWidget {
  final AuthState a;
  const _Login(this.a);
  @override
  Widget build(BuildContext context) => Scaffold(
        body: Container(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2A1E05), bg], stops: [0, .6])),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Image.asset('assets/icon/icon_fg.png', width: 150, height: 150, cacheWidth: 450),
                const SizedBox(height: 24),
                const Text('MediaHub', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, letterSpacing: -1)),
                const SizedBox(height: 8),
                const Text('Könyvek, filmek, okosotthon egy helyen', style: TextStyle(color: Colors.white60, fontSize: 16)),
                const SizedBox(height: 40),
                FilledButton.icon(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16), foregroundColor: Colors.black),
                  onPressed: a.login, icon: const Icon(Icons.login), label: const Text('Belépés Google-lel', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                if (a.error != null) Padding(padding: const EdgeInsets.only(top: 16), child: Text(a.error!, style: const TextStyle(color: Colors.redAccent), textAlign: TextAlign.center)),
              ]),
            ),
          ),
        ),
      );
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int i = 0;
  ReadLang? _warmed;

  @override
  void initState() {
    super.initState();
    // Induláskor egy frissítés: Folytatás kártya és az automatikus Wi-Fi mentés is ebből dolgozik.
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) context.read<LibraryState>().refresh(); });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Háttér-előtöltés (adatok + borítók) az aktuális nyelvre; nyelvváltáskor újra.
    final lang = context.watch<Settings>().lang;
    if (_warmed != lang) {
      _warmed = lang;
      final cat = context.read<Catalog>();
      Future.delayed(const Duration(seconds: 2), () => cat.warmUp(lang));
    }
  }
  static const _pages = [HomeScreen(), CategoriesScreen(), SearchScreen(), LibraryScreen()];
  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(index: i, children: _pages),
        bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [const MiniPlayer(), NavigationBar(
          selectedIndex: i,
          onDestinationSelected: (v) => v == _pages.length ? appMode.value = null : setState(() => i = v),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.auto_stories_outlined), selectedIcon: Icon(Icons.auto_stories), label: 'Felfedezés'),
            NavigationDestination(icon: Icon(Icons.grid_view_outlined), selectedIcon: Icon(Icons.grid_view_rounded), label: 'Kategóriák'),
            NavigationDestination(icon: Icon(Icons.search), label: 'Keresés'),
            NavigationDestination(icon: Icon(Icons.bookmarks_outlined), selectedIcon: Icon(Icons.bookmarks), label: 'Könyvtáram'),
            switchDestination,
          ],
        )]),
      );
}
