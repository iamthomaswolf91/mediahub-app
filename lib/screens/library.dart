import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../auth.dart';
import '../library_state.dart';
import '../main.dart' show accent, surface;
import '../models.dart';
import 'lang_sheet.dart';
import '../audio.dart';
import 'player.dart';
import 'reader.dart';

/// Könyvtáram: a szerveren futó / kész e-könyv letöltések, telefonra mentés és megnyitás.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late final LibraryState lib = context.read<LibraryState>();
  @override
  void initState() { super.initState(); lib.watch(); }
  @override
  void dispose() { lib.unwatch(); super.dispose(); }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<LibraryState>();
    final active = s.items.where((d) => d.job.active).toList();
    final ready = s.items.where((d) => !d.job.active && (d.files.isNotEmpty || d.isAudio)).toList();
    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: s.refresh,
        child: CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 8, 8),
              child: Row(children: [
                const Expanded(child: Text('Könyvtáram', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800))),
                const LangButton(),
                PopupMenuButton<String>(
                  icon: const CircleAvatar(radius: 16, backgroundColor: surface, child: Icon(Icons.person, size: 18)),
                  onSelected: (v) => v == 'wifi' ? s.setAutoWifi(!s.autoWifi) : context.read<AuthState>().logout(),
                  itemBuilder: (_) => [
                    CheckedPopupMenuItem(value: 'wifi', checked: s.autoWifi, child: const Text('Automatikus mentés Wi-Fi-n')),
                    const PopupMenuDivider(),
                    const PopupMenuItem(value: 'logout', child: Text('Kijelentkezés')),
                  ],
                ),
              ]),
            ),
          ),
          if (s.offline)
            SliverToBoxAdapter(child: Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(12)),
              child: const Row(children: [
                Icon(Icons.cloud_off, size: 18, color: Colors.white60),
                SizedBox(width: 10),
                Expanded(child: Text('Nincs kapcsolat a szerverrel. A telefonra mentett könyvek offline is olvashatók.', style: TextStyle(color: Colors.white70, fontSize: 13))),
              ]),
            )),
          if (!s.loaded) const SliverFillRemaining(child: Center(child: CircularProgressIndicator())),
          if (s.loaded && s.error != null && s.items.isEmpty) SliverFillRemaining(child: Center(child: Text(s.error!, style: const TextStyle(color: Colors.white54)))),
          if (s.loaded && s.error == null && s.items.isEmpty)
            const SliverFillRemaining(child: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.bookmarks_outlined, size: 64, color: Colors.white12),
              SizedBox(height: 12),
              Text('Még üres a polcod.', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              SizedBox(height: 4),
              Text('Válassz egy könyvet és töltsd le.', style: TextStyle(color: Colors.white54)),
            ]))),
          if (active.isNotEmpty) ...[
            _header('Letöltés alatt'),
            SliverList.builder(itemCount: active.length, itemBuilder: (_, i) => _ActiveCard(active[i].job)),
          ],
          if (ready.isNotEmpty) ...[
            _header('Polcon'),
            SliverList.builder(itemCount: ready.length, itemBuilder: (_, i) => _ReadyCard(ready[i])),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ]),
      ),
    );
  }

  Widget _header(String t) => SliverToBoxAdapter(child: Padding(padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
      child: Text(t.toUpperCase(), style: const TextStyle(color: Colors.white54, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.2))));
}

Future<void> _guard(BuildContext context, Future<void> Function() f) async {
  try { await f(); } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString()))); }
}

class _ActiveCard extends StatelessWidget {
  final Torrent t;
  const _ActiveCard(this.t);
  @override
  Widget build(BuildContext context) {
    final lib = context.read<LibraryState>();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        SizedBox(
          width: 44, height: 44,
          child: Stack(alignment: Alignment.center, children: [
            CircularProgressIndicator(value: t.progress, strokeWidth: 3.5, backgroundColor: Colors.white10, color: t.paused ? Colors.white38 : accent),
            Text('${(t.progress * 100).round()}%', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          ]),
        ),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text([statusHu[t.status] ?? t.status, fmtBytes(t.sizeBytes), if (t.downloadSpeed > 0) '${fmtBytes(t.downloadSpeed)}/s', fmtEta(t.etaSeconds)].where((x) => x.isNotEmpty).join(' · '),
              style: const TextStyle(color: Colors.white54, fontSize: 12)),
        ])),
        IconButton(onPressed: () => _guard(context, () => lib.pause(t)), icon: Icon(t.paused ? Icons.play_arrow_rounded : Icons.pause_rounded)),
        IconButton(onPressed: () => _guard(context, () => lib.remove(t)), icon: const Icon(Icons.close_rounded, color: Colors.white38)),
      ]),
    );
  }
}

