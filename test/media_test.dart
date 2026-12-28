import 'dart:convert';
import 'dart:io';
import 'package:bookshelf/api.dart';
import 'package:bookshelf/audio.dart';
import 'package:bookshelf/auth.dart';
import 'package:bookshelf/library_state.dart';
import 'package:bookshelf/main.dart' show appTheme;
import 'package:bookshelf/media/detail.dart';
import 'package:bookshelf/media/discover.dart';
import 'package:bookshelf/media/favorites.dart';
import 'package:bookshelf/media/profile.dart';
import 'package:bookshelf/media/shell.dart';
import 'package:bookshelf/media/state.dart';
import 'package:bookshelf/models.dart';
import 'package:bookshelf/screens/chooser.dart';
import 'package:bookshelf/screens/files.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const perms = ['library.read', 'media.play', 'library.manage', 'torrents.create', 'torrents.read', 'torrents.pause', 'torrents.delete', 'home.access', 'system.configure'];
final asked = <String>[];

Map<String, dynamic> media(String id, String type, String title, {int? ep, int? season, String? parent}) => {
      'id': id, 'type': type, 'title': title, 'year': 2025, 'overview': 'Egy hosszabb leírás, amely több sorba törik, hogy lássuk, hogyan viselkedik a szöveg a keskeny telefonos kijelzőn is.',
      'runtimeMinutes': 128, 'rating': 7.84, 'genres': ['Akció', 'Sci-fi', 'Dráma'], 'parentId': parent, 'seasonNumber': season, 'episodeNumber': ep, 'hasPoster': true,
    };
Map<String, dynamic> disc(int id, String title, {String? date, List provs = const []}) => {'tmdbId': id, 'type': 'movie', 'title': title, 'originalTitle': title, 'year': 2026, 'releaseDate': date, 'overview': 'Leírás.', 'posterPath': null, 'rating': 7.2, 'providers': provs};
final netflix = {'id': 8, 'name': 'Netflix', 'logoPath': null, 'kind': 'flatrate'};

