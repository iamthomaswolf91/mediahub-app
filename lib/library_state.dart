import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'models.dart';
import 'settings.dart';

/// A szerver oldali e-könyv letöltések (ugyanaz a torrent motor, mint a MediaHubban) és a telefonra mentett fájlok állapota.
class LibraryState extends ChangeNotifier {
  final Api api;
  LibraryState(this.api) {
    SharedPreferences.getInstance().then((p) { autoWifi = p.getBool('autoWifi') ?? false; notifyListeners(); });
    // Wi-Fi-re kapcsoláskor azonnal pótolja a hiányzó offline mentéseket.
    Connectivity().onConnectivityChanged.listen((c) { if (autoWifi && _isWifi(c)) refresh(); });
  }

  /// Automatikus offline mentés Wi-Fi-n: a kész könyvek és hangoskönyvek maguktól a telefonra kerülnek.
  bool autoWifi = false;
  bool _autoRunning = false;
  static bool _isWifi(List<ConnectivityResult> c) => c.contains(ConnectivityResult.wifi) || c.contains(ConnectivityResult.ethernet);

  Future<void> setAutoWifi(bool v) async {
    autoWifi = v;
    notifyListeners();
    await (await SharedPreferences.getInstance()).setBool('autoWifi', v);
    if (v) unawaited(_autoSave());
  }

  Future<void> _autoSave() async {
    if (!autoWifi || _autoRunning || offline) return;
    _autoRunning = true;
    try {
      for (final d in items.where((d) => !d.job.active).toList()) {
        if (!autoWifi || !_isWifi(await Connectivity().checkConnectivity())) break; // mobilnetre váltott: leáll
        try {
          if (d.isAudio && await savedAudioCount(d) < d.audio.length) await saveAudio(d);
          for (final f in d.files) { if (!await isSaved(d.job, f)) await ensureLocal(d.job, f); }
        } catch (_) {} // egy hibás tétel ne állítsa meg a többit
      }
    } finally {
      _autoRunning = false;
    }
  }

  List<BookDownload> items = [];
  String? error;
  bool loaded = false;
  final saving = <String, double>{}; // "jobId/index" -> 0..1
  Timer? _timer;
  int _watchers = 0;
  Directory? _dir;

  /// Takarékos frissítés: csak amíg valaki nézi, és van aktív letöltés (vagy az első betöltésnél).
  void watch() { if (_watchers++ == 0) { refresh(); _timer = Timer.periodic(const Duration(seconds: 5), (_) { if (items.any((d) => d.job.active)) refresh(); }); } }
  void unwatch() { if (--_watchers == 0) { _timer?.cancel(); _timer = null; } }

  /// Offline: a legutóbbi szerverlista (a telefonra mentett könyvek így hálózat nélkül is megnyithatók).
  bool offline = false;

