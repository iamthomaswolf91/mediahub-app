import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../auth.dart';
import '../main.dart' show accent, bg, surface;
import 'models.dart';
import 'player.dart';
import 'state.dart';
import 'widgets.dart';

class DetailScreen extends StatefulWidget {
  final String id;
  const DetailScreen({super.key, required this.id});
  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  late final Api api = context.read<Api>();
  Media? m, series, season; // season/series: epizódnál és évadnál a szülők
  List<Media> seasons = [], related = [];
  final episodes = <String, List<Media>>{};
  String? selected; // a megnyitott évad
  bool fav = false, sending = false;
  Set<String>? picked; // fordításra kijelölt részek; null: nincs kijelölés
  Object? error, epError;

  @override
  void initState() { super.initState(); _load(); }

  Future<Media> _item(String id) async => Media.fromJson(await api.get('/api/library/$id'));
  Future<List<Media>> _list(String path) async => ((await api.get(path)) as List).map((e) => Media.fromJson(e)).toList();

  Future<void> _load() async {
    try {
      final item = await _item(widget.id);
      if (!mounted) return;
      setState(() { m = item; error = null; });
      _extras(item);
      if (item.type == 'Series') {
        final s = await _list('/api/library/${item.id}/children');
        if (!mounted) return;
        setState(() => seasons = s);
        final first = s.where((x) => (x.seasonNumber ?? 1) > 0).firstOrNull ?? s.firstOrNull; // a 0. évad az extrák
        if (first != null) _openSeason(first.id);
      } else if (item.type == 'Season') {
        _openSeason(item.id);
      }
    } catch (e) {
      if (!mounted) return;
      if (m == null) { setState(() => error = e); } else { setState(() => epError = e); }
    }
  }

  /// Kiegészítők (kedvenc, szülők, hasonlók): ha nem jönnek meg, az oldal attól még használható.
  Future<void> _extras(Media item) async {
    try { final f = await _list('/api/library/favorites'); if (mounted) setState(() => fav = f.any((x) => x.id == item.id)); } catch (_) {}
    try {
      if (item.type == 'Movie' || item.type == 'Series') {
        final r = await api.get('/api/library?type=${item.type}&genre=${Uri.encodeQueryComponent(item.genres.firstOrNull ?? '')}&page=1&pageSize=12');
        if (mounted) setState(() => related = (r['items'] as List).map((e) => Media.fromJson(e)).where((x) => x.id != item.id).toList());
      } else if (item.parentId != null) {
        final p = await _item(item.parentId!);
        final top = item.type == 'Season' ? p : p.parentId == null ? null : await _item(p.parentId!);
        if (mounted) setState(() { season = item.type == 'Season' ? item : p; series = top; });
      }
    } catch (_) {}
  }

  Future<void> _openSeason(String id) async {
    setState(() { selected = id; epError = null; picked = null; });
    if (episodes.containsKey(id)) return;
    try { final l = await _list('/api/library/$id/children'); if (mounted) setState(() => episodes[id] = l); } catch (e) { if (mounted) setState(() => epError = e); }
  }

  Future<void> _toggleFav() async {
    try {
      fav ? await api.delete('/api/library/${widget.id}/favorite') : await api.put('/api/library/${widget.id}/favorite');
      if (!mounted) return;
      setState(() => fav = !fav);
      context.read<MediaState>().changed();
    } catch (e) { if (mounted) snack(context, e); }
  }

  void _pick(String id) => setState(() { if (!picked!.remove(id)) picked!.add(id); });

  static String _subText(SubtitleItem s) => switch (s.state) {
        'queued' => 'Fordításra vár', 'running' => 'Fordítás ${(s.progress * 100).round()}%', 'done' => 'Lefordítva',
        'skipped' => 'Kihagyva (van magyar, vagy nincs angol)', _ => 'Fordítási hiba',
      };
  static Color _subColor(String state) => switch (state) { 'running' => accent, 'done' => Colors.greenAccent, 'error' => Colors.redAccent, _ => Colors.white54 };

  Future<void> _translatePicked(List<Media> eps) async {
    setState(() => sending = true);
    try {
      await context.read<MediaState>().translateMany([for (final e in eps) if (picked!.contains(e.id)) e.id]);
      if (mounted) setState(() => picked = null);
    } catch (e) { if (mounted) snack(context, e); }
    if (mounted) setState(() => sending = false);
  }