Object? reply(http.Request r) {
  final p = r.url.path, q = r.url.queryParameters;
  asked.add('${r.method} ${r.url.path}?${r.url.query}');
  final movies = [for (var i = 0; i < 8; i++) media('m$i', 'Movie', 'Nagyon hosszú című film $i')];
  final series = [for (var i = 0; i < 4; i++) media('s$i', 'Series', 'Sorozat $i')];
  if (p == '/api/files/software/grab') return {'id': 'job9'};
  if (p == '/api/files/software') {
    return [
      {'resultId': 'p1', 'title': 'LibreOffice.26.2.Win.x64.Multilingual', 'indexer': 'nCore', 'sizeBytes': 367001600, 'seeders': 120, 'leechers': 3, 'platform': 'Windows'},
      {'resultId': 'p2', 'title': 'LibreOffice.26.2.macOS', 'indexer': 'nCore', 'sizeBytes': 317001600, 'seeders': 20, 'leechers': 1, 'platform': 'Mac'},
    ];
  }
  if (p == '/api/files') {
    Map<String, dynamic> f(String id, String n, String t, int s) => {'id': id, 'name': n, 'contentType': t, 'sizeBytes': s};
    return [
      {'id': 'd1', 'name': 'Film.2026.1080p.BluRay.x264.HUN-CSOPORT', 'sizeBytes': 8123456789, 'files': [f('a', 'film.2026.1080p.mkv', 'video/x-matroska', 8123400000), f('b', 'Subs/film.hu.srt', 'application/x-subrip', 56789)]},
      {'id': 'd2', 'name': 'Konyv.epub', 'sizeBytes': 1234567, 'files': [f('c', 'Konyv.epub', 'application/epub+zip', 1234567)]},
    ];
  }
  if (p == '/api/library/new-episodes') return [{'mediaId': 'm1', 'item': {...disc(9, 'Anime Kilenc'), 'type': 'tv'}, 'count': 2, 'season': 3, 'episode': 4, 'airDate': '2026-12-25'}];
  if (p == '/api/playback/continue') return [movies[2]];
  if (p == '/api/library/favorites') return [movies[1]];
  if (p == '/api/library/recent') return q['type'] == 'Series' ? series : movies;
  if (p == '/api/library') return {'items': q['type'] == 'Series' ? series : movies, 'total': 8, 'page': 1, 'pageSize': 60};
  if (p == '/api/library/s0/children') return [media('se1', 'Season', '1. évad', season: 1, parent: 's0'), media('se2', 'Season', '2. évad', season: 2, parent: 's0')];
  if (p.endsWith('/children')) return [for (var i = 1; i < 5; i++) media('e$i', 'Episode', 'Az epizód címe $i', ep: i, parent: 'se1')];
  if (p == '/api/library/s0') return series[0];
  if (p == '/api/library/m1') return movies[1];
  if (p == '/api/subtitles') return [{'itemId': 'm1', 'state': 'running', 'done': 0, 'total': 1, 'progress': .42, 'currentName': 'Film.mkv', 'message': null}, {'itemId': 's0', 'state': 'running', 'done': 1, 'total': 3, 'progress': .5, 'items': [{'id': 'e1', 'state': 'done', 'progress': 1}, {'id': 'e2', 'state': 'running', 'progress': .42}, {'id': 'e3', 'state': 'queued', 'progress': 0}]}];
  if (p == '/api/profile/preferences') return {'audioLanguage': 'HU', 'subtitleLanguage': 'HU', 'providerIds': [8, 337]};
  if (p == '/api/profile/imdb') return {'count': 120, 'rated': 100};
  if (p == '/api/profile/watchlist') return [disc(1, 'Várt film', date: '2027-03-01')];
  if (p == '/api/discover/providers') return [netflix, {'id': 337, 'name': 'Disney Plus', 'logoPath': null}, {'id': 1899, 'name': 'HBO Max', 'logoPath': null}];
  if (p.contains('genres')) return [{'id': 28, 'name': 'Akció'}, {'id': 18, 'name': 'Dráma'}];
  if (p == '/api/discover/availability') return {'region': 'HU', 'link': 'https://example.org/x', 'providers': q['id'] == '1' ? [netflix] : []};
  if (p == '/api/discover/sources') {
    Map<String, dynamic> s(String id, String t, int seed, List<String> l, String? hu) => {'resultId': id, 'title': t, 'indexer': id == 'c' ? 'Másik' : 'nCore', 'sizeBytes': 8123456789, 'seeders': seed, 'leechers': 3, 'languages': l, 'seasonPack': false, 'season': null, 'huSubtitle': hu};
    return [s('a', 'Film.2026.HDCAM.x264', 900, [], null), s('b', 'Film.2026.2160p.WEB-DL.x265-CSOPORT', 40, ['EN'], 'talán'), s('c', 'Film.2026.1080p.BluRay.x264.HUN-CSOPORT', 20, ['HU'], 'igen')];
  }
  if (p == '/api/discover') return {'items': [disc(1, 'Várt film', date: '2027-03-01', provs: [netflix]), for (var i = 2; i < 8; i++) disc(i, 'Találat $i', date: '2026-10-0$i')], 'page': int.parse(q['page']!), 'totalPages': 1, 'note': null};
  if (p == '/api/torrents') {
    Map<String, dynamic> t(String id, String s, double pr) => {'id': id, 'name': 'Film.2026.1080p.BluRay.x264.HUN-NAGYONHOSSZUCSOPORTNEV', 'status': s, 'progress': pr, 'ratio': .3, 'sizeBytes': 8123456789, 'downloadSpeed': 12345678, 'uploadSpeed': 123456, 'etaSeconds': 754, 'error': null};
    return [t('1', 'Downloading', .37), t('2', 'Imported', 1)];
  }
  return null;
}

