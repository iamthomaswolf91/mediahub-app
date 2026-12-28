import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;
import 'models.dart';
import 'settings.dart';

/// Kategória: Open Library tárgykör + megjelenés. A `query` (ha van) egyedi keresés a tárgykör helyett.
class Category {
  final String subject, name;
  final IconData icon;
  final List<Color> colors;
  final String? query;
  final List<String> huSubjects;
  const Category(this.subject, this.name, this.icon, this.colors, {this.query, this.huSubjects = const []});
}

/// Magyar piac: magyar nyelvű kiadások, az olvasók körében legnépszerűbbek elöl.
const hungarianMarket = Category('hungarian_market', 'Magyar piac', Icons.flag_rounded, [Color(0xFFCE2939), Color(0xFF2E5A3A)], query: 'language:hun');
const hungarianLiterature = Category('hungarian_literature', 'Magyar irodalom', Icons.menu_book, [Color(0xFF477050), Color(0xFF1B2E20)],
    query: 'language:hun subject_key:hungarian_literature');

const categories = [
  hungarianMarket,
  hungarianLiterature,
  Category('fantasy', 'Fantasy', Icons.auto_awesome, [Color(0xFF6D28D9), Color(0xFF312E81)], huSubjects: ['fantasztikus irodalom', 'fantasy (irodalom)']),
  Category('science fiction', 'Sci-fi', Icons.rocket_launch, [Color(0xFF0EA5E9), Color(0xFF1E3A8A)], huSubjects: ['tudományos-fantasztikus irodalom', 'sci-fi']),
  Category('thriller', 'Thriller', Icons.bolt, [Color(0xFFDC2626), Color(0xFF450A0A)], huSubjects: ['krimi', 'izgalmas történetek']),
  Category('detective', 'Krimi', Icons.search, [Color(0xFF475569), Color(0xFF0F172A)], huSubjects: ['krimi', 'detektívregény', 'bűnügyi regény']),
  Category('romance', 'Romantikus', Icons.favorite, [Color(0xFFEC4899), Color(0xFF831843)], huSubjects: ['szerelmes regény', 'romantikus regény']),
  Category('horror', 'Horror', Icons.nights_stay, [Color(0xFF7F1D1D), Color(0xFF09090B)], huSubjects: ['rémtörténet', 'horror (irodalom)']),
  Category('historical fiction', 'Történelmi', Icons.account_balance, [Color(0xFFB45309), Color(0xFF451A03)], huSubjects: ['történelmi regény']),
  Category('biography', 'Életrajz', Icons.person, [Color(0xFF0D9488), Color(0xFF134E4A)], huSubjects: ['életrajz', 'önéletrajz', 'memoár']),
  Category('self-help', 'Önfejlesztés', Icons.self_improvement, [Color(0xFF16A34A), Color(0xFF14532D)], huSubjects: ['önsegítés', 'személyiségfejlesztés', 'pszichológia', 'self-help techniques', 'success', 'happiness', 'motivation (psychology)']),
  Category('history', 'Történelem', Icons.history_edu, [Color(0xFFA16207), Color(0xFF3F2A05)], huSubjects: ['történelem', 'magyarország története']),
  Category('science', 'Tudomány', Icons.science, [Color(0xFF2563EB), Color(0xFF172554)], huSubjects: ['tudomány', 'ismeretterjesztő irodalom', 'popular works']),
  Category('business', 'Üzlet', Icons.trending_up, [Color(0xFF059669), Color(0xFF022C22)], huSubjects: ['üzlet', 'vezetés', 'gazdaság', 'management', 'success in business']),
  Category('classic literature', 'Klasszikusok', Icons.import_contacts, [Color(0xFFE5A00D), Color(0xFF422006)], huSubjects: ['klasszikus irodalom', 'világirodalom', 'fiction']),
  Category('poetry', 'Költészet', Icons.edit_note, [Color(0xFFC026D3), Color(0xFF4A044E)], huSubjects: ['vers', 'versek', 'költészet']),
  Category('juvenile fiction', 'Gyerek', Icons.child_care, [Color(0xFFF97316), Color(0xFF7C2D12)], huSubjects: ['gyermekirodalom', 'mese', 'children''s fiction', 'children''s stories']),
  Category('young adult fiction', 'Young Adult', Icons.emoji_people, [Color(0xFF8B5CF6), Color(0xFF3B0764)], huSubjects: ['ifjúsági irodalom', 'ifjúsági regény']),
];

