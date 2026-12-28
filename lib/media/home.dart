import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../auth.dart';
import '../main.dart' show accent, bg;
import 'detail.dart';
import 'discover.dart' show fmtDate, showSources;
import 'favorites.dart';
import 'models.dart';
import 'state.dart' show DiscoverItem;
import 'widgets.dart';

/// Egy meglévő sorozat frissen megjelent, még hiányzó részei.
class NewEpisode {
  final String mediaId, airDate;
  final int count, season, episode;
  final DiscoverItem item;
  NewEpisode.fromJson(Map<String, dynamic> j) : mediaId = j['mediaId'], airDate = j['airDate'], count = j['count'], season = j['season'], episode = j['episode'], item = DiscoverItem.fromJson(j['item']);
}

/// Letöltési joggal a forráskereső nyílik, különben az adatlap.
class NewEpisodesShelf extends StatefulWidget {
  const NewEpisodesShelf({super.key});
  @override
  State<NewEpisodesShelf> createState() => _NewEpisodesShelfState();
}

class _NewEpisodesShelfState extends State<NewEpisodesShelf> {
  List<NewEpisode> items = [];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    try {
      final l = await context.read<Api>().get('/api/library/new-episodes', timeout: const Duration(seconds: 60)) as List;
      if (mounted) setState(() => items = [for (final x in l) NewEpisode.fromJson(x)]);
    } catch (_) {} // kiegészítő sáv: hiba esetén egyszerűen nem látszik
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final api = context.read<Api>();
    final grab = context.read<AuthState>().me?.can('torrents.create') ?? false;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 22, 16, 10), child: Text('Új részek (${items.length})', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700))),
      SizedBox(height: 262, child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16), scrollDirection: Axis.horizontal, itemCount: items.length, separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (_, i) {
          final n = items[i];
          return SizedBox(width: 134, child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => grab ? showSources(context, n.item, direct: true) : Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(id: n.mediaId))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(14), child: Stack(fit: StackFit.expand, children: [
                NetImage(api.imageUrl(n.mediaId), cacheWidth: 400, fallback: TitleFallback(n.item.title)),
                Positioned(left: 6, top: 6, child: Tag('${n.count} új rész', color: accent, solid: true)),
              ]))),
              const SizedBox(height: 6),
              Text(n.item.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
              Text('${n.season}. évad ${n.episode}. rész', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: Colors.white60)),
              Text(fmtDate(n.airDate) ?? '', maxLines: 1, style: const TextStyle(fontSize: 12, color: Colors.white60)),
            ]),
          ));
        },
      )),
    ]);
  }
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final api = context.read<Api>();
    Future<List<Media>> list(String path) async => ((await api.get(path)) as List).map((e) => Media.fromJson(e)).toList();
    void open(Widget w) => Navigator.push(context, MaterialPageRoute(builder: (_) => w));
    return Load<List<List<Media>>>(
      load: () => Future.wait([
        list('/api/playback/continue').catchError((_) => <Media>[]), // lejátszási jog nélkül is legyen főoldal
        list('/api/library/recent?type=Movie&take=20'), list('/api/library/recent?type=Series&take=20'), list('/api/library/favorites'),
      ]),
      builder: (_, d) {
        final hero = d[1].firstOrNull ?? d[2].firstOrNull;
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          if (hero != null) _Hero(hero, () => open(DetailScreen(id: hero.id))),
          NewEpisodesShelf(key: ObjectKey(d)), // frissítéskor ez is újratölt
          Shelf('Megkezdett', d[0]),
          Shelf('Legújabb filmek', d[1], onAll: () => open(const RecentScreen())),
          Shelf('Legújabb sorozatok', d[2], onAll: () => open(const RecentScreen())),
          Shelf('Kedvenceid', d[3], onAll: () => open(const FavoritesScreen())),
          if (hero == null) const Padding(padding: EdgeInsets.all(32), child: Text('A könyvtár még üres. Tölts le valamit a Felfedezésből.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54))),
        ]);
      },
    );
  }
}

class _Hero extends StatelessWidget {
  final Media m;
  final VoidCallback onTap;
  const _Hero(this.m, this.onTap);
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: onTap,
        child: SizedBox(
          height: 340,
          child: Stack(fit: StackFit.expand, children: [
            NetImage(context.read<Api>().imageUrl(m.id, type: 'Backdrop'), cacheWidth: 1280, alignment: const Alignment(0, -.6)),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Color(0x990B0B0F), bg], stops: [.2, .6, 1]))),
            Positioned(left: 16, right: 16, bottom: 8, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 30, height: 1.1, fontWeight: FontWeight.w800, letterSpacing: -.5)),
              if (m.overview?.isNotEmpty ?? false) Padding(padding: const EdgeInsets.only(top: 8), child: Text(m.overview!, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, height: 1.35))),
              const SizedBox(height: 12),
              FilledButton.icon(style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black), onPressed: onTap, icon: const Icon(Icons.play_arrow_rounded), label: const Text('Megnézem')),
            ])),
          ]),
        ),
      );
}
