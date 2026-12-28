import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../main.dart' show accent, placeholder;
import 'detail.dart';
import 'models.dart';
import 'state.dart';

const posterGrid = SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 150, childAspectRatio: 0.5, crossAxisSpacing: 12, mainAxisSpacing: 14);

void snack(BuildContext context, Object message) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(message is String ? message : message is ApiException ? message.message : 'A szerver nem érhető el.')));

String errorText(Object e) => e is ApiException ? e.message : 'A szerver nem érhető el.';

/// Hitelesített kép a szerverről, lágy megjelenéssel.
class NetImage extends StatelessWidget {
  final String url;
  final Widget? fallback;
  final int? cacheWidth;
  final Alignment alignment;
  const NetImage(this.url, {super.key, this.fallback, this.cacheWidth, this.alignment = Alignment.center});
  @override
  Widget build(BuildContext context) => CachedNetworkImage(
        imageUrl: url, httpHeaders: context.read<Api>().headers, fit: BoxFit.cover, memCacheWidth: cacheWidth, alignment: alignment,
        fadeInDuration: const Duration(milliseconds: 250), placeholder: (_, _) => const ColoredBox(color: placeholder),
        errorWidget: (_, _, _) => fallback ?? const ColoredBox(color: placeholder),
      );
}

String tmdbImage(Api api, String path, {String size = 'w342'}) => '${api.uri('/api/discover/image')}?path=${Uri.encodeQueryComponent(path)}&size=$size';

class Tag extends StatelessWidget {
  final String text;
  final Color color;
  final bool solid;
  const Tag(this.text, {super.key, this.color = Colors.white70, this.solid = false});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(color: solid ? color : color.withValues(alpha: .18), borderRadius: BorderRadius.circular(6)),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: solid ? Colors.black : color)),
      );
}

class TitleFallback extends StatelessWidget {
  final String title;
  const TitleFallback(this.title, {super.key});
  @override
  Widget build(BuildContext context) => Container(color: placeholder, alignment: Alignment.center, padding: const EdgeInsets.all(8), child: Text(title, textAlign: TextAlign.center, maxLines: 5, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 12)));
}

class Poster extends StatelessWidget {
  final Media m;
  final double width;
  const Poster(this.m, {super.key, this.width = 124});
  @override
  Widget build(BuildContext context) {
    final job = context.select<MediaState, SubtitleJob?>((s) => s.jobs.where((j) => j.itemId == m.id && j.active).firstOrNull);
    return SizedBox(
      width: width,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(id: m.id))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          AspectRatio(
            aspectRatio: 2 / 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: Stack(fit: StackFit.expand, children: [
                m.hasPoster ? NetImage(context.read<Api>().imageUrl(m.id), cacheWidth: 400, fallback: TitleFallback(m.title)) : TitleFallback(m.title),
                if (job != null)
                  Align(alignment: Alignment.bottomCenter, child: Container(
                    color: Colors.black87, padding: const EdgeInsets.all(6),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      LinearProgressIndicator(value: job.progress.clamp(0, 1)),
                      const SizedBox(height: 4),
                      Text('Felirat ${(job.progress * 100).round()}%', style: const TextStyle(fontSize: 11)),
                    ]),
                  )),
              ]),
            ),
          ),
          const SizedBox(height: 6),
          Text(m.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          if (m.year != null) Text('${m.year}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
        ]),
      ),
    );
  }
}

class Shelf extends StatelessWidget {
  final String title;
  final List<Media> items;
  final VoidCallback? onAll;
  const Shelf(this.title, this.items, {super.key, this.onAll});
  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 22, 8, 10), child: Row(children: [
        Expanded(child: Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700))),
        if (onAll != null) GestureDetector(onTap: onAll, child: const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('Összes', style: TextStyle(color: accent, fontWeight: FontWeight.w600)))),
      ])),
      SizedBox(
        height: 240,
        child: ListView.separated(padding: const EdgeInsets.symmetric(horizontal: 16), scrollDirection: Axis.horizontal, itemCount: items.length, separatorBuilder: (_, _) => const SizedBox(width: 12), itemBuilder: (_, i) => Poster(items[i])),
      ),
    ]);
  }
}

class ErrorRetry extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const ErrorRetry(this.message, this.onRetry, {super.key});
  @override
  Widget build(BuildContext context) => Center(child: Padding(padding: const EdgeInsets.all(32), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.cloud_off_rounded, size: 48, color: Colors.white24),
        const SizedBox(height: 12),
        Text(message, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 16),
        FilledButton.tonal(onPressed: onRetry, child: const Text('Újra')),
      ])));
}

/// Betöltő: a frissítés alatt a régi tartalom marad látható; lejátszás vagy kedvencelés után magától frissül.
class Load<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext, T) builder;
  const Load({super.key, required this.load, required this.builder});
  @override
  State<Load<T>> createState() => _LoadState<T>();
}

class _LoadState<T> extends State<Load<T>> {
  T? data;
  Object? error;
  late final MediaState st = context.read<MediaState>();
  late int rev = st.rev;
  int _gen = 0;

  @override
  void initState() { super.initState(); st.addListener(_changed); _run(); }
  @override
  void dispose() { st.removeListener(_changed); super.dispose(); }
  void _changed() { if (st.rev != rev) { rev = st.rev; _run(); } }

  Future<void> _run() async {
    final g = ++_gen;
    try {
      final d = await widget.load();
      if (mounted && g == _gen) setState(() { data = d; error = null; });
    } catch (e) {
      if (!mounted || g != _gen) return;
      if (data != null) { snack(context, e); } else { setState(() => error = e); }
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    if (d == null) {
      return error != null ? ErrorRetry(errorText(error!), () { setState(() => error = null); _run(); }) : const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(onRefresh: _run, child: widget.builder(context, d));
  }
}
