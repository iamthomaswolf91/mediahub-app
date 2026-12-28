import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api.dart';
import '../main.dart' show accent, surface;
import 'downloads.dart' show torrentLabel;
import 'models.dart';
import 'profile.dart';
import 'state.dart';
import 'widgets.dart';

class Source {
  final String id, title, indexer;
  final int size, seeders, leechers;
  final List<String> languages;
  final bool seasonPack;
  final int? season;
  final String? huSubtitle;
  Source.fromJson(Map<String, dynamic> j)
      : id = j['resultId'], title = j['title'], indexer = j['indexer'], size = (j['sizeBytes'] as num).toInt(), seeders = j['seeders'], leechers = j['leechers'],
        languages = List<String>.from(j['languages'] ?? []), seasonPack = j['seasonPack'] ?? false, season = j['season'], huSubtitle = j['huSubtitle'];
}

RegExp _rx(String s) => RegExp(s, caseSensitive: false);
final _uhd = _rx(r'2160p|\b4k\b|\buhd\b'), _fhd = _rx(r'1080[pi]'), _hd = _rx('720p'), _sd = _rx(r'480p|\bdvd'),
    _cam = _rx(r'\b(cam|camrip|hdcam|ts|hdts|telesync|tc|telecine|scr|screener)\b'), _disc = _rx('remux|blu-?ray|bdrip|brrip'),
    _web = _rx(r'web[ -]?dl|webrip|\bweb\b|amzn|nf\b'), _tv = _rx('hdrip|hdtv'), _x265 = _rx('x265|hevc|h ?265');

/// Minőség a kiadás nevéből: felbontás + forrás + kodek (a CAM/TS a lista aljára kerül). Azonos a webes pontozással.
(double, String) quality(String title) {
  final t = title.replaceAll(RegExp('[._]'), ' ');
  final (r, label) = _uhd.hasMatch(t) ? (4, '4K') : _fhd.hasMatch(t) ? (3, '1080p') : _hd.hasMatch(t) ? (2, '720p') : _sd.hasMatch(t) ? (1, '480p') : (0, '');
  if (_cam.hasMatch(t)) return (-10, 'CAM/TS');
  final src = _disc.hasMatch(t) ? 3 : _web.hasMatch(t) ? 2 : _tv.hasMatch(t) ? 1 : 0;
  return (r * 10 + src * 2 + (_x265.hasMatch(t) ? .5 : 0), label);
}

const _months = ['Január', 'Február', 'Március', 'Április', 'Május', 'Június', 'Július', 'Augusztus', 'Szeptember', 'Október', 'November', 'December'];
const _short = ['jan.', 'febr.', 'márc.', 'ápr.', 'máj.', 'jún.', 'júl.', 'aug.', 'szept.', 'okt.', 'nov.', 'dec.'];
const _kinds = {'flatrate': 'előfizetéssel', 'free': 'ingyenesen', 'rent': 'bérelhető', 'buy': 'megvásárolható'};
const _defaults = [8, 337, 1899, 119]; // Netflix, Disney+, HBO Max, Prime Video

String? fmtDate(String? d) {
  final t = d == null ? null : DateTime.tryParse(d);
  return t == null || d!.length < 10 ? null : '${t.year}. ${_short[t.month - 1]} ${t.day}.';
}
bool isFuture(String? d) => d != null && d.compareTo(DateTime.now().toIso8601String().substring(0, 10)) > 0;

/// direct: a torrent források rögtön keresnek, akkor is, ha a cím streamingen elérhető.
Future<void> showSources(BuildContext context, DiscoverItem it, {bool direct = false}) =>
    showModalBottomSheet(context: context, isScrollControlled: true, useSafeArea: true, showDragHandle: true, backgroundColor: const Color(0xFF14141A), builder: (_) => _SourcesSheet(item: it, direct: direct));

