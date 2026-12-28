import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../auth.dart';
import '../main.dart' show accent, surface;
import 'models.dart';
import 'state.dart';
import 'widgets.dart';

const _label = {'Queued': 'Sorban', 'Submitted': 'Beküldve', 'Downloading': 'Letöltés', 'Paused': 'Szüneteltetve', 'Completed': 'Kész', 'Importing': 'Importálás', 'Imported': 'Importálva', 'NeedsApproval': 'Jóváhagyásra vár', 'Failed': 'Hiba'};
String torrentLabel(String s) => _label[s] ?? s;
const _doing = {
  'Queued': 'Vár a sorban, hamarosan beküldjük a letöltőnek.', 'Submitted': 'Beküldve a letöltőnek, a kapcsolódás folyamatban.', 'Downloading': 'Letöltés folyamatban.',
  'Paused': 'Szüneteltetve.', 'Completed': 'A letöltés kész, az import következik.', 'Importing': 'Importálás a könyvtárba.',
  'Imported': 'Bekerült a könyvtárba: pár percen belül megtalálod a Filmek vagy a Sorozatok között.', 'NeedsApproval': 'Nem azonosítható automatikusan, jóváhagyás kell.', 'Failed': 'Hiba történt.',
};
const _steps = ['Sorban', 'Letöltés', 'Kész', 'Importálás', 'A könyvtárban'];
int _step(String s) => const {'Downloading': 1, 'Paused': 1, 'Completed': 2, 'NeedsApproval': 2, 'Importing': 3, 'Imported': 4}[s] ?? 0;
Color _tone(String s) => switch (s) { 'Failed' => Colors.redAccent, 'Imported' || 'Completed' => Colors.greenAccent, 'NeedsApproval' || 'Paused' => Colors.amber, _ => Colors.white70 };

