import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import '../audio.dart';
import '../library_state.dart';
import '../main.dart' show accent, bg, surface;
import '../models.dart';

String fmtDur(Duration d) {
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  String two(int x) => x.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

Future<void> openPlayer(BuildContext context, BookDownload d) async {
  final a = context.read<AudioState>();
  final m = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context);
  try {
    await a.open(d);
    a.player.play();
    nav.push(MaterialPageRoute(builder: (_) => const PlayerScreen()));
  } catch (e) {
    m.showSnackBar(SnackBar(content: Text('A lejátszás nem indult: $e')));
  }
}

class _Cover extends StatelessWidget {
  final double size;
  const _Cover(this.size);
  @override
  Widget build(BuildContext context) => Container(
        width: size, height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(size * .1),
          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFFE5A00D), Color(0xFF7C4A03), Color(0xFF2A1E05)]),
          boxShadow: size > 100 ? [BoxShadow(color: accent.withValues(alpha: .25), blurRadius: 40, offset: const Offset(0, 16))] : null,
        ),
        child: Icon(Icons.headphones_rounded, size: size * .45, color: Colors.black87),
      );
}

class PlayerScreen extends StatelessWidget {
  const PlayerScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AudioState>();
    final d = a.current;
    if (d == null) return const Scaffold(body: Center(child: Text('Nincs lejátszás.')));
    final p = a.player;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 30), onPressed: () => Navigator.pop(context)),
        actions: [
          _SaveButton(d),
          IconButton(tooltip: 'Fejezetek', icon: const Icon(Icons.format_list_numbered_rounded), onPressed: () => _chapters(context, a)),
        ],
      ),
      body: Container(
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2A1E05), bg], stops: [0, .55])),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 8, 28, 24),
            child: Column(children: [
              const Spacer(),
              LayoutBuilder(builder: (_, c) => _Cover(c.maxWidth.clamp(120, 300).toDouble())),
              const Spacer(),
              Text(d.job.name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.2)),
              const SizedBox(height: 6),
              Text(a.chapter == null ? '' : '${(p.currentIndex ?? 0) + 1}/${a.tracks.length} · ${a.chapter!.title}',
                  textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: accent, fontSize: 14)),
              const SizedBox(height: 4),
              // Teljes könyv haladása (fejezethosszakkal súlyozva) és a hátralévő idő az aktuális sebességgel.
              StreamBuilder<Duration>(
                stream: p.positionStream,
                builder: (_, _) => Text('Teljes könyv: ${(a.fraction() * 100).toStringAsFixed(1)}% · hátra ${fmtDur(a.remaining())}',
                    textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ),
              const SizedBox(height: 20),
              StreamBuilder<Duration>(
                stream: p.positionStream,
                builder: (_, s) {
                  final pos = s.data ?? Duration.zero;
                  final dur = p.duration ?? Duration.zero;
                  final max = dur.inMilliseconds.toDouble().clamp(1, double.infinity).toDouble();
                  return Column(children: [
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(trackHeight: 4, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7)),
                      child: Slider(value: pos.inMilliseconds.toDouble().clamp(0, max).toDouble(), max: max, onChanged: (v) => p.seek(Duration(milliseconds: v.round()))),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 22),
                      child: Row(children: [
                        Text(fmtDur(pos), style: const TextStyle(color: Colors.white54, fontSize: 12)),
                        const Spacer(),
                        Text('-${fmtDur(dur - pos < Duration.zero ? Duration.zero : dur - pos)}', style: const TextStyle(color: Colors.white54, fontSize: 12)),
                      ]),
                    ),
                  ]);
                },
              ),
              const SizedBox(height: 8),
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                IconButton(iconSize: 32, onPressed: p.hasPrevious ? p.seekToPrevious : null, icon: const Icon(Icons.skip_previous_rounded)),
                IconButton(iconSize: 34, onPressed: () => a.seekBy(const Duration(seconds: -30)), icon: const Icon(Icons.replay_30_rounded)),
                StreamBuilder<PlayerState>(
                  stream: p.playerStateStream,
                  builder: (_, s) {
                    final st = s.data;
                    final loading = st?.processingState == ProcessingState.loading || st?.processingState == ProcessingState.buffering;
                    return SizedBox(
                      width: 76, height: 76,
                      child: loading
                          ? const Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(strokeWidth: 3))
                          : IconButton.filled(
                              iconSize: 44,
                              style: IconButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.black),
                              onPressed: p.playing ? p.pause : p.play,
                              icon: Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded)),
                    );
                  },
                ),
                IconButton(iconSize: 34, onPressed: () => a.seekBy(const Duration(seconds: 30)), icon: const Icon(Icons.forward_30_rounded)),
                IconButton(iconSize: 32, onPressed: p.hasNext ? p.seekToNext : null, icon: const Icon(Icons.skip_next_rounded)),
              ]),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                TextButton.icon(onPressed: () => _speed(context, a), icon: const Icon(Icons.speed_rounded), label: Text('${p.speed.toStringAsFixed(p.speed == p.speed.roundToDouble() ? 1 : 2)}×')),
                TextButton.icon(
                  onPressed: () => _sleep(context, a),
                  icon: Icon(a.sleepAt != null || a.sleepAtChapterEnd ? Icons.bedtime : Icons.bedtime_outlined),
                  label: Text(a.sleepAtChapterEnd ? 'Fejezet végén' : a.sleepAt != null ? '${a.sleepAt!.difference(DateTime.now()).inMinutes + 1} perc' : 'Alvásidőzítő'),
                ),
              ]),
            ]),
          ),
        ),
      ),
    );
  }

  void _speed(BuildContext context, AudioState a) => showModalBottomSheet(
        context: context, backgroundColor: surface,
        builder: (_) => SafeArea(child: Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
          const SizedBox(width: double.infinity, child: Padding(padding: EdgeInsets.all(16), child: Text('Lejátszási sebesség', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)))),
          for (final v in [0.75, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0])
            ChoiceChip(label: Text('$v×'), selected: a.player.speed == v, onSelected: (_) { a.setSpeed(v); Navigator.pop(context); }),
          const SizedBox(width: double.infinity, height: 20),
        ])),
      );

  void _sleep(BuildContext context, AudioState a) => showModalBottomSheet(
        context: context, backgroundColor: surface,
        builder: (_) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(padding: EdgeInsets.all(16), child: Text('Alvásidőzítő', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
          for (final m in [10, 15, 30, 45, 60])
            ListTile(title: Text('$m perc'), onTap: () { a.setSleep(Duration(minutes: m)); Navigator.pop(context); }),
          ListTile(title: const Text('A fejezet végén'), onTap: () { a.setSleep(Duration.zero); Navigator.pop(context); }),
          ListTile(title: const Text('Kikapcsolás', style: TextStyle(color: Colors.white54)), onTap: () { a.setSleep(null); Navigator.pop(context); }),
        ])),
      );

  void _chapters(BuildContext context, AudioState a) => showModalBottomSheet(
        context: context, backgroundColor: surface, isScrollControlled: true,
        builder: (_) => DraggableScrollableSheet(
          expand: false, initialChildSize: .6, maxChildSize: .92,
          builder: (_, sc) => ListView.builder(
            controller: sc,
            itemCount: a.tracks.length,
            itemBuilder: (_, i) {
              final t = a.tracks[i];
              final cur = a.player.currentIndex == i;
              return ListTile(
                leading: Text('${i + 1}', style: TextStyle(color: cur ? accent : Colors.white38, fontWeight: FontWeight.w800)),
                title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: cur ? accent : null)),
                subtitle: Text('${t.estimated ? '~' : ''}${fmtDur(Duration(milliseconds: t.durMs))}'),
                trailing: cur ? const Icon(Icons.graphic_eq_rounded, color: accent) : null,
                onTap: () { a.player.seek(Duration.zero, index: i); a.player.play(); Navigator.pop(context); },
              );
            },
          ),
        ),
      );
}