/// Felfedezés: várható címek, toplista, streaming kínálat, teljes TMDB és saját ajánlások; ha nincs streaming, torrent forrás.
class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});
  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  late final Api api = context.read<Api>();
  late final MediaState st = context.read<MediaState>();
  final text = TextEditingController();
  String scope = 'upcoming', mode = 'movies', animeType = 'tv', sort = 'popularity.desc', q = '', region = '';
  int? year, month, season, genre;
  Set<int>? picked; // null = még nem nyúlt hozzá: a saját előfizetések
  List<(int, String)> genres = [];
  List<DiscoverItem> items = [];
  int page = 0, totalPages = 1, _gen = 0, _genreGen = 0;
  bool loading = false, started = false;
  String? note;
  Object? error;

  bool get anime => mode == 'anime';
  String get type => mode == 'movies' ? 'movie' : mode == 'series' ? 'tv' : animeType;
  bool get searching => q.isNotEmpty;
  Set<int> get selected => picked ?? {...(st.providerIds.isEmpty ? _defaults : st.providerIds)};
  bool get needProviders => (scope == 'streaming' || scope == 'top') && !searching;
  bool get showProviders => needProviders || (scope == 'upcoming' && st.providerIds.isNotEmpty && !searching);

  @override
  void initState() { super.initState(); st.addListener(_prefsReady); _genres(); _prefsReady(); }
  @override
  void dispose() { st.removeListener(_prefsReady); text.dispose(); super.dispose(); }

  List<int> _known = const [];
  /// Az első lekérdezés megvárja a mentett előfizetéseket; ha azok a beállításokban változnak, újratölt.
  void _prefsReady() {
    if (!st.prefsLoaded || (started && _known.join() == st.providerIds.join())) return;
    started = true;
    _known = [...st.providerIds];
    picked = null;
    WidgetsBinding.instance.addPostFrameCallback((_) { if (mounted) _load(reset: true); });
  }

  Future<void> _genres() async {
    final g = ++_genreGen;
    try {
      final l = await api.get(anime ? '/api/discover/anime-genres' : '/api/discover/genres?type=$type') as List;
      if (mounted && g == _genreGen) setState(() => genres = [for (final x in l) if (!anime || x['id'] != -1) (x['id'] as int, x['name'] as String)]);
    } catch (_) {}
  }

  String _query(int p) {
    final u = <String, String>{'type': type, 'page': '$p', 'sort': sort};
    if (searching) {
      u['q'] = q;
    } else {
      if (scope == 'upcoming') { u['upcoming'] = 'true'; if (st.providerIds.isNotEmpty && selected.isNotEmpty) u['providers'] = selected.join(','); }
      if (needProviders) u['providers'] = selected.join(',');
      if (scope == 'top') { u['sort'] = 'popularity.desc'; if (year != null) { u['year'] = '$year'; if (season != null) u['season'] = '$season'; } }
      if (scope == 'all') { if (region.isNotEmpty) u['region'] = region; if (year != null) { u['year'] = '$year'; if (month != null) u['month'] = '$month'; } }
    }
    if (anime) { u['genre'] = '-1'; if (genre != null) u['subGenre'] = '$genre'; } else if (genre != null) { u['genre'] = '$genre'; }
    return Uri(queryParameters: u).query;
  }

  Future<void> _load({bool reset = false}) async {
    if (!reset && (loading || error != null || page >= totalPages)) return;
    final g = ++_gen; // szűrőváltáskor a régi válasz eldobódik
    final next = reset ? 1 : page + 1;
    setState(() { loading = true; error = null; if (reset) { items = []; page = 0; totalPages = 1; note = null; } });
    if (needProviders && selected.isEmpty) { setState(() { loading = false; note = 'A találatokhoz válassz legalább egy szolgáltatót.'; }); return; }
    if (scope == 'imdb' && anime && !searching) { setState(() { loading = false; note = 'Az IMDb-ajánlás anime szerint nem szűrhető: válts Filmek vagy Sorozatok nézetre.'; }); return; }
    try {
      final r = await api.get(scope == 'imdb' && !searching ? '/api/discover/imdb?type=$type' : '/api/discover?${_query(next)}', timeout: const Duration(seconds: 60));
      if (!mounted || g != _gen) return;
      setState(() { items = [...items, for (final e in r['items'] as List) DiscoverItem.fromJson(e)]; page = r['page']; totalPages = r['totalPages']; note = r['note'] ?? note; loading = false; });
    } catch (e) {
      if (mounted && g == _gen) setState(() { error = e; loading = false; });
    }
  }

  void _set(VoidCallback f, {bool newGenres = false}) { setState(f); if (newGenres) { genre = null; genres = []; _genres(); } _load(reset: true); }

  Widget _chips<T>(List<(T, String)> opts, T value, ValueChanged<T> on, {Color color = Colors.white24}) => SizedBox(
        height: 42,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          for (final (v, l) in opts)
            Padding(padding: const EdgeInsets.only(right: 6), child: ChoiceChip(
              label: Text(l, style: TextStyle(fontWeight: FontWeight.w600, color: v == value && color == accent ? Colors.black : v == value ? Colors.white : Colors.white70)),
              showCheckmark: false, selectedColor: color, selected: v == value, onSelected: (_) => on(v))),
        ]),
      );

  Widget _drop<T>(T? value, List<(T?, String)> opts, ValueChanged<T?> on) => Container(
        margin: const EdgeInsets.only(right: 8), padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(20)),
        child: DropdownButtonHideUnderline(child: DropdownButton<T?>(
          value: value, isDense: true, style: Theme.of(context).textTheme.bodyMedium, menuMaxHeight: 420,
          items: [for (final (v, l) in opts) DropdownMenuItem(value: v, child: Text(l))], onChanged: on,
        )),
      );

  Widget _filters() {
    final now = DateTime.now().year;
    final years = <(int?, String)>[(null, 'Bármely év'), for (var y = now + 2; y > 1950; y--) (y, '$y')];
    final browse = !searching;
    return SizedBox(height: 40, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
      _drop<int>(genre, [(null, 'Minden kategória'), ...genres], (v) => _set(() => genre = v)),
      if (browse && (scope == 'all' || scope == 'top')) _drop<int>(year, years, (v) => _set(() { year = v; month = season = null; })),
      if (browse && scope == 'all' && year != null) _drop<int>(month, [(null, 'Egész év'), for (var i = 0; i < 12; i++) (i + 1, _months[i])], (v) => _set(() => month = v)),
      if (browse && scope == 'top' && year != null) _drop<int>(season, const [(null, 'Egész év'), (1, 'Tél (jan–márc)'), (2, 'Tavasz (ápr–jún)'), (3, 'Nyár (júl–szept)'), (4, 'Ősz (okt–dec)')], (v) => _set(() => season = v)),
      if (browse && scope == 'all') _drop<String>(region, const [('', 'Bármely ország'), ('HU', 'Elérhető itthon'), ('US', 'Elérhető Amerikában')], (v) => _set(() => region = v ?? '')),
      if (scope == 'all' || scope == 'streaming')
        _drop<String>(sort, [('popularity.desc', 'Népszerű'), ('primary_release_date.desc', 'Legújabb'), ('vote_average.desc', 'Legjobbra értékelt'), if (anime && type == 'tv') ...[('mal.popularity', 'MAL: legnézettebb'), ('mal.score', 'MAL: legjobb')]], (v) => _set(() => sort = v ?? 'popularity.desc')),
    ]));
  }

  void _fixSort() { if (sort.startsWith('mal.') && !(anime && type == 'tv')) sort = 'popularity.desc'; }

  Widget _providers() {
    final mine = st.providerIds;
    if (scope == 'streaming' && mine.isEmpty) {
      return Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Row(children: [
        const Expanded(child: Text('Még nincs beállított előfizetésed, az alap szolgáltatók látszanak.', style: TextStyle(color: Colors.white54, fontSize: 13))),
        TextButton(onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const MediaProfileScreen())), child: const Text('Beállítás')),
      ]));
    }
    return SizedBox(height: 44, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
      for (final id in scope == 'top' ? {...mine, ..._defaults} : mine)
        Builder(builder: (_) {
          final p = st.providers.where((x) => x.id == id).firstOrNull;
          final on = selected.contains(id);
          return Padding(padding: const EdgeInsets.only(right: 6), child: FilterChip(
            showCheckmark: false, selected: on, selectedColor: Colors.white,
            avatar: p?.logoPath == null ? null : ClipRRect(borderRadius: BorderRadius.circular(5), child: NetImage(tmdbImage(api, p!.logoPath!, size: 'w154'))),
            label: Text(p?.name ?? '#$id', style: TextStyle(color: on ? Colors.black : Colors.white60)),
            onSelected: (v) => _set(() => picked = v ? {...selected, id} : ({...selected}..remove(id))),
          ));
        }),
    ]));
  }

  @override
  Widget build(BuildContext context) {
    context.select<MediaState, int>((s) => Object.hash(s.providers.length, s.providerIds.join(), s.prefsLoaded));
    final info = searching ? null : scope == 'top' ? 'A kiválasztott hazai szolgáltatók kínálata TMDB-népszerűség szerint, nem hivatalos nézettség.' : scope == 'all' && region.isNotEmpty ? 'Az adott országban elérhető címek, világszintű TMDB-népszerűség szerint.' : null;
    return RefreshIndicator(
      onRefresh: () => _load(reset: true),
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) { if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 600) _load(); return false; },
        child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
          SliverToBoxAdapter(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
              child: TextField(
                controller: text, textInputAction: TextInputAction.search,
                decoration: InputDecoration(hintText: 'Keresés cím alapján…', prefixIcon: const Icon(Icons.search), suffixIcon: ValueListenableBuilder(valueListenable: text, builder: (_, v, _) => v.text.isEmpty ? const SizedBox.shrink() : IconButton(tooltip: 'Törlés', icon: const Icon(Icons.close), onPressed: () { text.clear(); if (searching) _set(() => q = ''); }))),
                onSubmitted: (v) => _set(() => q = v.trim()),
              ),
            ),
            if (!searching) _chips(const [('upcoming', 'Várható'), ('top', 'Top'), ('streaming', 'Streaming'), ('all', 'Mind'), ('imdb', 'Ajánlott')], scope, (v) => _set(() => scope = v), color: accent),
            _chips(const [('movies', 'Filmek'), ('series', 'Sorozatok'), ('anime', 'Anime')], mode, (v) => _set(() { mode = v; _fixSort(); }, newGenres: true)),
            if (anime) _chips(const [('tv', 'Anime sorozatok'), ('movie', 'Anime filmek')], animeType, (v) => _set(() { animeType = v; _fixSort(); }, newGenres: true)),
            if (showProviders) _providers(),
            if (scope != 'imdb' || searching) Padding(padding: const EdgeInsets.only(top: 4), child: _filters()),
            for (final s in [?note, ?info]) Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 0), child: Text(s, style: TextStyle(fontSize: 12, color: s == note ? Colors.amber : Colors.white54))),
          ])),
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverGrid.builder(
              gridDelegate: posterGrid, itemCount: items.length,
              itemBuilder: (_, i) => DiscoverCard(items[i], rank: scope == 'top' && !searching ? i + 1 : null, onTap: () => showSources(context, items[i])),
            ),
          ),
          if (loading || !started) const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator()))),
          if (error != null) SliverToBoxAdapter(child: ErrorRetry(errorText(error!), () { setState(() => error = null); _load(reset: items.isEmpty); })),
          if (started && !loading && error == null && items.isEmpty && note == null) const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(28), child: Text('Nincs a feltételeknek megfelelő találat.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54)))),
          if (items.isNotEmpty) const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 24), child: Text('Elérhetőség és megjelenés: TMDB / JustWatch, Magyarország. A várható dátumok változhatnak.', style: TextStyle(fontSize: 11, color: Colors.white30)))),
        ]),
      ),
    );
  }
}