void main() {
  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      ..setMockStreamHandler(const EventChannel('dev.fluttercommunity.plus/connectivity_status'), MockStreamHandler.inline(onListen: (_, e) {}))
      ..setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => Directory.systemTemp.path);
    final root = Platform.environment['FLUTTER_ROOT'];
    for (final (family, file) in [('Roboto', 'Roboto-Regular.ttf'), ('MaterialIcons', 'MaterialIcons-Regular.otf')]) {
      final f = File('$root/bin/cache/artifacts/material_fonts/$file');
      if (f.existsSync()) await (FontLoader(family)..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
    }
  });

  Future<void> run(WidgetTester t, String name, Widget home, {Future<void> Function()? act}) async {
    SharedPreferences.setMockInitialValues({});
    asked.clear();
    t.view..physicalSize = const Size(1080, 2340)..devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await http.runWithClient(() async {
      final api = Api();
      final me = Me('1', 'Approved', const [], perms);
      final auth = AuthState(api)..me = me..phase = AuthPhase.ready;
      final st = MediaState(api);
      if (home is! MediaShell) st.start(me);
      await t.pumpWidget(MultiProvider(providers: [
        Provider<Api>.value(value: api), ChangeNotifierProvider.value(value: auth), ChangeNotifierProvider.value(value: st),
        ChangeNotifierProvider(create: (_) => AudioState(LibraryState(api))),
      ], child: MaterialApp(debugShowCheckedModeBanner: false, theme: appTheme.copyWith(textTheme: appTheme.textTheme.apply(fontFamily: 'Roboto')), home: home)));
      Future<void> settle() async { for (var i = 0; i < 8; i++) { await t.pump(const Duration(milliseconds: 120)); } }
      await settle();
      if (act != null) { await act(); await settle(); }
      if (Platform.environment['SHOTS'] != null) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
      st.stop();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    }, () => MockClient((r) async { final b = reply(r); return http.Response.bytes(b == null ? [] : utf8.encode(jsonEncode(b)), b == null ? 204 : 200); }));
  }

  testWidgets('választó', (t) => run(t, 'chooser', const ModeChooser()));
  testWidgets('főoldal', (t) => run(t, 'home', const MediaShell(), act: () async { expect(find.text('Új részek (1)'), findsOneWidget); expect(find.text('2 új rész'), findsOneWidget); expect(find.text('Megkezdett', skipOffstage: false), findsOneWidget); }));
  testWidgets('filmek', (t) => run(t, 'movies', const MediaShell(), act: () => t.tap(find.text('Filmek').last)));
  testWidgets('letöltések', (t) => run(t, 'downloads', const MediaShell(), act: () => t.tap(find.text('Letöltések').last)));
  testWidgets('felfedezés: a saját előfizetésekre szűr, majd Top és Anime', (t) => run(t, 'discover', const Scaffold(body: SafeArea(child: DiscoverScreen())), act: () async {
        expect(asked.where((x) => x.startsWith('GET /api/discover?')).single, allOf(contains('upcoming=true'), contains('providers=8%2C337')));
        await t.tap(find.text('Anime'));
        await t.pump(const Duration(milliseconds: 200));
        expect(asked.last, contains('genre=-1'));
        await t.tap(find.text('Top'));
        await t.pump(const Duration(milliseconds: 200));
        expect(find.text('#1'), findsOneWidget);
      }));
  testWidgets('források: a HU kiadás elöl, a CAM hátul', (t) => run(t, 'sources', const Scaffold(body: SafeArea(child: DiscoverScreen())), act: () async {
        await t.tap(find.text('Találat 2').last);
        for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 150)); }
        double y(String s) => t.getTopLeft(find.textContaining(s)).dy;
        expect(y('BluRay') < y('2160p') && y('2160p') < y('HDCAM'), isTrue);
      }));
  testWidgets('streamingen elérhető cím', (t) => run(t, 'streaming', const Scaffold(body: SafeArea(child: DiscoverScreen())), act: () async {
        await t.tap(find.text('Várt film').last);
        for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 150)); }
        expect(find.text('nálad elérhető'), findsOneWidget);
        expect(asked.any((x) => x.contains('/sources')), isFalse);
      }));
  testWidgets('film adatlap', (t) => run(t, 'movie', const DetailScreen(id: 'm1'), act: () async => expect(find.text('Lejátszás'), findsOneWidget)));
  testWidgets('részek kijelölése fordításra', (t) => run(t, 'pick', const DetailScreen(id: 's0'), act: () async {
        await t.drag(find.byType(ListView).first, const Offset(0, -500));
        await t.pump(const Duration(milliseconds: 300));
        expect(find.textContaining('Fordítás 42%'), findsOneWidget);
        expect(find.textContaining('Fordításra vár'), findsOneWidget);
        await t.ensureVisible(find.text('Részek kijelölése fordításra'));
        await t.tap(find.text('Részek kijelölése fordításra'));
        await t.pump();
        await t.tap(find.text('Mind'));
        await t.pump();
        await t.tap(find.text('Fordítás (2)')); // a futó és a váró rész nem jelölhető
        await t.pump(const Duration(milliseconds: 200));
        expect(asked, contains('POST /api/subtitles/batch?'));
      }));
  testWidgets('sorozat adatlap', (t) => run(t, 'series', const DetailScreen(id: 's0'), act: () async {
        await t.drag(find.byType(ListView).first, const Offset(0, -500));
        await t.pump(const Duration(milliseconds: 300));
        expect(find.text('Az epizód címe 1'), findsOneWidget);
      }));
  testWidgets('kedvencek és figyelőlista', (t) => run(t, 'favorites', const FavoritesScreen(), act: () async => expect(find.text('Figyelőlista'), findsOneWidget)));
  testWidgets('fájlok: mentés indítása, állapot és megosztás', (t) async {
    final calls = <MethodCall>[];
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('bookshelf/files'), (c) async {
      calls.add(c);
      if (c.method == 'start') return (c.arguments['name'] as String).endsWith('epub') ? 1 : 2;
      if (c.method == 'status') return [for (final i in c.arguments['ids'] as List) {'id': i, 'status': i == 1 ? 8 : 2, 'reason': 0, 'done': 40, 'total': 100}];
      return null;
    });
    await run(t, 'files', const FilesScreen(), act: () async {
      Future<void> wait() async { for (var i = 0; i < 6; i++) { await t.pump(const Duration(milliseconds: 100)); } }
      await t.tap(find.byTooltip('Mentés a telefonra'));
      await wait();
      final a = calls.firstWhere((c) => c.method == 'start').arguments;
      expect(a['url'], endsWith('/api/files/d2/c'));
      expect(a['mobile'], isFalse);
      expect(find.textContaining('A telefonon'), findsOneWidget);
      await t.tap(find.byTooltip('Műveletek'));
      await wait();
      await t.tap(find.text('Megosztás'));
      await wait();
      expect(calls.last.method, 'share');
      await t.tap(find.textContaining('Film.2026'));
      await wait();
      await t.tap(find.byTooltip('Mentés a telefonra').first);
      await wait();
      expect(find.textContaining('Letöltés: 40%'), findsOneWidget);
    });
  });
  testWidgets('programok: keresés, platformszűrő, letöltés', (t) async {
    await run(t, 'programs', const FilesScreen(), act: () async {
      Future<void> wait() async { for (var i = 0; i < 8; i++) { await t.pump(const Duration(milliseconds: 100)); } }
      await t.tap(find.text('Programok keresése'));
      await wait();
      await t.enterText(find.widgetWithText(TextField, 'Program neve…'), 'libreoffice');
      await t.tap(find.byTooltip('Keresés'));
      await wait();
      expect(find.textContaining('macOS'), findsOneWidget);
      await t.tap(find.text('Windows'));
      await wait();
      expect(find.textContaining('macOS'), findsNothing);
      await t.tap(find.byTooltip('Letöltés a szerverre'));
      await wait();
      expect(find.text('Beküldve'), findsOneWidget);
    });
  });
  testWidgets('beállítások', (t) => run(t, 'profile', const MediaProfileScreen()));
}
