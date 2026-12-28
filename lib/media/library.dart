import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import 'models.dart';
import 'widgets.dart';

class LibraryScreen extends StatefulWidget {
  final String type, title;
  const LibraryScreen({super.key, required this.type, required this.title});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  static const _size = 60;
  late final Api api = context.read<Api>();
  final text = TextEditingController();
  Timer? debounce;
  String search = '', genre = '';
  final genres = <String>{};
  List<Media> items = [];
  int page = 0, total = 0, _gen = 0;
  bool loading = false;
  Object? error;

  @override
  void initState() { super.initState(); _load(reset: true); }
  @override
  void dispose() { debounce?.cancel(); text.dispose(); super.dispose(); }

  Future<void> _load({bool reset = false}) async {
    if (!reset && (loading || error != null || items.length >= total)) return;
    final g = ++_gen;
    final next = reset ? 1 : page + 1;
    setState(() { loading = true; error = null; });
    try {
      final r = await api.get('/api/library?type=${widget.type}&search=${Uri.encodeQueryComponent(search)}&genre=${Uri.encodeQueryComponent(genre)}&page=$next&pageSize=$_size');
      if (!mounted || g != _gen) return;
      final l = (r['items'] as List).map((e) => Media.fromJson(e)).toList();
      setState(() { items = reset ? l : [...items, ...l]; page = next; total = l.isEmpty ? items.length : r['total']; loading = false; genres.addAll(l.expand((m) => m.genres)); });
    } catch (e) {
      if (mounted && g == _gen) setState(() { error = e; loading = false; });
    }
  }

  void _search(String v) {
    debounce?.cancel();
    debounce = Timer(const Duration(milliseconds: 400), () { if (v.trim() != search) { search = v.trim(); _load(reset: true); } });
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final sorted = genres.toList()..sort();
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: TextField(
          controller: text, onChanged: _search, textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: '${widget.title} keresése…', prefixIcon: const Icon(Icons.search),
            suffixIcon: text.text.isEmpty ? null : IconButton(tooltip: 'Törlés', icon: const Icon(Icons.close), onPressed: () { text.clear(); _search(''); }),
          ),
        ),
      ),
      if (sorted.length > 1)
        SizedBox(height: 44, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
          for (final g in ['', ...sorted])
            Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(g.isEmpty ? 'Mind' : g), selected: genre == g, showCheckmark: false, onSelected: (_) { genre = g; _load(reset: true); })),
        ])),
      Expanded(
        child: error != null && items.isEmpty
            ? ErrorRetry(errorText(error!), () => _load(reset: true))
            : loading && items.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: () => _load(reset: true),
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (n) { if (n.metrics.axis == Axis.vertical && n.metrics.extentAfter < 600) _load(); return false; },
                      child: items.isEmpty
                          ? ListView(children: const [Padding(padding: EdgeInsets.all(32), child: Text('Nincs találat.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54)))])
                          : GridView.builder(padding: const EdgeInsets.all(16), physics: const AlwaysScrollableScrollPhysics(), gridDelegate: posterGrid, itemCount: items.length, itemBuilder: (_, i) => Poster(items[i], width: double.infinity)),
                    ),
                  ),
      ),
    ]);
  }
}