class DiscoverCard extends StatefulWidget {
  final DiscoverItem it;
  final int? rank;
  final bool badges; // a figyelőlista elemeinél nincs szolgáltató-adat
  final VoidCallback? onTap;
  const DiscoverCard(this.it, {super.key, this.rank, this.badges = true, this.onTap});
  @override
  State<DiscoverCard> createState() => _DiscoverCardState();
}

class _DiscoverCardState extends State<DiscoverCard> {
  bool busy = false;

  Future<void> _watch() async {
    setState(() => busy = true);
    try { await context.read<MediaState>().toggleWatch(widget.it); } catch (e) { if (mounted) snack(context, e); }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.it;
    final api = context.read<Api>();
    final on = context.select<MediaState, bool>((s) => s.watched(it));
    final mine = context.select<MediaState, List<int>>((s) => s.providerIds);
    final date = fmtDate(it.releaseDate), future = isFuture(it.releaseDate);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: widget.onTap,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Stack(fit: StackFit.expand, children: [
            it.posterPath != null ? NetImage(tmdbImage(api, it.posterPath!), cacheWidth: 400, fallback: TitleFallback(it.title)) : TitleFallback(it.title),
            if (future) const Positioned(left: 5, top: 7, child: Tag('Várható', color: accent, solid: true)),
            Positioned(right: 0, top: 0, child: IconButton(
              tooltip: on ? 'Eltávolítás a figyelőlistáról' : 'Figyelőlistára', visualDensity: VisualDensity.compact, iconSize: 18,
              style: IconButton.styleFrom(backgroundColor: Colors.black54, minimumSize: const Size(32, 32), padding: EdgeInsets.zero),
              onPressed: busy ? null : _watch, icon: Icon(on ? Icons.favorite : Icons.favorite_border, color: on ? accent : Colors.white))),
            if (widget.badges) Positioned(left: 5, bottom: 5, right: widget.rank == null ? 5 : 36, child: Wrap(spacing: 4, runSpacing: 4, children: [
              for (final p in it.providers.take(4))
                Container(
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(7), border: mine.contains(p.id) ? Border.all(color: Colors.greenAccent, width: 2) : null),
                  child: p.logoPath == null ? Tag(p.name) : ClipRRect(borderRadius: BorderRadius.circular(5), child: SizedBox.square(dimension: 22, child: NetImage(tmdbImage(api, p.logoPath!, size: 'w154')))),
                ),
              if (it.providers.isEmpty && !future) const Tag('Torrent', color: Colors.amber, solid: true),
            ])),
            if (widget.rank != null) Positioned(right: 5, bottom: 5, child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)), child: Text('#${widget.rank}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)))),
          ]),
        )),
        const SizedBox(height: 6),
        Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        Text(future && date != null ? date : [if (it.year != null) '${it.year}', if ((it.rating ?? 0) > 0) '★ ${it.rating!.toStringAsFixed(1)}'].join(' · '), maxLines: 1, style: TextStyle(color: future ? accent : Colors.white54, fontSize: 12)),
      ]),
    );
  }
}