  /// Kijelölő sor az epizódlista fölött.
  Widget _pickBar(List<Media> eps, MediaState st) {
    final p = picked;
    final free = eps.where((e) => !(st.subtitleOf(e.id)?.active ?? false)).map((e) => e.id).toSet();
    return Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Wrap(spacing: 8, runSpacing: 8, children: p == null
        ? [FilledButton.tonalIcon(onPressed: () => setState(() => picked = {}), icon: const Icon(Icons.checklist, size: 18), label: const Text('Részek kijelölése fordításra'))]
        : [
            FilledButton.icon(onPressed: p.isEmpty || sending ? null : () => _translatePicked(eps), icon: const Icon(Icons.translate, size: 18), label: Text('Fordítás (${p.length})')),
            OutlinedButton(onPressed: () => setState(() => picked = p.length == free.length ? {} : free), child: Text(p.length == free.length ? 'Egyik sem' : 'Mind')),
            TextButton(onPressed: () => setState(() => picked = null), child: const Text('Mégse')),
          ]));
  }

  void _play(String id) => Navigator.push(context, MaterialPageRoute(builder: (_) => PlayerScreen(mediaId: id)));
  void _open(String id) => Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(id: id)));

  @override
  Widget build(BuildContext context) {
    final item = m;
    final me = context.watch<AuthState>().me;
    final canPlay = me?.can('media.play') ?? false;
    final manage = me?.can('library.manage') ?? false;
    final st = context.watch<MediaState>();
    if (item == null) {
      return Scaffold(appBar: AppBar(), body: error != null ? ErrorRetry(errorText(error!), () { setState(() => error = null); _load(); }) : const Center(child: CircularProgressIndicator()));
    }
    final playable = item.type == 'Movie' || item.type == 'Episode';
    final no = season?.seasonNumber ?? item.seasonNumber;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(leading: Padding(padding: const EdgeInsets.all(6), child: IconButton.filled(style: IconButton.styleFrom(backgroundColor: Colors.black45), color: Colors.white, tooltip: 'Vissza', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back)))),
      body: ListView(padding: EdgeInsets.only(bottom: 32 + MediaQuery.paddingOf(context).bottom), children: [
        SizedBox(
          height: 400,
          child: Stack(fit: StackFit.expand, children: [
            NetImage(api.imageUrl(item.id, type: 'Backdrop'), cacheWidth: 1280, alignment: const Alignment(0, -.6)),
            const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black38, Color(0x550B0B0F), bg], stops: [0, .45, .95]))),
            Positioned(left: 16, right: 16, bottom: 0, child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (item.hasPoster) ...[
                ClipRRect(borderRadius: BorderRadius.circular(14), child: SizedBox(width: 118, height: 177, child: NetImage(api.imageUrl(item.id), cacheWidth: 400))),
                const SizedBox(width: 16),
              ],
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (series != null)
                  GestureDetector(onTap: () => _open(series!.id), child: Text('${series!.title}${item.type == 'Episode' && no != null ? ' · $no. évad' : ''}', style: const TextStyle(color: accent, fontWeight: FontWeight.w700))),
                Text(item.title, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 25, height: 1.15, fontWeight: FontWeight.w800, letterSpacing: -.3)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  if (item.year != null) Text('${item.year}', style: const TextStyle(color: Colors.white60)),
                  if (item.runtimeMinutes != null) Text('${item.runtimeMinutes} perc', style: const TextStyle(color: Colors.white60)),
                  if (item.rating != null) Tag('★ ${item.rating!.toStringAsFixed(1)}', color: Colors.amber),
                ]),
              ])),
            ])),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (canPlay && playable) ...[
                Expanded(child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: Colors.black, minimumSize: const Size(0, 50)),
                  onPressed: () => _play(item.id), icon: const Icon(Icons.play_arrow_rounded, size: 26), label: const Text('Lejátszás', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)))),
                const SizedBox(width: 10),
                IconButton.filledTonal(iconSize: 26, tooltip: fav ? 'Kedvenc' : 'Kedvencekhez', onPressed: _toggleFav, icon: Icon(fav ? Icons.favorite : Icons.favorite_border, color: fav ? accent : null)),
              ] else
                FilledButton.tonalIcon(onPressed: _toggleFav, icon: Icon(fav ? Icons.favorite : Icons.favorite_border, color: fav ? accent : null), label: Text(fav ? 'Kedvenc' : 'Kedvencekhez')),
            ]),
            if (manage) SubtitleButton(item.id),
            if (item.genres.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 16), child: Wrap(spacing: 8, runSpacing: 8, children: [for (final g in item.genres) Tag(g)])),
            if (item.overview?.isNotEmpty ?? false) Padding(padding: const EdgeInsets.only(top: 14), child: Text(item.overview!, style: const TextStyle(height: 1.45, color: Colors.white70, fontSize: 15))),
          ]),
        ),
        if (seasons.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 22), child: SizedBox(height: 44, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
            for (final s in seasons)
              Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(s.title.isNotEmpty ? s.title : '${s.seasonNumber}. évad'), showCheckmark: false, selected: selected == s.id, onSelected: (_) => _openSeason(s.id))),
          ]))),
        if (epError != null) ErrorRetry(errorText(epError!), () => selected == null ? _load() : _openSeason(selected!)),
        if (selected != null && epError == null)
          if (episodes[selected] case final eps?) ...[
            if (manage && eps.isNotEmpty) _pickBar(eps, st),
            Container(
              margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(18)),
              clipBehavior: Clip.antiAlias,
              child: Material(type: MaterialType.transparency, child: Column(children: [
                for (final e in eps)
                  ListTile(
                    leading: SizedBox(width: 26, child: Text('${e.episodeNumber ?? ''}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 15))),
                    title: Text(e.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                    subtitle: switch ((e.runtimeMinutes, manage ? st.subtitleOf(e.id) : null)) {
                      (null, null) => null,
                      (final min, final sub) => Text.rich(TextSpan(children: [
                          if (min != null) TextSpan(text: '$min perc'),
                          if (min != null && sub != null) const TextSpan(text: ' · '),
                          if (sub != null) TextSpan(text: _subText(sub), style: TextStyle(color: _subColor(sub.state))),
                        ]), style: const TextStyle(color: Colors.white38, fontSize: 12)),
                    },
                    trailing: picked != null
                        ? Checkbox(value: picked!.contains(e.id), onChanged: (st.subtitleOf(e.id)?.active ?? false) ? null : (_) => _pick(e.id))
                        : canPlay ? const Icon(Icons.play_circle_outline) : null,
                    onTap: picked != null ? ((st.subtitleOf(e.id)?.active ?? false) ? null : () => _pick(e.id)) : canPlay ? () => _play(e.id) : null,
                    onLongPress: () => _open(e.id),
                  ),
                if (eps.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('Nincs epizód.', style: TextStyle(color: Colors.white54))),
              ])),
            ),
          ] else
            const Padding(padding: EdgeInsets.all(28), child: Center(child: CircularProgressIndicator())),
        Shelf('Hasonló', related),
      ]),
    );
  }
}