  Future<void> refresh() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = await api.get('/api/books/downloads');
      items = (raw as List).map((e) => BookDownload.fromJson(e)).toList();
      await prefs.setString('downloads', jsonEncode(raw));
      error = null;
      offline = false;
      unawaited(_autoSave());
    } catch (e) {
      final cached = prefs.getString('downloads');
      if (cached != null) {
        items = (jsonDecode(cached) as List).map((e) => BookDownload.fromJson(e)).toList();
        offline = true;
        error = null;
      } else {
        error = e.toString();
      }
    }
    loaded = true;
    notifyListeners();
  }

  Future<List<Source>> sources(Book b, {String? huTitle, ReadLang lang = ReadLang.huEn}) async {
    // Magyar cím (ha van) és eredeti cím: mindkettőre keresünk; csak magyar/angol (vagy jelöletlen) kiadás marad, a magyar elöl.
    final titles = {?huTitle, b.title};
    final seen = <String>{};
    final all = <Source>[];
    for (final t in titles) {
      final q = 'title=${Uri.encodeQueryComponent(t)}${b.authors.isEmpty ? '' : '&author=${Uri.encodeQueryComponent(b.authors.first)}'}';
      try {
        for (final e in (await api.get('/api/books/sources?$q')) as List) {
          final s = Source.fromJson(e);
          if (seen.add(s.title)) all.add(s);
        }
      } on ApiException {
        if (t == titles.last && all.isEmpty) rethrow;
      }
    }
    bool hu(Source s) => s.languages.contains('HU') || RegExp('[őűŐŰ]').hasMatch(s.title) ||
        (huTitle != null && s.title.toLowerCase().contains(huTitle.toLowerCase().split(':').first.trim()));
    final ok = all.where((s) => hu(s) || s.languages.isEmpty || s.languages.contains('EN') || s.languages.contains('MULTI')).map((s) {
      s.lang = hu(s) ? 'HU' : 'EN';
      return s;
    }).where((s) => lang.codes.contains(s.lang == 'HU' ? 'hun' : 'eng')).toList()
      ..sort((a, b) => a.lang != b.lang ? (a.lang == 'HU' ? -1 : 1) : b.seeders.compareTo(a.seeders));
    return ok;
  }

  Future<void> grab(Source s) async { await api.post('/api/books/grab', {'resultId': s.resultId}); await refresh(); }
  Future<void> pause(Torrent t) async { await api.post('/api/torrents/${t.id}/${t.paused ? 'resume' : 'pause'}'); await refresh(); }
  Future<void> remove(Torrent t) async { await api.delete('/api/torrents/${t.id}'); await refresh(); }

  Future<Directory> _books() async {
    if (_dir != null) return _dir!;
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/books');
    await d.create(recursive: true);
    return _dir = d;
  }

  String _safe(String n) => n.replaceAll(RegExp(r'[^\w.\- ]'), '_');
  Future<File> localFile(Torrent t, BookFile f, {bool audio = false}) async => File('${(await _books()).path}/${t.id}_${audio ? 'a' : ''}${f.index}_${_safe(f.name)}');
  Future<bool> isSaved(Torrent t, BookFile f, {bool audio = false}) async => (await localFile(t, f, audio: audio)).exists();
  Uri audioUri(Torrent t, BookFile f) => api.uri('/api/books/downloads/${t.id}/audio/${f.index}');

  /// Hangoskönyv összes fejezete a telefonra (offline hallgatás); folyamat: saving["<jobId>/audio"].
  Future<void> saveAudio(BookDownload d) async {
    final key = '${d.job.id}/audio';
    if (saving.containsKey(key)) return; // már fut
    final total = d.audio.fold<int>(0, (a, f) => a + f.sizeBytes);
    var done = 0;
    try {
      for (final f in d.audio) {
        saving[key] = total > 0 ? done / total : 0; notifyListeners();
        await ensureLocal(d.job, f, audio: true);
        done += f.sizeBytes;
      }
    } finally {
      _counts.remove(d.job.id);
      saving.remove(key); notifyListeners();
    }
  }

  // Mentett fejezetszám gyorsítótárazva (különben minden újrarajzolás N fájlrendszer-hívás lenne).
  final _counts = <String, Future<int>>{};
  Future<int> savedAudioCount(BookDownload d) => _counts.putIfAbsent(d.job.id, () async {
        var n = 0;
        for (final f in d.audio) { if (await isSaved(d.job, f, audio: true)) n++; }
        return n;
      });
  Future<void> deleteAudio(BookDownload d) async {
    for (final f in d.audio) { final x = await localFile(d.job, f, audio: true); if (await x.exists()) await x.delete(); }
    _counts.remove(d.job.id); notifyListeners();
  }

  final _inflight = <String, Future<File>>{};

  /// Fájl letöltése a telefonra (Bearer token, folyamatjelzéssel), majd megnyitás a telepített olvasóval.
  /// A fájl helyi példánya (ha még nincs a telefonon, letölti).
  /// Egyszerre csak egy letöltés fut ugyanarra a fájlra (dupla koppintás ellen).
  Future<File> ensureLocal(Torrent t, BookFile f, {bool audio = false}) {
    final k = '${t.id}/${audio ? 'a' : ''}${f.index}';
    return _inflight.putIfAbsent(k, () => _ensureLocal(t, f, audio).whenComplete(() => _inflight.remove(k)));
  }

  Future<File> _ensureLocal(Torrent t, BookFile f, bool audio) async {
    final file = await localFile(t, f, audio: audio);
    if (!await file.exists()) {
      final key = audio ? '${t.id}/a${f.index}' : '${t.id}/${f.index}';
      saving[key] = 0; notifyListeners();
      final tmp = File('${file.path}.part');
      final client = http.Client();
      IOSink? sink;
      try {
        final req = http.Request('GET', api.uri('/api/books/downloads/${t.id}/${audio ? 'audio' : 'files'}/${f.index}'))..headers.addAll(api.headers);
        final res = await client.send(req);
        if (res.statusCode != 200) throw ApiException(res.statusCode, 'A fájl nem tölthető le (${res.statusCode}).');
        final total = res.contentLength ?? f.sizeBytes;
        var got = 0;
        sink = tmp.openWrite();
        await for (final chunk in res.stream) {
          sink.add(chunk); got += chunk.length;
          if (total > 0) { saving[key] = got / total; notifyListeners(); }
        }
        await sink.close();
        sink = null;
        await tmp.rename(file.path);
      } finally {
        await sink?.close();
        client.close();
        saving.remove(key); notifyListeners();
        if (await tmp.exists()) await tmp.delete();
      }
    }
    return file;
  }

  /// Nem EPUB formátum: megnyitás a telepített külső olvasóval.
  Future<void> openExternal(Torrent t, BookFile f) async {
    final file = await ensureLocal(t, f);
    final r = await OpenFilex.open(file.path, type: f.contentType);
    if (r.type != ResultType.done) throw ApiException(0, r.type == ResultType.noAppToOpen ? 'Nincs telepített olvasó ehhez a formátumhoz (${f.ext}).' : r.message);
  }

  Future<void> deleteLocal(Torrent t, BookFile f) async { final x = await localFile(t, f); if (await x.exists()) await x.delete(); notifyListeners(); }
}