class _ReadyCard extends StatelessWidget {
  final BookDownload d;
  const _ReadyCard(this.d);
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryState>();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
          child: Row(children: [
            Container(
              width: 40, height: 54,
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), gradient: const LinearGradient(colors: [Color(0xFFE5A00D), Color(0xFF7C4A03)])),
              child: Icon(d.isAudio ? Icons.headphones_rounded : Icons.menu_book_rounded, color: Colors.black87),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(d.job.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700))),
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert, color: Colors.white38),
              onSelected: (_) => _guard(context, () => lib.remove(d.job)),
              itemBuilder: (_) => const [PopupMenuItem(value: 'del', child: Text('Törlés a szerverről'))],
            ),
          ]),
        ),
        if (d.isAudio) _AudioRow(d),
        for (final f in d.files)
          FutureBuilder<bool>(
            future: lib.isSaved(d.job, f),
            builder: (_, saved) {
              final p = lib.saving['${d.job.id}/${f.index}'];
              final onPhone = saved.data ?? false;
              return ListTile(
                dense: true,
                leading: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(color: accent.withValues(alpha: .18), borderRadius: BorderRadius.circular(6)),
                  child: Text(f.ext, style: const TextStyle(color: accent, fontSize: 11, fontWeight: FontWeight.w800)),
                ),
                title: Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(onPhone ? '${fmtBytes(f.sizeBytes)} · a telefonon' : fmtBytes(f.sizeBytes)),
                onLongPress: onPhone ? () => _guard(context, () => lib.deleteLocal(d.job, f)) : null,
                trailing: p != null
                    ? SizedBox(width: 28, height: 28, child: CircularProgressIndicator(value: p, strokeWidth: 3))
                    : FilledButton.tonalIcon(
                        onPressed: () => _guard(context, () async {
                          if (f.ext == 'EPUB') {
                            final file = await lib.ensureLocal(d.job, f);
                            if (context.mounted) await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReaderScreen(file: file, title: d.job.name)));
                          } else {
                            await lib.openExternal(d.job, f);
                          }
                        }),
                        icon: Icon(onPhone ? Icons.auto_stories : Icons.download_rounded, size: 18),
                        label: Text(onPhone ? 'Olvasás' : 'Letöltés'),
                      ),
              );
            },
          ),
        const SizedBox(height: 6),
      ]),
    );
  }
}

/// Hangoskönyv sor: fejezetszám, offline állapot, hallgatás.
class _AudioRow extends StatelessWidget {
  final BookDownload d;
  const _AudioRow(this.d);
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryState>();
    final p = lib.saving['${d.job.id}/audio'];
    final total = d.audio.fold<int>(0, (a, f) => a + f.sizeBytes);
    return FutureBuilder<int>(
      future: lib.savedAudioCount(d),
      builder: (_, s) {
        final saved = s.data ?? 0;
        final all = saved == d.audio.length;
        return ListTile(
          dense: true,
          leading: const Icon(Icons.graphic_eq_rounded, color: accent),
          title: Text(d.audio.length == 1 ? 'Hangoskönyv' : 'Hangoskönyv · ${d.audio.length} fájl'),
          subtitle: FutureBuilder<double?>(
            future: AudioState.progressOf(d),
            builder: (_, pr) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text([fmtBytes(total), if (pr.data != null) '${(pr.data! * 100).round()}% meghallgatva', if (all) 'offline' else if (saved > 0) '$saved/${d.audio.length} a telefonon'].join(' · ')),
              if (pr.data != null) Padding(padding: const EdgeInsets.only(top: 4), child: LinearProgressIndicator(value: pr.data, minHeight: 2, color: accent, backgroundColor: Colors.white10)),
            ]),
          ),
          onLongPress: saved > 0 ? () => _guard(context, () => lib.deleteAudio(d)) : null,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (p != null)
              Padding(padding: const EdgeInsets.all(8), child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(value: p, strokeWidth: 3)))
            else if (!all)
              IconButton(tooltip: 'Mentés a telefonra', onPressed: () => _guard(context, () => lib.saveAudio(d)), icon: const Icon(Icons.download_for_offline_outlined)),
            FilledButton.tonalIcon(onPressed: () => openPlayer(context, d), icon: const Icon(Icons.play_arrow_rounded, size: 18), label: const Text('Hallgatás')),
          ]),
        );
      },
    );
  }
}
