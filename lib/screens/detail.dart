import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../auth.dart';
import '../catalog.dart';
import '../library_state.dart';
import '../main.dart' show accent, bg, surface;
import '../models.dart';
import '../settings.dart';
import 'audiobooks.dart';
import 'lang_sheet.dart';
import 'widgets.dart';

class DetailScreen extends StatelessWidget {
  final Book book;
  const DetailScreen({super.key, required this.book});

  @override
  Widget build(BuildContext context) {
    final canGrab = context.watch<AuthState>().me?.can('torrents.create') ?? false;
    final top = MediaQuery.paddingOf(context).top;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(),
      body: CustomScrollView(slivers: [
        SliverToBoxAdapter(
          child: SizedBox(
            height: 420 + top,
            child: Stack(fit: StackFit.expand, children: [
              if (book.cover('M') case final u?)
                ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
                    child: CachedNetworkImage(imageUrl: u, fit: BoxFit.cover, color: Colors.black38, colorBlendMode: BlendMode.darken)),
              const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, bg], stops: [.4, 1]))),
              Padding(padding: EdgeInsets.fromLTRB(0, top + 56, 0, 12), child: Center(child: BookCover(book, radius: 14, size: 'L'))),
            ]),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 40),
          sliver: SliverList.list(children: [
            Text(book.title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, height: 1.15)),
            const SizedBox(height: 6),
            Text(book.author, textAlign: TextAlign.center, style: const TextStyle(color: accent, fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 20),
            Load<BookDetail>(() => context.read<Catalog>().detail(book), (d) => _Body(book, d)),
            const SizedBox(height: 24),
            if (canGrab)
              FilledButton.icon(
                style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16), foregroundColor: Colors.black, textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                onPressed: () => showModalBottomSheet(context: context, isScrollControlled: true, backgroundColor: surface, showDragHandle: true,
                    builder: (_) => SourcesSheet(book: book, lang: context.read<Settings>().lang)),
                icon: const Icon(Icons.download_rounded),
                label: const Text('E-könyv letöltése'),
              )
            else
              const Text('Letöltéshez nincs jogosultságod.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white38)),
          ]),
        ),
      ]),
    );
  }
}

class _Body extends StatefulWidget {
  final Book book;
  final BookDetail d;
  const _Body(this.book, this.d);
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  bool expanded = false;
  @override
  Widget build(BuildContext context) {
    final d = widget.d;
    final rating = d.rating ?? widget.book.rating;
    Widget stat(String v, String l) => Expanded(child: Column(children: [
          Text(v, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          const SizedBox(height: 2),
          Text(l, style: const TextStyle(color: Colors.white54, fontSize: 12)),
        ]));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (d.huTitle != null) Padding(padding: const EdgeInsets.only(bottom: 14), child: Text('Magyarul: ${d.huTitle}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontStyle: FontStyle.italic))),
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: d.languages.isEmpty
            ? [const Text('Magyar vagy angol kiadásról nincs adat', style: TextStyle(color: Colors.white38, fontSize: 13))]
            : [
                const Text('Elérhető nyelven: ', style: TextStyle(color: Colors.white54, fontSize: 13)),
                for (final l in ['hun', 'eng'].where(d.languages.contains)) ...[
                  LangBadge(l, large: true),
                  Padding(padding: const EdgeInsets.only(left: 4, right: 10), child: Text(l == 'hun' ? 'magyar' : 'angol', style: const TextStyle(fontSize: 13))),
                ],
              ]),
      ),
      Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          stat(rating == null ? '–' : '★ ${rating.toStringAsFixed(1)}', d.ratingCount > 0 ? '${d.ratingCount} értékelés' : 'Értékelés'),
          stat(widget.book.year?.toString() ?? '–', 'Első kiadás'),
          stat(d.subjects.isEmpty ? '–' : d.subjects.first, 'Műfaj'),
        ]),
      ),
      if (d.description != null) ...[
        const SizedBox(height: 22),
        const Text('Leírás', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        GestureDetector(
          onTap: () => setState(() => expanded = !expanded),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 250),
            alignment: Alignment.topCenter,
            child: Text(d.description!.replaceAll(RegExp(r'\r?\n'), '\n').split('----------').first.trim(),
                maxLines: expanded ? null : 6, overflow: expanded ? null : TextOverflow.fade, style: const TextStyle(color: Colors.white70, height: 1.5)),
          ),
        ),
      ],
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AudioSourcesScreen(book: widget.book, huTitle: d.huTitle))),
        icon: const Icon(Icons.headphones_rounded),
        label: const Text('Hangoskönyv keresése'),
      ),
      if (d.subjects.length > 1) ...[
        const SizedBox(height: 18),
        Wrap(spacing: 8, runSpacing: 8, children: [for (final s in d.subjects.skip(1)) Chip(label: Text(s, style: const TextStyle(fontSize: 12)), shape: const StadiumBorder(), visualDensity: VisualDensity.compact)]),
      ],
    ]);
  }
}

