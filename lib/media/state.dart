import 'dart:async';
import 'package:flutter/widgets.dart';
import '../api.dart';
import '../models.dart' show Me;
import 'models.dart';

class ProviderOpt {
  final int id;
  final String name;
  final String? logoPath, kind;
  ProviderOpt(this.id, this.name, this.logoPath, [this.kind]);
  ProviderOpt.fromJson(Map<String, dynamic> j) : id = j['id'], name = j['name'], logoPath = j['logoPath'], kind = j['kind'];
}

/// TMDB-cím: a Felfedezés találatai és a figyelőlista elemei.
class DiscoverItem {
  final int tmdbId;
  final String type, title;
  final String? originalTitle, overview, posterPath, releaseDate;
  final int? year;
  final double? rating;
  final List<ProviderOpt> providers;
  DiscoverItem.fromJson(Map<String, dynamic> j)
      : tmdbId = j['tmdbId'], type = j['type'], title = j['title'], originalTitle = j['originalTitle'], overview = j['overview'],
        posterPath = j['posterPath'], releaseDate = j['releaseDate'], year = j['year'], rating = (j['rating'] as num?)?.toDouble(),
        providers = ((j['providers'] ?? []) as List).map((e) => ProviderOpt.fromJson(e)).toList();
}

/// Egy rész fordítási állapota: queued | running | done | skipped | error.
class SubtitleItem {
  final String id, state;
  final double progress;
  SubtitleItem.fromJson(Map<String, dynamic> j) : id = j['id'], state = j['state'], progress = ((j['progress'] ?? 0) as num).toDouble();
  bool get active => state == 'queued' || state == 'running';
}

class SubtitleJob {
  final List<SubtitleItem> items;
  final String itemId, state;
  final int done, total;
  final double progress;
  final String? currentName, message;
  SubtitleJob.fromJson(Map<String, dynamic> j)
      : itemId = j['itemId'], state = j['state'], done = j['done'] ?? 0, total = j['total'] ?? 0, progress = ((j['progress'] ?? 0) as num).toDouble(),
        currentName = j['currentName'], message = j['message'], items = [for (final i in j['items'] ?? const []) SubtitleItem.fromJson(i)];
  bool get active => state == 'queued' || state == 'running';
}

/// A médiarész közös állapota (letöltések, beállítások, figyelőlista, feliratfordítás). Csak addig él, amíg a Médiaközpont nyitva van.
class MediaState extends ChangeNotifier {
  final Api api;
  MediaState(this.api);

  List<Torrent>? torrents;
  String? torrentError, audioLanguage, subtitleLanguage;
  List<int> providerIds = [];
  List<ProviderOpt> providers = [];
  List<DiscoverItem> watchlist = [];
  List<SubtitleJob> jobs = [];
  bool prefsLoaded = false, prefsOk = false; // loaded: lezajlott a lekérés; ok: sikerült is (csak ekkor menthető)
  int rev = 0; // nő, ha a főoldal/kedvencek adata változott (lejátszás, kedvenc)
  Timer? _timer;
  int _gen = 0, _tick = 0;
  bool _torrents = false, _jobs = false;

