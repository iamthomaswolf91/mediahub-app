import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../catalog.dart';
import '../models.dart';
import '../settings.dart';
import 'lang_sheet.dart';
import 'widgets.dart';

void openCategory(BuildContext context, Category c) {
  final cat = context.read<Catalog>();
  final lang = context.read<Settings>().lang;
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => ListScreen(title: c.name, colors: c.colors, load: (o) => cat.category(c, lang, offset: o))));
}

class CategoryCard extends StatelessWidget {
  final Category c;
  const CategoryCard(this.c, {super.key});
  @override
  Widget build(BuildContext context) => Material(
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: c.colors)),
          child: InkWell(
            onTap: () => openCategory(context, c),
            child: Stack(children: [
              Positioned(right: -14, bottom: -14, child: Icon(c.icon, size: 72, color: Colors.white.withValues(alpha: .18))),
              Padding(padding: const EdgeInsets.all(14), child: Text(c.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
            ]),
          ),
        ),
      );
}

class CategoriesScreen extends StatelessWidget {
  const CategoriesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.read<Catalog>();
    return SafeArea(
      bottom: false,
      child: CustomScrollView(slivers: [
        const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.fromLTRB(20, 16, 20, 4), child: Row(children: [Expanded(child: Text('Kategóriák', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800))), LangButton()]))),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 56,
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              scrollDirection: Axis.horizontal,
              children: [
                for (final t in TopList.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ActionChip(
                      avatar: const Icon(Icons.local_fire_department, size: 18),
                      label: Text(t.title),
                      shape: const StadiumBorder(),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ListScreen(title: t.title, ranked: true, load: (o) => o == 0 ? c.top(t, context.read<Settings>().lang, limit: 60) : Future.value(<Book>[])))),
                    ),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          sliver: SliverGrid.builder(
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 220, childAspectRatio: 1.6, crossAxisSpacing: 12, mainAxisSpacing: 12),
            itemCount: categories.length,
            itemBuilder: (_, i) => CategoryCard(categories[i]),
          ),
        ),
      ]),
    );
  }
}

/// Végtelen görgetésű könyvlista (kategória vagy toplista). `load(offset)` üres listával jelzi a végét.
class ListScreen extends StatefulWidget {
  final String title;
  final Future<List<Book>> Function(int offset) load;
  final List<Color>? colors;
  final bool ranked;
  const ListScreen({super.key, required this.title, required this.load, this.colors, this.ranked = false});
  @override
  State<ListScreen> createState() => _ListScreenState();
}

class _ListScreenState extends State<ListScreen> {
  final books = <Book>[];
  final ctl = ScrollController();
  bool busy = false, end = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _more();
    ctl.addListener(() { if (ctl.position.extentAfter < 600) _more(); });
  }

  @override
  void dispose() { ctl.dispose(); super.dispose(); }

  Future<void> _more() async {
    if (busy || end) return;
    setState(() => busy = true);
    try {
      final next = await widget.load(books.length);
      final seen = books.map((b) => b.key).toSet();
      books.addAll(next.where((b) => seen.add(b.key)));
      end = next.isEmpty;
      error = null;
    } catch (e) {
      error = 'Nem sikerült betölteni.';
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w800)),
          flexibleSpace: widget.colors == null ? null : DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [widget.colors!.first.withValues(alpha: .55), Colors.transparent]))),
        ),
        body: books.isEmpty
            ? Center(child: error != null ? TextButton(onPressed: _more, child: Text('$error Újra')) : const CircularProgressIndicator())
            : BookGrid(books, controller: ctl, ranked: widget.ranked),
      );
}