/// Torrent források (Prowlarr, könyv kategória) – ugyanaz a „grab” mechanika, mint a MediaHub Felfedezés oldalán.
class SourcesSheet extends StatefulWidget {
  final Book book;
  final ReadLang lang;
  const SourcesSheet({super.key, required this.book, required this.lang});
  @override
  State<SourcesSheet> createState() => _SourcesSheetState();
}

class _SourcesSheetState extends State<SourcesSheet> {
  late Future<List<Source>> f = () async {
    String? hu;
    try { hu = (await context.read<Catalog>().detail(widget.book)).huTitle; } catch (_) {}
    if (!mounted) return <Source>[];
    return context.read<LibraryState>().sources(widget.book, huTitle: hu, lang: widget.lang);
  }();
  String? grabbing;

  Future<void> _grab(Source s) async {
    setState(() => grabbing = s.resultId);
    final m = ScaffoldMessenger.of(context);
    try {
      await context.read<LibraryState>().grab(s);
      if (mounted) Navigator.pop(context);
      m.showSnackBar(const SnackBar(content: Text('Letöltés elindítva – a Könyvtáram fülön követheted.')));
    } catch (e) {
      m.showSnackBar(SnackBar(content: Text(e.toString())));
      if (mounted) setState(() => grabbing = null);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * .7,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 4), child: Text('Elérhető források', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
          Padding(padding: const EdgeInsets.fromLTRB(20, 0, 20, 12), child: Text(widget.book.title, style: const TextStyle(color: Colors.white54))),
          Expanded(
            child: FutureBuilder<List<Source>>(
              future: f,
              builder: (_, s) {
                if (s.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.error.toString(), textAlign: TextAlign.center)));
                if (!s.hasData) return const Center(child: CircularProgressIndicator());
                final l = s.data!;
                if (l.isEmpty) return const Center(child: Text('Nincs magyar vagy angol találat az indexerekben.', style: TextStyle(color: Colors.white54)));
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: l.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final x = l[i];
                    return Material(
                      color: const Color(0xFF1E1E28),
                      borderRadius: BorderRadius.circular(14),
                      child: ListTile(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        title: Text(x.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            LangBadge(x.lang, large: true),
                            if (x.format.isNotEmpty) Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(color: accent.withValues(alpha: .18), borderRadius: BorderRadius.circular(6)),
                                child: Text(x.format, style: const TextStyle(color: accent, fontSize: 11, fontWeight: FontWeight.w800))),
                            Text(fmtBytes(x.sizeBytes), style: const TextStyle(fontSize: 12)),
                            Text('▲ ${x.seeders}', style: TextStyle(fontSize: 12, color: x.seeders > 0 ? Colors.greenAccent : Colors.white38)),
                            Text(x.indexer, style: const TextStyle(fontSize: 12, color: Colors.white38)),
                          ]),
                        ),
                        trailing: grabbing == x.resultId
                            ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                            : IconButton.filledTonal(onPressed: grabbing == null ? () => _grab(x) : null, icon: const Icon(Icons.download_rounded)),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ]),
      );
}