/// Toplisták (Open Library olvasói népszerűség).
enum TopList {
  daily('daily', 'Ma felkapott'),
  weekly('weekly', 'A hét bestsellerei'),
  monthly('monthly', 'A hónap legnépszerűbbjei'),
  yearly('yearly', 'Az év sikerkönyvei'),
  forever('forever', 'Minden idők kedvencei');

  final String period, title;
  const TopList(this.period, this.title);
}

/// Könyvkatalógus az Open Library nyilvános API-ján (kulcs nélkül), memória-gyorsítótárral és időkorláttal.
class Catalog {
  static const _base = 'https://openlibrary.org';
  static const _fields = 'key,title,author_name,cover_i,first_publish_year,ratings_average,language';
  final _cache = <String, dynamic>{};
  final _inflight = <String, Future<dynamic>>{};

  /// Külön lemez-gyorsítótár a katalógus JSON-válaszainak (30 napig): hálózat nélkül ebből dolgozunk.
  static final _disk = CacheManager(Config('catalogJson', stalePeriod: const Duration(days: 30), maxNrOfCacheObjects: 2000));

  Future<dynamic> _get(String path, {Duration timeout = const Duration(seconds: 15)}) {
    if (_cache[path] case final c?) return Future.value(c);
    return _inflight[path] ??= () async {
      try {
        final r = await http.get(Uri.parse('$_base$path'), headers: {'User-Agent': 'MediaHub/1.0 (private app)'}).timeout(timeout);
        if (r.statusCode != 200) throw Exception('A katalógus nem érhető el (${r.statusCode}).');
        unawaited(_disk.putFile(path, r.bodyBytes, fileExtension: 'json'));
        return _cache[path] = jsonDecode(utf8.decode(r.bodyBytes));
      } catch (e) {
        // Offline / hiba: a legutóbb mentett válasz.
        final f = await _disk.getFileFromCache(path);
        if (f == null) rethrow;
        return _cache[path] = jsonDecode(utf8.decode(await f.file.readAsBytes()));
      } finally {
        _inflight.remove(path);
      }
    }();
  }

  /// Csak borítós, a kiválasztott nyelv(ek)en létező művek.
  List<Book> _books(List? l, ReadLang lang) => (l ?? [])
      .map((e) => Book.fromJson(e))
      .where((b) => b.title.isNotEmpty && b.coverId != null && (b.languages.isEmpty || b.languages.any(lang.codes.contains)))
      .toList();

  Future<List<Book>> _search(String q, ReadLang lang, {String sort = 'rating', int offset = 0, int limit = 30, bool withLang = true}) async {
    final full = withLang ? '$q ${lang.query}' : q;
    // A relevancia az alapértelmezett; a sort=relevance paraméterre az Open Library 500-at ad.
    final d = await _get('/search.json?q=${Uri.encodeQueryComponent(full)}${sort == 'relevance' ? '' : '&sort=$sort'}&offset=$offset&limit=$limit&fields=$_fields');
    return _books(d['docs'], lang);
  }

  /// Toplista. Az Open Library trending listái (főleg a „yearly”/„forever”) lassúak vagy hibát adnak: ilyenkor keresés a tartalék.
  Future<List<Book>> top(TopList t, ReadLang lang, {int limit = 30}) async {
    if (lang != ReadLang.huEn) {
      return _search('', lang, sort: t == TopList.forever ? 'readinglog' : (t == TopList.yearly ? 'want_to_read' : 'trending'), limit: limit);
    }
    try {
      final d = await _get('/trending/${t.period}.json?limit=${limit * 2}', timeout: const Duration(seconds: 10));
      final l = _books(d['works'], lang);
      if (l.length >= 6) return l.take(limit).toList();
    } catch (_) {}
    final y = DateTime.now().year;
    return switch (t) {
      TopList.forever => _search('', lang, sort: 'readinglog', limit: limit),
      TopList.yearly => _search('first_publish_year:[${y - 1} TO $y]', lang, sort: 'readinglog', limit: limit),
      _ => _search('', lang, sort: 'trending', limit: limit),
    };
  }

  Future<int> _count(String q) async =>
      ((await _get('/search.json?q=${Uri.encodeQueryComponent(q)}&limit=0&fields=key'))['numFound'] as num?)?.toInt() ?? 0;

