import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../auth.dart';
import 'discover.dart';
import 'models.dart';
import 'state.dart';
import 'widgets.dart';

Future<List<Media>> _list(Api api, String path) async => ((await api.get(path)) as List).map((e) => Media.fromJson(e)).toList();

/// Újdonságok: a legutóbb a könyvtárba került filmek és sorozatok.
class RecentScreen extends StatelessWidget {
  const RecentScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Újdonságok')),
        body: Load<List<Media>>(
          load: () => _list(context.read<Api>(), '/api/library/recent?take=50'),
          builder: (_, l) => GridView.builder(padding: const EdgeInsets.all(16), gridDelegate: posterGrid, itemCount: l.length, itemBuilder: (_, i) => Poster(l[i], width: double.infinity)),
        ),
      );
}

/// Kedvencek és a Felfedezésből jelölt, még nem letöltött címek.
class FavoritesScreen extends StatelessWidget {
  const FavoritesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final watch = context.watch<MediaState>().watchlist;
    final canGet = context.read<AuthState>().me?.can('torrents.create') ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Kedvencek')),
      body: Load<List<Media>>(
        load: () => _list(context.read<Api>(), '/api/library/favorites'),
        builder: (_, l) => CustomScrollView(slivers: [
          if (l.isEmpty) const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(16), child: Text('Még nincs kedvenc elem.', style: TextStyle(color: Colors.white54)))),
          SliverPadding(padding: const EdgeInsets.all(16), sliver: SliverGrid.builder(gridDelegate: posterGrid, itemCount: l.length, itemBuilder: (_, i) => Poster(l[i], width: double.infinity))),
          if (watch.isNotEmpty) ...[
            const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 0), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Figyelőlista', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
              Text('A Felfedezésben jelölt, még nem letöltött címek', style: TextStyle(color: Colors.white54, fontSize: 13)),
            ]))),
            SliverPadding(padding: const EdgeInsets.all(16), sliver: SliverGrid.builder(
              gridDelegate: posterGrid, itemCount: watch.length,
              itemBuilder: (_, i) => DiscoverCard(watch[i], badges: false, onTap: canGet ? () => showSources(context, watch[i]) : null),
            )),
          ],
        ]),
      ),
    );
  }
}
