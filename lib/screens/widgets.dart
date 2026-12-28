import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../main.dart' show accent, placeholder;
import '../models.dart';
import 'detail.dart';
import 'lang_sheet.dart';

void openBook(BuildContext context, Book b) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => DetailScreen(book: b)));

/// Könyvborító 2:3 arányban, árnyékkal és enyhe „gerinc” csíkkal a bal szélen.
class BookCover extends StatelessWidget {
  final Book book;
  final double radius;
  final String size;
  const BookCover(this.book, {super.key, this.radius = 10, this.size = 'M'});
  @override
  Widget build(BuildContext context) {
    final url = book.cover(size);
    return AspectRatio(
      aspectRatio: 2 / 3,
      child: Container(
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(radius), boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 6))]),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(fit: StackFit.expand, children: [
            url == null
                ? _Fallback(book)
                : CachedNetworkImage(imageUrl: url, fit: BoxFit.cover, fadeInDuration: const Duration(milliseconds: 200), memCacheWidth: size == 'L' ? 600 : 300,
                    placeholder: (_, _) => Container(color: placeholder), errorWidget: (_, _, _) => _Fallback(book)),
            Positioned(left: 0, top: 0, bottom: 0, width: 6, child: DecoratedBox(decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Colors.black.withValues(alpha: .35), Colors.transparent])))),
          ]),
        ),
      ),
    );
  }
}

class _Fallback extends StatelessWidget {
  final Book b;
  const _Fallback(this.b);
  @override
  Widget build(BuildContext context) => Container(
        color: placeholder,
        padding: const EdgeInsets.all(10),
        alignment: Alignment.center,
        child: Text(b.title, textAlign: TextAlign.center, maxLines: 5, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, color: Colors.white70)),
      );
}

/// Könyv kártya: borító + cím + szerző.
class BookTile extends StatelessWidget {
  final Book book;
  final int? rank;
  const BookTile(this.book, {super.key, this.rank});
  @override
  Widget build(BuildContext context) => GestureDetector(
        onTap: () => openBook(context, book),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Stack(clipBehavior: Clip.none, children: [
            BookCover(book),
            if (book.hasHu || book.hasEn)
              Positioned(right: 6, top: 6, child: Column(children: [
                if (book.hasHu) const LangBadge('hun'),
                if (book.hasHu && book.hasEn) const SizedBox(height: 3),
                if (book.hasEn) const LangBadge('eng'),
              ])),
            if (rank != null)
              Positioned(left: -4, bottom: -10, child: Text('$rank', style: TextStyle(fontSize: 44, fontWeight: FontWeight.w900, height: 1, color: Colors.white,
                  shadows: const [Shadow(color: Colors.black, blurRadius: 12)]))),
          ]),
          const SizedBox(height: 10),
          Text(book.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, height: 1.2)),
          const SizedBox(height: 2),
          Text(book.author, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 12)),
        ]),
      );
}

/// Vízszintes polc címmel.
class Shelf extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Future<List<Book>> Function() load;
  final bool ranked;
  final VoidCallback? onMore;
  const Shelf({super.key, required this.title, required this.load, this.subtitle, this.ranked = false, this.onMore});
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 8, 12),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
              if (subtitle != null) Text(subtitle!, style: const TextStyle(color: Colors.white54, fontSize: 13)),
            ])),
            if (onMore != null) TextButton(onPressed: onMore, child: const Text('Mind')),
          ]),
        ),
        SizedBox(
          height: 250,
          child: Load<List<Book>>(
            load,
            (books) => ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              scrollDirection: Axis.horizontal,
              itemCount: books.length,
              separatorBuilder: (_, _) => SizedBox(width: ranked ? 22 : 14),
              itemBuilder: (_, i) => SizedBox(width: 128, child: BookTile(books[i], rank: ranked ? i + 1 : null)),
            ),
          ),
        ),
      ]);
}

/// Általános betöltő (hiba esetén újrapróbálás).
class Load<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(T) builder;
  const Load(this.load, this.builder, {super.key});
  @override
  State<Load<T>> createState() => _LoadState<T>();
}

class _LoadState<T> extends State<Load<T>> {
  late Future<T> f = widget.load();
  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: f,
        builder: (_, s) {
          if (s.hasError) {
            return Center(child: TextButton.icon(onPressed: () => setState(() => f = widget.load()), icon: const Icon(Icons.refresh), label: const Text('Nem sikerült betölteni – újra')));
          }
          if (!s.hasData) return const Center(child: CircularProgressIndicator(strokeWidth: 2, color: accent));
          return widget.builder(s.data as T);
        },
      );
}

/// Rács (kategória / keresés / toplista teljes nézet).
class BookGrid extends StatelessWidget {
  final List<Book> books;
  final ScrollController? controller;
  final bool ranked;
  const BookGrid(this.books, {super.key, this.controller, this.ranked = false});
  @override
  Widget build(BuildContext context) => GridView.builder(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 160, childAspectRatio: .48, crossAxisSpacing: 16, mainAxisSpacing: 16),
        itemCount: books.length,
        itemBuilder: (_, i) => BookTile(books[i], rank: ranked ? i + 1 : null),
      );
}