/// Összes fejezet mentése a telefonra (offline hallgatás) / törlése.
class _SaveButton extends StatelessWidget {
  final BookDownload d;
  const _SaveButton(this.d);
  @override
  Widget build(BuildContext context) {
    final lib = context.watch<LibraryState>();
    final p = lib.saving['${d.job.id}/audio'];
    if (p != null) return Padding(padding: const EdgeInsets.all(14), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(value: p, strokeWidth: 3)));
    return FutureBuilder<int>(
      future: lib.savedAudioCount(d),
      builder: (_, s) {
        final all = s.data == d.audio.length;
        return IconButton(
          tooltip: all ? 'A telefonon (offline)' : 'Mentés a telefonra',
          icon: Icon(all ? Icons.download_done_rounded : Icons.download_for_offline_outlined, color: all ? Colors.greenAccent : null),
          onPressed: all ? null : () async {
            final m = ScaffoldMessenger.of(context);
            try { await lib.saveAudio(d); m.showSnackBar(const SnackBar(content: Text('Elmentve – offline is hallgatható.'))); }
            catch (e) { m.showSnackBar(SnackBar(content: Text(e.toString()))); }
          },
        );
      },
    );
  }
}

/// Alsó mini-lejátszó (a navigációs sáv felett), amíg szól valami.
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});
  @override
  Widget build(BuildContext context) {
    final a = context.watch<AudioState>();
    final d = a.current;
    if (d == null) return const SizedBox.shrink();
    final p = a.player;
    return Material(
      color: const Color(0xFF1C1A14),
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlayerScreen())),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          StreamBuilder<Duration>(
            stream: p.positionStream,
            builder: (_, s) {
              final dur = p.duration?.inMilliseconds ?? 0;
              return LinearProgressIndicator(minHeight: 2, value: dur > 0 ? ((s.data?.inMilliseconds ?? 0) / dur).clamp(0, 1).toDouble() : 0, color: accent, backgroundColor: Colors.white10);
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
            child: Row(children: [
              const _Cover(40),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d.job.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
                if (a.chapter != null) Text(a.chapter!.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 12)),
              ])),
              IconButton(onPressed: () => a.seekBy(const Duration(seconds: -30)), icon: const Icon(Icons.replay_30_rounded)),
              IconButton(onPressed: p.playing ? p.pause : p.play, icon: Icon(p.playing ? Icons.pause_rounded : Icons.play_arrow_rounded, size: 30)),
              IconButton(onPressed: a.stop, icon: const Icon(Icons.close_rounded, color: Colors.white38)),
            ]),
          ),
        ]),
      ),
    );
  }
}