/// Egy cím részletei: hol nézhető streamingen, és ha sehol (vagy kérésre), a torrent források.
class _SourcesSheet extends StatefulWidget {
  final DiscoverItem item;
  final bool direct;
  const _SourcesSheet({required this.item, this.direct = false});
  @override
  State<_SourcesSheet> createState() => _SourcesSheetState();
}

class _SourcesSheetState extends State<_SourcesSheet> {
  late final Api api = context.read<Api>();
  late final bool tv = widget.item.type == 'tv';
  List<ProviderOpt> streaming = [];
  String? link;
  bool availLoading = true, torrents = false, packsOnly = false;
  List<Source>? sources;
  Object? error;
  int? season;
  int _gen = 0;
  String sortBy = 'best', indexer = '', filter = '';
  final jobs = <String, String>{}; // resultId → letöltés azonosítója
  String? sending;

  @override
  void initState() { super.initState(); _avail(); if (widget.direct) _sources(); }

  Future<void> _avail() async {
    try {
      final r = await api.get('/api/discover/availability?type=${widget.item.type}&id=${widget.item.tmdbId}');
      streaming = ((r['providers'] ?? []) as List).map((e) => ProviderOpt.fromJson(e)).toList();
      link = r['link'];
    } catch (_) {} // elérhetőség nélkül a torrent források jönnek
    if (!mounted) return;
    setState(() => availLoading = false);
    if (streaming.isEmpty && !torrents) _sources();
  }

