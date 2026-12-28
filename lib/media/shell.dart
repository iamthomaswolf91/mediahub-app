import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../auth.dart';
import '../main.dart' show accent;
import '../modes.dart';
import '../screens/player.dart' show MiniPlayer;
import 'discover.dart';
import 'downloads.dart';
import 'favorites.dart';
import 'home.dart';
import 'library.dart';
import 'profile.dart';
import 'state.dart';

/// Médiaközpont: filmek és sorozatok a MediaHub szerverről, a webes felület menüjével.
class MediaShell extends StatefulWidget {
  const MediaShell({super.key});
  @override
  State<MediaShell> createState() => _MediaShellState();
}

class _MediaShellState extends State<MediaShell> {
  late final MediaState st = context.read<MediaState>();
  int tab = 0;
  final seen = <int>{0}; // egy fül csak az első megnyitásakor töltődik be

  @override
  void initState() { super.initState(); final me = context.read<AuthState>().me; if (me != null) st.start(me); }
  @override
  void dispose() { st.stop(); super.dispose(); }

  void _go(int i) => setState(() { tab = i; seen.add(i); });

  @override
  Widget build(BuildContext context) {
    final me = context.watch<AuthState>().me;
    if (me == null) return const SizedBox.shrink();
    final pages = <(String, IconData, Widget)>[
      ('Főoldal', Icons.home_outlined, const HomeScreen()),
      ('Filmek', Icons.movie_outlined, const LibraryScreen(type: 'Movie', title: 'Filmek')),
      ('Sorozatok', Icons.tv, const LibraryScreen(type: 'Series', title: 'Sorozatok')),
      if (me.can('torrents.create')) ('Felfedezés', Icons.explore_outlined, const DiscoverScreen()),
      if (me.can('torrents.read')) ('Letöltések', Icons.download_outlined, const DownloadsScreen()),
    ];
    if (tab >= pages.length) tab = 0;
    void open(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 50, titleSpacing: 0,
        leading: IconButton(tooltip: 'Váltás', onPressed: () => appMode.value = null, icon: const Icon(Icons.apps_rounded, color: accent)),
        title: const Text('Médiaközpont', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        actions: [
          Builder(builder: (c) {
            final (n, avg) = c.select<MediaState, (int, double)>((s) => s.activeDownloads);
            if (n == 0) return const SizedBox.shrink();
            return Center(child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => _go(pages.length - 1),
              child: Semantics(label: '$n futó letöltés', child: Container(
                margin: const EdgeInsets.only(left: 6), padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(color: accent.withValues(alpha: .2), borderRadius: BorderRadius.circular(20)),
                child: Text('↓ $n · ${(avg * 100).round()}%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
              )),
            ));
          }),
          IconButton(visualDensity: VisualDensity.compact, tooltip: 'Újdonságok', onPressed: () => open(const RecentScreen()), icon: const Icon(Icons.schedule)),
          IconButton(visualDensity: VisualDensity.compact, tooltip: 'Kedvencek', onPressed: () => open(const FavoritesScreen()), icon: const Icon(Icons.favorite_border)),
          IconButton(visualDensity: VisualDensity.compact, tooltip: 'Médiabeállítások', onPressed: () => open(const MediaProfileScreen()), icon: const Icon(Icons.tune)),
        ],
      ),
      body: IndexedStack(index: tab, children: [
        for (final (i, p) in pages.indexed)
          // A Letöltések 5 mp-enként frissít: csak addig él, amíg látszik.
          i == tab || (seen.contains(i) && p.$3 is! DownloadsScreen) ? p.$3 : const SizedBox.shrink(),
      ]),
      bottomNavigationBar: Column(mainAxisSize: MainAxisSize.min, children: [
        const MiniPlayer(),
        NavigationBar(
          selectedIndex: tab,
          labelTextStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 11.5, overflow: TextOverflow.ellipsis)),
          onDestinationSelected: _go,
          destinations: [for (final p in pages) NavigationDestination(icon: Icon(p.$2), label: p.$1)],
        ),
      ]),
    );
  }
}
