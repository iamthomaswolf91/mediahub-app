import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../auth.dart';
import '../catalog.dart';
import '../main.dart' show accent, bg;
import '../models.dart';
import '../settings.dart';
import 'categories.dart';
import '../continue.dart';
import 'audiobooks.dart';
import 'hungarian.dart';
import 'lang_sheet.dart';
import 'widgets.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.read<Catalog>();
    final lang = context.watch<Settings>().lang;
    final offline = context.watch<AuthState>().offline;
    void more(TopList t) => Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => ListScreen(title: t.title, ranked: true, load: (o) => o == 0 ? c.top(t, lang, limit: 60) : Future.value(<Book>[]))));
    final rest = categories.where((x) => x != hungarianMarket && x != hungarianLiterature).take(6);
    // A nyelv váltásakor az egész lista új kulccsal épül újra (minden polc az új nyelvre tölt).
    return CustomScrollView(key: ValueKey(lang), slivers: [
      SliverToBoxAdapter(child: Load<List<Book>>(() => c.top(TopList.daily, lang, limit: 8), (b) => _Hero(b))),
      if (offline)
        SliverToBoxAdapter(child: Container(
          margin: const EdgeInsets.fromLTRB(20, 8, 20, 0),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(12)),
          child: const Row(children: [
            Icon(Icons.cloud_off, size: 18, color: Colors.white60),
            SizedBox(width: 10),
            Expanded(child: Text('Offline mód – a mentett könyveid a Könyvtáram fülön olvashatók.', style: TextStyle(color: Colors.white70, fontSize: 13))),
          ]),
        )),
      SliverList.list(children: [
        const ContinueStrip(),
        if (lang != ReadLang.en) ...[
          Shelf(title: 'Magyar sikerlista', subtitle: 'A legolvasottabb magyar kiadások', ranked: true,
              load: () => c.category(hungarianMarket, lang, limit: 10), onMore: () => openCategory(context, hungarianMarket)),
        ],
        Shelf(title: TopList.weekly.title, subtitle: 'Top 10 ezen a héten', ranked: true, load: () => c.top(TopList.weekly, lang, limit: 10), onMore: () => more(TopList.weekly)),
        if (lang != ReadLang.en)
          Shelf(title: hungarianLiterature.name, subtitle: 'Magyar szerzők', load: () => c.category(hungarianLiterature, lang), onMore: () => openCategory(context, hungarianLiterature)),
        Shelf(title: TopList.monthly.title, load: () => c.top(TopList.monthly, lang), onMore: () => more(TopList.monthly)),
        if (lang != ReadLang.en)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: Material(
              borderRadius: BorderRadius.circular(18),
              clipBehavior: Clip.antiAlias,
              child: Ink(
                decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFCE2939), Color(0xFF7A1C27), Color(0xFF2E5A3A)])),
                child: InkWell(
                  onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HungarianScreen())),
                  child: const Padding(
                    padding: EdgeInsets.all(18),
                    child: Row(children: [
                      Icon(Icons.local_library_rounded, size: 36),
                      SizedBox(width: 14),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Friss magyar e-könyvek', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        Text('Közvetlenül a magyar trackerekről (nCore, BitHUmen)', style: TextStyle(color: Colors.white70, fontSize: 13)),
                      ])),
                      Icon(Icons.chevron_right),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
          child: Material(
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Ink(
              decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0xFFE5A00D), Color(0xFF7C4A03), Color(0xFF2A1E05)])),
              child: InkWell(
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => AudiobooksScreen(initialLang: lang == ReadLang.en ? 'en' : 'hu'))),
                child: const Padding(
                  padding: EdgeInsets.all(18),
                  child: Row(children: [
                    Icon(Icons.headphones_rounded, size: 36),
                    SizedBox(width: 14),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Hangoskönyvek', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      Text('Magyarul és angolul – offline, lezárt kijelzővel is', style: TextStyle(color: Colors.white70, fontSize: 13)),
                    ])),
                    Icon(Icons.chevron_right),
                  ]),
                ),
              ),
            ),
          ),
        ),
        const _CategoryStrip(),
        Shelf(title: TopList.yearly.title, load: () => c.top(TopList.yearly, lang), onMore: () => more(TopList.yearly)),
        for (final cat in rest) Shelf(title: cat.name, subtitle: 'Legjobbra értékelt', load: () => c.category(cat, lang, limit: 20), onMore: () => openCategory(context, cat)),
        Shelf(title: TopList.forever.title, load: () => c.top(TopList.forever, lang), onMore: () => more(TopList.forever)),
        const SizedBox(height: 32),
      ]),
    ]);
  }
}

/// Lapozható kiemelt könyvek: elmosott borító háttérrel, nagy borítóval.
class _Hero extends StatefulWidget {
  final List<Book> books;
  const _Hero(this.books);
  @override
  State<_Hero> createState() => _HeroState();
}

class _HeroState extends State<_Hero> {
  int i = 0;
  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final header = Positioned(
      top: top + 12, left: 20, right: 16,
      child: const Row(children: [
        Icon(Icons.auto_stories, color: accent),
        SizedBox(width: 8),
        Expanded(child: Text('Könyvek', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, letterSpacing: -.5))),
        LangButton(),
      ]),
    );
    if (widget.books.isEmpty) return SizedBox(height: top + 70, child: Stack(children: [header]));
    final b = widget.books[i.clamp(0, widget.books.length - 1)];
    return SizedBox(
      height: 470 + top,
      child: Stack(fit: StackFit.expand, children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 500),
          child: ImageFiltered(
            key: ValueKey(b.key),
            imageFilter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
            child: CachedNetworkImage(imageUrl: b.cover('M')!, fit: BoxFit.cover, color: Colors.black45, colorBlendMode: BlendMode.darken),
          ),
        ),
        const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, bg], stops: [.45, 1]))),
        header,
        Positioned.fill(
          top: top + 64,
          child: PageView.builder(
            controller: PageController(viewportFraction: .52),
            onPageChanged: (v) => setState(() => i = v),
            itemCount: widget.books.length,
            itemBuilder: (_, k) => AnimatedScale(
              scale: k == i ? 1 : .86,
              duration: const Duration(milliseconds: 250),
              child: Column(children: [
                Expanded(child: GestureDetector(onTap: () => openBook(context, widget.books[k]), child: BookCover(widget.books[k], radius: 14, size: 'L'))),
                const SizedBox(height: 14),
                AnimatedOpacity(
                  opacity: k == i ? 1 : 0, duration: const Duration(milliseconds: 250),
                  child: Column(children: [
                    Text(widget.books[k].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Flexible(child: Text(widget.books[k].author, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white60))),
                      if (widget.books[k].hasHu) const Padding(padding: EdgeInsets.only(left: 6), child: LangBadge('hun')),
                      if (widget.books[k].hasEn) const Padding(padding: EdgeInsets.only(left: 4), child: LangBadge('eng')),
                    ]),
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _CategoryStrip extends StatelessWidget {
  const _CategoryStrip();
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.fromLTRB(20, 28, 20, 12), child: Text('Böngéssz kategóriák szerint', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
        SizedBox(
          height: 86,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            scrollDirection: Axis.horizontal,
            itemCount: categories.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) => SizedBox(width: 150, child: CategoryCard(categories[i])),
          ),
        ),
      ]);
}
