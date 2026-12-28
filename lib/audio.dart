import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'api.dart';
import 'continue.dart';
import 'library_state.dart';
import 'models.dart';

/// Hangoskönyv lejátszó: egy közös lejátszó az egész appban (háttérben és lezárt képernyőn is szól – just_audio_background).
/// A telefonra mentett fejezetek helyből, a többi a szerverről streamelve (Bearer fejléccel) szól. Pozíció könyvenként mentve.
class AudioState extends ChangeNotifier {
  final LibraryState lib;
  final player = AudioPlayer();
  BookDownload? current;
  DateTime? sleepAt;
  bool sleepAtChapterEnd = false;
  Timer? _sleep, _save;
  StreamSubscription? _idxSub;
  bool _loading = false;
  late final AppLifecycleListener _life = AppLifecycleListener(onPause: savePosition, onDetach: savePosition);

  AudioState(this.lib) {
    _life;
    // Lejátszási hiba (pl. lejárt token a streamben): a következő megnyitás újraépíti a forrásokat.
    player.playbackEventStream.listen((_) {}, onError: (Object _) { savePosition(); current = null; notifyListeners(); });
    // Pozíció mentése 5 mp-enként lejátszás közben, és minden szüneteltetéskor.
    _save = Timer.periodic(const Duration(seconds: 5), (_) { if (player.playing) savePosition(); });
    player.playingStream.listen((p) { if (!p) savePosition(); notifyListeners(); });
    _idxSub = player.currentIndexStream.listen((_) {
      if (sleepAtChapterEnd && player.playing) { player.pause(); sleepAtChapterEnd = false; }
      notifyListeners();
    });
  }

  static String chapterTitle(BookFile f) {
    final n = f.name.contains('.') ? f.name.substring(0, f.name.lastIndexOf('.')) : f.name;
    return n.replaceAll(RegExp(r'[_]+'), ' ').trim();
  }

  /// Lejátszási egységek: fájlonként egy, vagy egyetlen nagy M4B esetén a beágyazott fejezetek (kivágással).
  List<Track> tracks = [];

  Track? get chapter {
    final i = player.currentIndex;
    return i == null || i >= tracks.length ? null : tracks[i];
  }

  int get totalMs => tracks.fold(0, (a, t) => a + t.durMs);

  /// Valódi haladás 0..1 a teljes könyvre (fejezethosszakkal súlyozva).
  double fraction([Duration? pos]) {
    final i = player.currentIndex ?? 0;
    final tot = totalMs;
    if (tot <= 0 || tracks.isEmpty) return 0;
    final before = tracks.take(i).fold<int>(0, (a, t) => a + t.durMs);
    return ((before + (pos ?? player.position).inMilliseconds) / tot).clamp(0, 1).toDouble();
  }

  Duration remaining() => Duration(milliseconds: ((1 - fraction()) * totalMs / player.speed).round());

  /// Fájlhosszak + fejezetek a szerverről (ffprobe), offline a legutóbbi mentett példány.
  Future<List<Map<String, dynamic>>> _meta(BookDownload d, SharedPreferences prefs) async {
    try {
      final raw = await lib.api.get('/api/books/downloads/${d.job.id}/audio/meta') as List;
      await prefs.setString('ameta:${d.job.id}', jsonEncode(raw));
      return raw.cast<Map<String, dynamic>>();
    } catch (_) {
      final c = prefs.getString('ameta:${d.job.id}');
      return c == null ? [] : (jsonDecode(c) as List).cast<Map<String, dynamic>>();
    }
  }

  static List<Track> buildTracks(BookDownload d, List<Map<String, dynamic>> meta) {
    final byIdx = {for (final m in meta) m['index'] as int: m};
    final single = d.audio.length == 1 ? byIdx[d.audio.first.index] : null;
    final chs = (single?['chapters'] as List?) ?? const [];
    if (chs.length > 1) {
      final fileMs = (single!['durationMs'] as num?)?.toInt() ?? 0;
      return [
        for (final c in chs)
          Track(title: c['title'] ?? '', file: d.audio.first, startMs: (c['startMs'] as num).toInt(),
              endMs: (c['endMs'] as num?)?.toInt() ?? fileMs, durMs: (((c['endMs'] as num?)?.toInt() ?? fileMs) - (c['startMs'] as num).toInt()).clamp(0, 1 << 40)),
      ];
    }
    // Ismeretlen hossz: becslés a már ismert fájlok bitrátájából (ms/bájt), különben ~64 kbit/s.
    var kMs = 0, kB = 0;
    for (final f in d.audio) {
      final ms = (byIdx[f.index]?['durationMs'] as num?)?.toInt() ?? 0;
      if (ms > 0) { kMs += ms; kB += f.sizeBytes; }
    }
    final msPerByte = kB > 0 ? kMs / kB : 1 / 8.0;
    return [
      for (final f in d.audio)
        Track(title: chapterTitle(f), file: f,
            durMs: ((byIdx[f.index]?['durationMs'] as num?)?.toInt() ?? 0) > 0 ? (byIdx[f.index]!['durationMs'] as num).toInt() : (f.sizeBytes * msPerByte).round(),
            estimated: ((byIdx[f.index]?['durationMs'] as num?)?.toInt() ?? 0) <= 0),
    ];
  }