  /// Tárgykör-feltétel: angol tárgyszó + magyar megfelelők (a magyar kiadások gyakran magyar tárgyszót kapnak).
  String _subjectQuery(Category c) {
    final all = [c.subject, ...c.huSubjects].map((s) => 'subject:"$s"');
    return all.length == 1 ? all.first : '(${all.join(' OR ')})';
  }

  /// Kategória. Magyar+angol módban MINDIG a magyar kiadások jönnek elöl (mind), utána az angolok –
  /// különben az angol találatok tömege kiszorítaná a magyarokat.
  Future<List<Book>> category(Category c, ReadLang lang, {int offset = 0, int limit = 30}) async {
    if (c.query != null) {
      return _search(c.query!, lang, sort: 'readinglog', offset: offset, limit: limit, withLang: !c.query!.contains('language:'));
    }
    final q = _subjectQuery(c);
    if (lang != ReadLang.huEn) return _search(q, lang, sort: 'rating', offset: offset, limit: limit);
    final huTotal = await _count('$q ${ReadLang.hu.query}');
    final out = <Book>[];
    if (offset < huTotal) {
      out.addAll(await _search(q, ReadLang.hu, sort: 'readinglog', offset: offset, limit: limit));
    }
    if (out.length < limit) {
      final enOffset = (offset - huTotal).clamp(0, 1 << 30);
      out.addAll(await _search(q, ReadLang.en, sort: 'rating', offset: enOffset, limit: limit - out.length));
    }
    return out;
  }

  Future<List<Book>> search(String q, ReadLang lang, {int page = 1}) => _search(q, lang, sort: 'relevance', offset: (page - 1) * 40, limit: 40);

  Future<BookDetail> detail(Book b) async {
    final key = b.key;
    final w = await _get('$key.json');
    final d = w['description'];
    Map? r;
    try { r = (await _get('$key/ratings.json'))['summary']; } catch (_) {}
    // Magyar kiadás címe (a forráskereséshez és megjelenítéshez).
    String? huTitle;
    final langs = <String>{...b.languages};
    try {
      final s = await _get('/search.json?q=${Uri.encodeQueryComponent('key:$key')}&fields=language,editions,editions.title,editions.language&limit=1');
      final doc = (s['docs'] as List).firstOrNull;
      if (doc != null) {
        langs.addAll(List<String>.from(doc['language'] ?? []));
        if (langs.contains('hun')) {
          final h = await _get('/search.json?q=${Uri.encodeQueryComponent('key:$key language:hun')}&fields=editions,editions.title&limit=1');
          final ed = ((h['docs'] as List).firstOrNull?['editions']?['docs'] as List?)?.firstOrNull;
          huTitle = ed?['title']?.toString();
        }
      }
    } catch (_) {}
    return BookDetail(
      d is String ? d : (d is Map ? d['value']?.toString() : null),
      ((w['subjects'] as List?) ?? []).map((e) => e.toString()).where((s) => s.length < 30).take(10).toList(),
      (r?['average'] as num?)?.toDouble(),
      (r?['count'] as num?)?.toInt() ?? 0,
      langs.where((l) => l == 'hun' || l == 'eng').toList()..sort(),
      huTitle == null || huTitle.toLowerCase() == b.title.toLowerCase() ? null : huTitle,
    );
  }

  bool _warming = false;

  /// Háttér-előtöltés: toplisták és kategóriák első oldala + borítóik a lemez-gyorsítótárba, egyszerre 4 letöltéssel.
  /// A felület így már kész adatból és helyi képből rajzol.
  Future<void> warmUp(ReadLang lang) async {
    if (_warming) return;
    _warming = true;
    try {
      final lists = <Future<List<Book>> Function()>[
        for (final t in TopList.values) () => top(t, lang),
        for (final c in categories) () => category(c, lang),
      ];
      final urls = <String>{};
      for (final load in lists) {
        try { urls.addAll((await load()).take(20).map((b) => b.cover('M')).whereType<String>()); } catch (_) {}
      }
      final queue = urls.toList();
      final cm = DefaultCacheManager();
      Future<void> worker() async {
        while (queue.isNotEmpty) {
          final u = queue.removeLast();
          try { if (await cm.getFileFromCache(u) == null) await cm.downloadFile(u); } catch (_) {}
        }
      }
      await Future.wait(List.generate(4, (_) => worker()));
    } finally {
      _warming = false;
    }
  }
}
