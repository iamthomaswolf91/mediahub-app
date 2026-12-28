import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../main.dart' show accent, surface;
import '../models.dart';
import 'lang_sheet.dart';

/// Magyar kínálat: a trackerek „eBook/Hun” kategóriái (nCore, BitHUmen…). Üres keresésnél a legfrissebb feltöltések.
Future<List<Source>> loadHungarian(Api api, String q) async =>
    ((await api.get('/api/books/hungarian?q=${Uri.encodeQueryComponent(q)}')) as List).map((e) => Source.fromJson(e)..lang = 'HU').toList();

/// "Szerző - Cím" → (cím, szerző); ha nincs elválasztó, csak cím.
(String, String?) splitRelease(String t) {
  final clean = t.replaceAll(RegExp(r'[._]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final m = RegExp(r'^(.{2,60}?)\s+[-–]\s+(.+)$').firstMatch(clean);
  return m == null ? (clean, null) : (m.group(2)!.trim(), m.group(1)!.trim());
}

class HungarianList extends StatefulWidget {
  final String query;
  final EdgeInsets padding;
  /// Más lista (pl. hangoskönyvek) betöltője; alapból a magyar e-könyv kínálat.
  final Future<List<Source>> Function(Api api, String q)? loader;
  final bool audio;
  const HungarianList({super.key, required this.query, this.padding = const EdgeInsets.fromLTRB(16, 4, 16, 24), this.loader, this.audio = false});
  @override
  State<HungarianList> createState() => _HungarianListState();
}

class _HungarianListState extends State<HungarianList> {
  late Future<List<Source>> f = _load();
  Future<List<Source>> _load() => (widget.loader ?? loadHungarian)(context.read<Api>(), widget.query);
  final grabbing = <String>{}, done = <String>{};

  Future<void> _grab(Source s) async {
    setState(() => grabbing.add(s.resultId));
    final m = ScaffoldMessenger.of(context);
    try {
      await context.read<Api>().post('/api/books/grab', {'resultId': s.resultId});
      done.add(s.resultId);
      m.showSnackBar(const SnackBar(content: Text('Letöltés elindítva – a Könyvtáram fülön követheted.')));
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text(e.toString())));
    }
    if (mounted) setState(() => grabbing.remove(s.resultId));
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Source>>(
        future: f,
        builder: (_, s) {
          if (s.hasError) return Center(child: TextButton.icon(onPressed: () => setState(() => f = _load()), icon: const Icon(Icons.refresh), label: Text('${s.error} – újra')));
          if (!s.hasData) return const Center(child: CircularProgressIndicator());
          final l = s.data!;
          if (l.isEmpty) return Center(child: Text(widget.audio ? 'Nincs hangoskönyv találat.' : 'Nincs magyar találat.', style: const TextStyle(color: Colors.white54)));
          return ListView.separated(
            padding: widget.padding,
            itemCount: l.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, i) {
              final x = l[i];
              final (title, author) = splitRelease(x.title);
              return Container(
                decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(14)),
                padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                child: Row(children: [
                  Container(
                    width: 46, height: 64,
                    decoration: BoxDecoration(borderRadius: BorderRadius.circular(6),
                        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                            colors: x.lang == 'EN' ? const [Color(0xFF1F3A93), Color(0xFFF5F5F5), Color(0xFFB22234)] : const [Color(0xFFCE2939), Color(0xFFF5F5F5), Color(0xFF2E7D4F)])),
                    alignment: Alignment.center,
                    child: Icon(widget.audio ? Icons.headphones_rounded : Icons.menu_book_rounded, color: Colors.black54),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.2)),
                    if (author != null) Text(author, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: accent, fontSize: 13)),
                    const SizedBox(height: 4),
                    Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                      LangBadge(x.lang),
                      if (x.format.isNotEmpty) Text(x.format, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: Colors.white70)),
                      Text(fmtBytes(x.sizeBytes), style: const TextStyle(fontSize: 12, color: Colors.white54)),
                      Text('▲ ${x.seeders}', style: TextStyle(fontSize: 12, color: x.seeders > 0 ? Colors.greenAccent : Colors.white38)),
                      Text(x.indexer, style: const TextStyle(fontSize: 12, color: Colors.white38)),
                    ]),
                  ])),
                  grabbing.contains(x.resultId)
                      ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                      : IconButton.filledTonal(
                          onPressed: done.contains(x.resultId) ? null : () => _grab(x),
                          icon: Icon(done.contains(x.resultId) ? Icons.check : Icons.download_rounded)),
                ]),
              );
            },
          );
        },
      );
}

/// Teljes képernyős magyar kínálat (főoldalról).
class HungarianScreen extends StatelessWidget {
  const HungarianScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Friss magyar e-könyvek', style: TextStyle(fontWeight: FontWeight.w800))),
        body: const HungarianList(query: ''),
      );
}