  Future<void> _sources() async {
    final it = widget.item, g = ++_gen;
    setState(() { torrents = true; sources = null; error = null; indexer = ''; });
    try {
      final o = it.originalTitle;
      final r = await api.get('/api/discover/sources?type=${it.type}&title=${Uri.encodeQueryComponent(o == null || o.isEmpty ? it.title : o)}${it.year != null ? '&year=${it.year}' : ''}${tv && season != null ? '&season=$season' : ''}', timeout: const Duration(seconds: 90));
      if (mounted && g == _gen) setState(() => sources = (r as List).map((e) => Source.fromJson(e)).toList());
    } catch (e) { if (mounted && g == _gen) setState(() => error = e); }
  }

  Future<void> _grab(Source s) async {
    final st = context.read<MediaState>();
    setState(() => sending = s.id);
    try {
      final r = await api.post('/api/discover/grab', {'resultId': s.id});
      jobs[s.id] = (r is Map ? r['id'] : null)?.toString() ?? '';
      st.refreshTorrents();
    } catch (e) {
      if (mounted) await showDialog<void>(context: context, builder: (c) => AlertDialog(title: const Text('Nem sikerült elindítani'), content: Text(errorText(e)), actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Rendben'))]));
    }
    if (mounted) setState(() => sending = null);
  }

  List<Source> _shown(String? pref) {
    final words = filter.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    final l = (sources ?? []).where((s) => (!tv || !packsOnly || s.seasonPack) && (indexer.isEmpty || s.indexer == indexer) && words.every(s.title.toLowerCase().replaceAll(RegExp('[._-]+'), ' ').contains)).toList().indexed.toList();
    int hit(Source s) => pref != null && s.languages.contains(pref) ? 1 : 0;
    l.sort((a, b) {
      final c = switch (sortBy) {
        'seeders' => b.$2.seeders.compareTo(a.$2.seeders),
        'size' => b.$2.size.compareTo(a.$2.size),
        _ => hit(b.$2) != hit(a.$2) ? hit(b.$2) - hit(a.$2) : quality(b.$2.title).$1.compareTo(quality(a.$2.title).$1),
      };
      return c != 0 ? c : a.$1 - b.$1;
    });
    return [for (final x in l) x.$2];
  }

  Widget _row(List<Widget> c) => Padding(padding: const EdgeInsets.only(bottom: 4), child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [for (final w in c) Padding(padding: const EdgeInsets.only(right: 6), child: w)])));
  Widget _pick(String label, bool on, VoidCallback tap) => ChoiceChip(label: Text(label), selected: on, showCheckmark: false, visualDensity: VisualDensity.compact, onSelected: (_) => setState(tap));

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final st = context.watch<MediaState>();
    final shown = _shown(st.audioLanguage);
    final many = (sources?.length ?? 0) > 1;
    final indexers = {for (final s in sources ?? <Source>[]) s.indexer}.toList()..sort();
    return DraggableScrollableSheet(
      expand: false, initialChildSize: 0.85, maxChildSize: 0.95,
      builder: (_, ctl) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: ListView(controller: ctl, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (it.posterPath != null) ...[ClipRRect(borderRadius: BorderRadius.circular(12), child: SizedBox(width: 96, height: 144, child: NetImage(tmdbImage(api, it.posterPath!), cacheWidth: 400))), const SizedBox(width: 14)],
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(it.title, style: const TextStyle(fontSize: 20, height: 1.2, fontWeight: FontWeight.w800)),
              Text([if (it.year != null) '${it.year}', if ((it.rating ?? 0) > 0) '★ ${it.rating!.toStringAsFixed(1)}', if (it.releaseDate != null) '${isFuture(it.releaseDate) ? 'Várható' : 'Megjelent'}: ${fmtDate(it.releaseDate) ?? it.releaseDate}'].join(' · '), style: const TextStyle(color: Colors.white54)),
              if (it.overview?.isNotEmpty ?? false) Padding(padding: const EdgeInsets.only(top: 6), child: Text(it.overview!, maxLines: 6, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60, fontSize: 13, height: 1.35))),
            ])),
          ]),
          const SizedBox(height: 14),
          if (availLoading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
          if (streaming.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .06), borderRadius: BorderRadius.circular(16)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Itt nézhető', style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                for (final p in streaming)
                  Padding(padding: const EdgeInsets.only(bottom: 8), child: Row(children: [
                    if (p.logoPath != null) ClipRRect(borderRadius: BorderRadius.circular(8), child: SizedBox.square(dimension: 34, child: NetImage(tmdbImage(api, p.logoPath!, size: 'w154')))),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)), Text(_kinds[p.kind] ?? '', style: const TextStyle(color: Colors.white54, fontSize: 12))])),
                    if (st.providerIds.contains(p.id)) const Tag('nálad elérhető', color: Colors.greenAccent),
                  ])),
                Wrap(spacing: 8, children: [
                  if (link != null && link!.startsWith('https://')) FilledButton(onPressed: () => launchUrl(Uri.parse(link!), mode: LaunchMode.externalApplication), child: const Text('Megnézem')),
                  if (!torrents) TextButton(onPressed: _sources, child: const Text('Mégis torrent források')),
                ]),
              ]),
            ),
          if (torrents) ...[
            if (tv) Row(children: [
              DropdownButton<int?>(value: season, underline: const SizedBox.shrink(), menuMaxHeight: 420, items: [const DropdownMenuItem(value: null, child: Text('Bármely évad')), for (var i = 1; i <= 30; i++) DropdownMenuItem(value: i, child: Text('$i. évad'))], onChanged: (v) { season = v; _sources(); }),
              const Spacer(),
              FilterChip(label: const Text('Csak teljes évad'), selected: packsOnly, onSelected: (v) => setState(() => packsOnly = v)),
            ]),
            if (many) ...[
              Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: TextField(decoration: const InputDecoration(hintText: 'Szűrés (pl. S01E10, 1080p)…', prefixIcon: Icon(Icons.filter_list), fillColor: Colors.white10), onChanged: (v) => setState(() => filter = v))),
              _row([_pick('Legjobb', sortBy == 'best', () => sortBy = 'best'), _pick('Seeder', sortBy == 'seeders', () => sortBy = 'seeders'), _pick('Méret', sortBy == 'size', () => sortBy = 'size')]),
              if (indexers.length > 1) _row([_pick('Minden oldal', indexer.isEmpty, () => indexer = ''), for (final x in indexers) _pick(x, indexer == x, () => indexer = x)]),
            ],
            if (error != null) ErrorRetry(errorText(error!), _sources)
            else if (sources == null) const Padding(padding: EdgeInsets.all(28), child: Column(children: [CircularProgressIndicator(), SizedBox(height: 12), Text('Források keresése…', style: TextStyle(color: Colors.white54))]))
            else if (shown.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(sources!.isEmpty ? 'Nincs elérhető forrás a beállított torrent oldalakon.' : 'Nincs a szűrésnek megfelelő forrás.', style: const TextStyle(color: Colors.white54))),
            for (final s in shown) _source(s, st),
          ],
        ]),
      ),
    );
  }

  Widget _source(Source s, MediaState st) {
    final (score, label) = quality(s.title);
    final job = jobs[s.id];
    final t = job == null ? null : st.torrents?.where((x) => x.id == job).firstOrNull;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Colors.white10))),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13.5, height: 1.25)),
          const SizedBox(height: 5),
          Wrap(spacing: 5, runSpacing: 4, children: [
            if (label.isNotEmpty) Tag(label, color: score < 0 ? Colors.redAccent : Colors.white),
            if (s.seasonPack) Tag('${s.season != null ? '${s.season}. évad · ' : ''}teljes évad', color: Colors.lightBlueAccent),
            for (final l in s.languages) Tag(l, color: l == st.audioLanguage ? Colors.greenAccent : Colors.amber),
            if (s.huSubtitle == 'igen') const Tag('HU felirat', color: Colors.greenAccent),
            if (s.huSubtitle == 'talán') const Tag('felirat: talán HU', color: Colors.amber),
          ]),
          const SizedBox(height: 4),
          Text('${s.indexer} · ${fmtBytes(s.size)} · ▲ ${s.seeders} / ▼ ${s.leechers}', style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ])),
        const SizedBox(width: 8),
        if (job != null)
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(t == null ? 'Beküldve' : '${(t.progress * 100).round()}%', style: const TextStyle(color: accent, fontWeight: FontWeight.w700)),
            Text(t == null ? 'Sorban' : torrentLabel(t.status), style: const TextStyle(fontSize: 11, color: Colors.white54)),
          ])
        else if (sending == s.id)
          const Padding(padding: EdgeInsets.all(12), child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2)))
        else
          IconButton.filledTonal(tooltip: 'Letöltés', onPressed: sending != null ? null : () => _grab(s), icon: const Icon(Icons.download_rounded)),
      ]),
    );
  }
}