  void start(Me me) {
    stop();
    _torrents = me.can('torrents.read');
    _jobs = me.can('library.manage');
    refreshTorrents();
    refreshJobs();
    loadPrefs();
    loadWatchlist();
    if (me.can('torrents.create')) loadProviders();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) {
      final life = WidgetsBinding.instance.lifecycleState;
      if (life != null && life != AppLifecycleState.resumed) return; // háttérben nem kérdezget
      _tick++;
      if (_tick.isEven) refreshTorrents();
      if (jobs.any((j) => j.active) || _tick % 6 == 0) refreshJobs(); // a máshol indított fordítás fél percen belül látszik
    });
  }

  /// Kilépéskor mindent elfelejt: a következő felhasználó ne lássa az előző adatait.
  void stop() {
    _gen++;
    _timer?.cancel();
    torrents = null; torrentError = audioLanguage = subtitleLanguage = null;
    providerIds = []; providers = []; watchlist = []; jobs = []; prefsLoaded = prefsOk = false;
  }

  Future<void> _guard(Future<void Function()> Function() f, [void Function(Object)? onError]) async {
    final g = _gen;
    try {
      final apply = await f();
      if (g == _gen) { apply(); notifyListeners(); }
    } catch (e) {
      if (g == _gen && onError != null) { onError(e); notifyListeners(); }
    }
  }

  Future<void> refreshTorrents() async {
    if (!_torrents) return;
    await _guard(() async {
      final l = ((await api.get('/api/torrents')) as List).map((e) => Torrent.fromJson(e)).toList();
      return () { torrents = l; torrentError = null; };
    }, (e) => torrentError = e is ApiException ? e.message : 'A szerver nem érhető el.');
  }

  Future<void> refreshJobs() async {
    if (!_jobs) return;
    await _guard(() async {
      final l = ((await api.get('/api/subtitles')) as List).map((e) => SubtitleJob.fromJson(e)).toList();
      return () => jobs = l;
    });
  }

  void _prefs(dynamic j) {
    audioLanguage = j['audioLanguage']; subtitleLanguage = j['subtitleLanguage'];
    providerIds = List<int>.from(j['providerIds'] ?? []);
    prefsLoaded = prefsOk = true;
  }

  Future<void> loadPrefs() => _guard(() async { final j = await api.get('/api/profile/preferences'); return () => _prefs(j); }, (_) => prefsLoaded = true);
  Future<void> savePrefs(String? audio, String? sub, List<int> ids) async {
    final j = await api.put('/api/profile/preferences', {'audioLanguage': audio, 'subtitleLanguage': sub, 'providerIds': ids});
    _prefs(j);
    notifyListeners();
  }

  Future<void> loadProviders() => _guard(() async {
        final l = ((await api.get('/api/discover/providers')) as List).map((e) => ProviderOpt.fromJson(e)).toList();
        return () => providers = l;
      });
  Future<void> loadWatchlist() => _guard(() async {
        final l = ((await api.get('/api/profile/watchlist')) as List).map((e) => DiscoverItem.fromJson(e)).toList();
        return () => watchlist = l;
      });

  bool watched(DiscoverItem i) => watchlist.any((w) => w.tmdbId == i.tmdbId && w.type == i.type);
  Future<void> toggleWatch(DiscoverItem i) async {
    watched(i)
        ? await api.delete('/api/profile/watchlist/${i.type}/${i.tmdbId}')
        : await api.put('/api/profile/watchlist', {'tmdbId': i.tmdbId, 'type': i.type, 'title': i.title, 'year': i.year, 'releaseDate': i.releaseDate, 'posterPath': i.posterPath});
    await loadWatchlist();
  }

  Future<void> translate(String itemId) async { await api.post('/api/subtitles/$itemId'); await refreshJobs(); }

  Future<void> translateMany(List<String> ids) async { await api.post('/api/subtitles/batch', {'ids': ids}); await refreshJobs(); }

  /// Egy rész több kérésben is szerepelhet: a futó az érvényes, különben a legutóbbi.
  SubtitleItem? subtitleOf(String id) {
    SubtitleItem? last;
    for (final j in jobs) {
      for (final i in j.items.where((x) => x.id == id)) {
        if (j.active && i.active) return i;
        last = i;
      }
    }
    return last;
  }

  /// Futó letöltések száma és átlagos készültsége a fejléchez.
  (int, double) get activeDownloads {
    final a = (torrents ?? const <Torrent>[]).where((t) => const {'Queued', 'Submitted', 'Downloading'}.contains(t.status)).toList();
    return (a.length, a.isEmpty ? 0 : a.fold(0.0, (s, t) => s + t.progress) / a.length);
  }

  void changed() { rev++; notifyListeners(); }

  @override
  void dispose() { _timer?.cancel(); super.dispose(); }
}