String fmtEta(int? s) {
  if (s == null || s < 0 || s >= 8640000) return '–';
  final h = s ~/ 3600, m = (s % 3600) ~/ 60;
  return h > 0 ? '$h ó $m p' : m > 0 ? '$m p ${s % 60} mp' : '$s mp';
}

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});
  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  late final MediaState st = context.read<MediaState>();
  final magnet = TextEditingController();
  Timer? timer;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    st.refreshTorrents();
    timer = Timer.periodic(const Duration(seconds: 5), (_) {
      final life = WidgetsBinding.instance.lifecycleState;
      if (life == null || life == AppLifecycleState.resumed) st.refreshTorrents(); // háttérben nem kérdezget
    });
  }

  @override
  void dispose() { timer?.cancel(); magnet.dispose(); super.dispose(); }

  Future<bool> _run(Future<dynamic> Function() f) async {
    setState(() => busy = true);
    var ok = false;
    try { await f(); ok = true; await st.refreshTorrents(); } catch (e) { if (mounted) snack(context, e); }
    if (mounted) setState(() => busy = false);
    return ok;
  }

  Future<void> _add() async {
    final m = magnet.text.trim();
    if (m.isEmpty) return;
    if (!m.startsWith('magnet:')) { snack(context, 'Ez nem magnet link.'); return; }
    if (await _run(() => st.api.post('/api/torrents', {'magnet': m})) && mounted) magnet.clear();
  }

  Future<void> _pick() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['torrent']);
    for (final f in files) {
      final path = f.path;
      if (path != null && mounted) await _run(() async => st.api.upload('/api/torrents/file', 'file', f.name, await File(path).readAsBytes()));
    }
  }

  Future<void> _delete(Torrent t) async {
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(title: const Text('Biztosan törlöd?'), content: Text('${t.name}\n\nA letöltött fájlok is törlődnek. Ami már bekerült a könyvtárba, megmarad.'), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Mégse')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Törlés', style: TextStyle(color: Colors.redAccent)))]));
    if (ok == true && mounted) await _run(() => st.api.delete('/api/torrents/${t.id}'));
  }

  @override
  Widget build(BuildContext context) {
    final me = context.watch<AuthState>().me;
    final s = context.watch<MediaState>();
    final items = s.torrents;
    if (me == null) return const SizedBox.shrink();
    if (items == null) return s.torrentError != null ? ErrorRetry(s.torrentError!, st.refreshTorrents) : const Center(child: CircularProgressIndicator());
    return RefreshIndicator(
      onRefresh: st.refreshTorrents,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        const Text('Letöltések', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
        const SizedBox(height: 12),
        if (me.can('torrents.create')) ...[
          TextField(controller: magnet, onSubmitted: (_) => _add(), decoration: InputDecoration(hintText: 'Magnet link beillesztése…', prefixIcon: const Icon(Icons.link), suffixIcon: IconButton(tooltip: 'Hozzáadás', onPressed: busy ? null : _add, icon: const Icon(Icons.add_circle, color: accent)))),
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: busy ? null : _pick, icon: const Icon(Icons.upload_file, size: 20), label: const Text('.torrent fájl feltöltése'))),
        ],
        if (s.torrentError != null) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(s.torrentError!, style: const TextStyle(color: Colors.redAccent))),
        const SizedBox(height: 6),
        if (items.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Column(children: [Icon(Icons.download_done_rounded, size: 48, color: Colors.white24), SizedBox(height: 10), Text('Nincs aktív letöltés.', style: TextStyle(color: Colors.white54))])),
        for (final t in items) _card(t, me.can),
      ]),
    );
  }

  Widget _card(Torrent t, bool Function(String) can) {
    final at = _step(t.status);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(18)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Text(t.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
          if (can('torrents.pause') && t.status == 'Downloading') IconButton(tooltip: 'Szünet', visualDensity: VisualDensity.compact, onPressed: busy ? null : () => _run(() => st.api.post('/api/torrents/${t.id}/pause')), icon: const Icon(Icons.pause)),
          if (can('torrents.resume') && t.status == 'Paused') IconButton(tooltip: 'Folytatás', visualDensity: VisualDensity.compact, onPressed: busy ? null : () => _run(() => st.api.post('/api/torrents/${t.id}/resume')), icon: const Icon(Icons.play_arrow)),
          if (can('torrents.delete')) IconButton(tooltip: 'Törlés', visualDensity: VisualDensity.compact, onPressed: busy ? null : () => _delete(t), icon: const Icon(Icons.delete_outline, color: Colors.redAccent)),
        ]),
        Padding(padding: const EdgeInsets.only(right: 6), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 4),
          Tag(torrentLabel(t.status), color: _tone(t.status)),
          const SizedBox(height: 6),
          Text(_doing[t.status] ?? t.status, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          if (t.status != 'Failed') Padding(padding: const EdgeInsets.only(top: 8), child: Wrap(spacing: 10, runSpacing: 2, children: [
            for (var i = 0; i < _steps.length; i++)
              Text('${i < at ? '✓' : i == at ? '●' : '○'} ${_steps[i]}', style: TextStyle(fontSize: 11, fontWeight: i == at ? FontWeight.w700 : FontWeight.w400, color: i < at ? Colors.greenAccent : i == at ? Colors.white : Colors.white30)),
          ])),
          const SizedBox(height: 10),
          LinearProgressIndicator(value: t.progress.clamp(0, 1).toDouble(), minHeight: 7, borderRadius: BorderRadius.circular(6), backgroundColor: Colors.white10),
          const SizedBox(height: 8),
          Wrap(spacing: 14, runSpacing: 4, children: [
            for (final x in ['${(t.progress * 100).round()}%', fmtBytes(t.sizeBytes), '↓ ${fmtBytes(t.downloadSpeed)}/s', '↑ ${fmtBytes(t.uploadSpeed)}/s', 'Hátra: ${fmtEta(t.etaSeconds)}', 'Arány ${t.ratio.toStringAsFixed(2)}'])
              Text(x, style: const TextStyle(color: Colors.white54, fontSize: 12)),
          ]),
          if (t.error != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(t.error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12))),
        ])),
      ]),
    );
  }
}