/// Magyar felirat fordítása kérésre, folyamatjelzővel (library.manage jog).
class SubtitleButton extends StatefulWidget {
  final String itemId;
  const SubtitleButton(this.itemId, {super.key});
  @override
  State<SubtitleButton> createState() => _SubtitleButtonState();
}

class _SubtitleButtonState extends State<SubtitleButton> {
  bool sending = false;
  String? error;

  Future<void> _start() async {
    setState(() { sending = true; error = null; });
    try { await context.read<MediaState>().translate(widget.itemId); } catch (e) { error = errorText(e); }
    if (mounted) setState(() => sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final job = context.select<MediaState, SubtitleJob?>((s) => s.jobs.where((j) => j.itemId == widget.itemId).firstOrNull);
    final active = job?.active ?? false;
    final busy = sending || active;
    final note = active ? (job!.state == 'queued' ? job.message ?? 'Várakozik a sorban' : job.currentName) : error ?? job?.message;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FilledButton.tonalIcon(
          onPressed: busy ? null : _start,
          icon: busy ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.translate, size: 18),
          label: Text(busy ? 'Fordítás folyamatban' : 'Magyar felirat fordítása'),
        ),
        if (active) Padding(padding: const EdgeInsets.only(top: 6), child: LinearProgressIndicator(value: job!.progress.clamp(0, 1), borderRadius: BorderRadius.circular(4))),
        if (active || note != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: Text([
            if (active) '${(job!.progress * 100).round()}%', if (active && job!.total > 1) '${job.done}/${job.total} rész', ?note,
          ].join(' · '), style: TextStyle(fontSize: 13, color: error != null || job?.state == 'error' ? Colors.redAccent : Colors.white54))),
      ]),
    );
  }
}
