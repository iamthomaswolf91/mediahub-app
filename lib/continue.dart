import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'library_state.dart';
import 'main.dart' show accent, surface;
import 'screens/player.dart';
import 'screens/reader.dart';

/// Az utoljára olvasott e-könyv és hallgatott hangoskönyv (a főoldal „Folytatás” kártyáihoz).
class LastActivity {
  final String kind; // 'book' | 'audio'
  final String id; // e-könyv: helyi fájl útvonala; hangoskönyv: letöltés (job) azonosító
  final String title;
  final double progress;
  final String? detail;
  final DateTime at;
  LastActivity({required this.kind, required this.id, required this.title, required this.progress, this.detail, DateTime? at}) : at = at ?? DateTime.now();

  static final changed = ValueNotifier<int>(0);
  static DateTime _lastBump = DateTime(0);

  Map<String, dynamic> toJson() => {'kind': kind, 'id': id, 'title': title, 'progress': progress, 'detail': detail, 'at': at.toIso8601String()};
  factory LastActivity.fromJson(Map<String, dynamic> j) =>
      LastActivity(kind: j['kind'], id: j['id'], title: j['title'], progress: (j['progress'] as num).toDouble(), detail: j['detail'], at: DateTime.tryParse(j['at'] ?? ''));

  static Future<void> save(LastActivity a) async {
    await (await SharedPreferences.getInstance()).setString('last:${a.kind}', jsonEncode(a.toJson()));
    // Ritkított értesítés (a lejátszó 5 mp-enként ment): a kártya legfeljebb 20 mp-enként épül újra.
    if (DateTime.now().difference(_lastBump) > const Duration(seconds: 20)) { _lastBump = DateTime.now(); changed.value++; }
  }

  static Future<List<LastActivity>> load() async {
    final p = await SharedPreferences.getInstance();
    final l = <LastActivity>[];
    for (final k in ['last:audio', 'last:book']) {
      final s = p.getString(k);
      if (s != null) { try { l.add(LastActivity.fromJson(jsonDecode(s))); } catch (_) {} }
    }
    return l..sort((a, b) => b.at.compareTo(a.at));
  }
}

/// „Folytatás” kártyák a főoldal tetején.
class ContinueStrip extends StatelessWidget {
  const ContinueStrip({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: LastActivity.changed,
        builder: (_, _, _) => FutureBuilder<List<LastActivity>>(
          future: LastActivity.load(),
          builder: (_, s) {
            final l = s.data ?? const [];
            if (l.isEmpty) return const SizedBox.shrink();
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Folytatás', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                for (final a in l) _Card(a),
              ]),
            );
          },
        ),
      );
}

class _Card extends StatelessWidget {
  final LastActivity a;
  const _Card(this.a);

  Future<void> _open(BuildContext context) async {
    final m = ScaffoldMessenger.of(context);
    if (a.kind == 'book') {
      final f = File(a.id);
      if (!await f.exists()) { m.showSnackBar(const SnackBar(content: Text('A könyv már nincs a telefonon.'))); return; }
      if (context.mounted) await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReaderScreen(file: f, title: a.title)));
      return;
    }
    final lib = context.read<LibraryState>();
    if (!lib.loaded) await lib.refresh();
    final d = lib.items.where((x) => x.job.id == a.id && x.isAudio).firstOrNull;
    if (d == null) { m.showSnackBar(const SnackBar(content: Text('A hangoskönyv nem található (törölve?).'))); return; }
    if (context.mounted) await openPlayer(context, d);
  }

  @override
  Widget build(BuildContext context) {
    final audio = a.kind == 'audio';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(context),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Container(
                width: 46, height: 46,
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), gradient: const LinearGradient(colors: [Color(0xFFE5A00D), Color(0xFF7C4A03)])),
                child: Icon(audio ? Icons.headphones_rounded : Icons.auto_stories, color: Colors.black87),
              ),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(a.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text([audio ? 'Hallgatás' : 'Olvasás', '${(a.progress * 100).round()}%', ?a.detail].join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54, fontSize: 12)),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: a.progress, minHeight: 3, color: accent, backgroundColor: Colors.white10, borderRadius: BorderRadius.circular(2)),
              ])),
              const SizedBox(width: 8),
              Icon(audio ? Icons.play_circle_fill_rounded : Icons.chevron_right_rounded, color: accent, size: 34),
            ]),
          ),
        ),
      ),
    );
  }
}
