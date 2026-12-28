import 'package:flutter/material.dart';
import '../api.dart';
import '../models.dart';
import 'hungarian.dart';

/// Hangoskönyv kínálat (trackerek hangoskönyv-kategóriái): üres keresésnél a legfrissebb.
Future<List<Source>> loadAudiobooks(Api api, String q, String lang) async =>
    ((await api.get('/api/books/audio/browse?lang=$lang&q=${Uri.encodeQueryComponent(q)}')) as List)
        .map((e) => Source.fromJson(e)..lang = lang == 'en' ? 'EN' : 'HU').toList();

/// Cím (+szerző) szerinti hangoskönyv források (a könyv részletező oldaláról).
Future<List<Source>> loadAudioSources(Api api, String title, String? author) async =>
    ((await api.get('/api/books/audio/sources?title=${Uri.encodeQueryComponent(title)}${author == null ? '' : '&author=${Uri.encodeQueryComponent(author)}'}')) as List)
        .map((e) {
      final s = Source.fromJson(e);
      s.lang = s.languages.contains('HU') || RegExp('[őűŐŰ]').hasMatch(s.title) ? 'HU' : 'EN';
      return s;
    }).toList()
      ..sort((a, b) => a.lang != b.lang ? (a.lang == 'HU' ? -1 : 1) : b.seeders.compareTo(a.seeders));

class AudiobooksScreen extends StatefulWidget {
  final String initialLang;
  const AudiobooksScreen({super.key, this.initialLang = 'hu'});
  @override
  State<AudiobooksScreen> createState() => _AudiobooksScreenState();
}

class _AudiobooksScreenState extends State<AudiobooksScreen> {
  late String lang = widget.initialLang;
  String q = '';
  final ctrl = TextEditingController();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Hangoskönyvek', style: TextStyle(fontWeight: FontWeight.w800))),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              controller: ctrl,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Cím vagy szerző…',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: q.isEmpty ? null : IconButton(icon: const Icon(Icons.close), onPressed: () { ctrl.clear(); setState(() => q = ''); }),
              ),
              onSubmitted: (v) => setState(() => q = v.trim()),
            ),
          ),
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'hu', label: Text('Magyar')), ButtonSegment(value: 'en', label: Text('Angol'))],
            selected: {lang},
            onSelectionChanged: (s) => setState(() => lang = s.first),
          ),
          if (q.isEmpty) const Padding(padding: EdgeInsets.only(top: 10), child: Text('Legfrissebb feltöltések', style: TextStyle(color: Colors.white54, fontSize: 12))),
          const SizedBox(height: 6),
          Expanded(child: HungarianList(key: ValueKey('$lang|$q'), query: q, audio: true, loader: (api, q) => loadAudiobooks(api, q, lang))),
        ]),
      );
}

/// Egy könyv hangoskönyv-forrásai (részletező oldalról).
class AudioSourcesScreen extends StatelessWidget {
  final Book book;
  final String? huTitle;
  const AudioSourcesScreen({super.key, required this.book, this.huTitle});

  /// Magyar cím (ha van) és eredeti cím: mindkettőre keres, cím szerint egyedi lista, magyar elöl.
  Future<List<Source>> _load(Api api) async {
    final author = book.authors.isEmpty ? null : book.authors.first;
    final seen = <String>{};
    final all = <Source>[];
    Object? err;
    for (final t in {?huTitle?.split(':').first.trim(), book.title}) {
      try { for (final s in await loadAudioSources(api, t, author)) { if (seen.add(s.title)) all.add(s); } } catch (e) { err = e; }
    }
    if (all.isEmpty && err != null) throw err;
    return all..sort((a, b) => a.lang != b.lang ? (a.lang == 'HU' ? -1 : 1) : b.seeders.compareTo(a.seeders));
  }
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('Hangoskönyv: ${book.title}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800))),
        body: HungarianList(query: book.title, audio: true, loader: (api, _) => _load(api)),
      );
}