  Future<void> open(BookDownload d) async {
    if (current?.job.id == d.job.id) return;
    if (d.audio.isEmpty) throw ApiException(0, 'Ebben a letöltésben nincs hangfájl.');
    await savePosition();
    _loading = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final ts = buildTracks(d, await _meta(d, prefs));
      final sources = <AudioSource>[];
      for (final (i, t) in ts.indexed) {
        final tag = MediaItem(id: '${d.job.id}/$i', album: d.job.name, title: t.title, artist: d.job.name,
            duration: t.estimated ? null : Duration(milliseconds: t.durMs));
        final local = await lib.localFile(d.job, t.file, audio: true);
        final UriAudioSource src = await local.exists()
            ? AudioSource.file(local.path, tag: tag)
            : AudioSource.uri(lib.audioUri(d.job, t.file), headers: lib.api.headers, tag: tag);
        sources.add(t.startMs != null
            ? ClippingAudioSource(child: src, start: Duration(milliseconds: t.startMs!), end: t.endMs! > t.startMs! ? Duration(milliseconds: t.endMs!) : null, tag: tag)
            : src);
      }
      final saved = (prefs.getString('apos:${d.job.id}') ?? '0:0').split(':');
      final idx = (int.tryParse(saved[0]) ?? 0).clamp(0, ts.length - 1);
      await player.setAudioSources(sources, initialIndex: idx, initialPosition: Duration(milliseconds: int.tryParse(saved.length > 1 ? saved[1] : '0') ?? 0));
      await player.setSpeed(prefs.getDouble('speed') ?? 1.0);
      tracks = ts;
      current = d; // csak sikeres betöltés után – addig a pozíciómentés nem írhat rossz könyvre
    } catch (_) {
      current = null;
      tracks = [];
      rethrow;
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> savePosition() async {
    final c = current;
    if (_loading || c == null || player.currentIndex == null) return;
    final prefs = await SharedPreferences.getInstance();
    final f = fraction();
    await prefs.setString('apos:${c.job.id}', '${player.currentIndex}:${player.position.inMilliseconds}');
    await prefs.setDouble('aprog:${c.job.id}', f);
    await LastActivity.save(LastActivity(kind: 'audio', id: c.job.id, title: c.job.name, progress: f, detail: chapter?.title));
  }

  /// Mentett valódi haladás 0..1 (null = még nem hallgatta).
  static Future<double?> progressOf(BookDownload d) async => (await SharedPreferences.getInstance()).getDouble('aprog:${d.job.id}');

  Future<void> setSpeed(double v) async {
    await player.setSpeed(v);
    await (await SharedPreferences.getInstance()).setDouble('speed', v);
    notifyListeners();
  }

  void seekBy(Duration d) {
    final dur = player.duration ?? Duration.zero;
    var p = player.position + d;
    if (p < Duration.zero) p = Duration.zero;
    if (dur > Duration.zero && p > dur) p = dur;
    player.seek(p);
  }

  /// Alvásidőzítő: null = kikapcsolás, Duration.zero = a fejezet végén.
  void setSleep(Duration? d) {
    _sleep?.cancel();
    sleepAt = null;
    sleepAtChapterEnd = d == Duration.zero;
    if (d != null && d > Duration.zero) {
      sleepAt = DateTime.now().add(d);
      _sleep = Timer(d, () { player.pause(); sleepAt = null; notifyListeners(); });
    }
    notifyListeners();
  }

  Future<void> stop() async {
    await savePosition();
    await player.stop();
    current = null;
    tracks = [];
    setSleep(null);
  }

  @override
  void dispose() { _life.dispose(); _save?.cancel(); _sleep?.cancel(); _idxSub?.cancel(); player.dispose(); super.dispose(); }
}

class Track {
  final String title;
  final BookFile file;
  final int? startMs, endMs; // kivágás egy nagy fájlból (M4B fejezet)
  final int durMs;
  final bool estimated;
  Track({required this.title, required this.file, this.startMs, this.endMs, required this.durMs, this.estimated = false});
}
