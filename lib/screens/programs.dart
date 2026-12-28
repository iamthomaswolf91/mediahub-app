import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../main.dart' show accent, surface;
import '../media/models.dart' show fmtBytes;
import '../media/widgets.dart' show ErrorRetry, errorText, snack;

/// Programok keresése a torrent oldalakon és letöltésük a szerverre (csak admin); a kész letöltés a Fájlok között jelenik meg.
class ProgramsTab extends StatefulWidget {
  final VoidCallback onFinished;
  const ProgramsTab({super.key, required this.onFinished});
  @override
  State<ProgramsTab> createState() => _ProgramsTabState();
}

class _ProgramsTabState extends State<ProgramsTab> with AutomaticKeepAliveClientMixin {
  late final Api api = context.read<Api>();
  final input = TextEditingController();
  List<Map<String, dynamic>>? results;
  Object? error;
  bool loading = false;
  String q = '', platform = '';
  int run = 0;
  final Set<String> sending = {};
  final Map<String, String> jobs = {}; // találat → letöltés azonosítója
  final Map<String, Map<String, dynamic>> state = {}; // letöltés → állapot
  Timer? timer;

  @override
  bool get wantKeepAlive => true;
  @override
  void dispose() { timer?.cancel(); input.dispose(); super.dispose(); }

  Future<void> _search(String text) async {
    text = text.trim();
    if (text.length < 2) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final r = ++run;
    setState(() { q = text; loading = true; error = null; platform = ''; });
    try {
      final l = await api.get('/api/files/software?q=${Uri.encodeQueryComponent(text)}', timeout: const Duration(seconds: 90)) as List;
      if (mounted && r == run) setState(() { results = l.cast<Map<String, dynamic>>(); loading = false; });
    } catch (e) {
      if (mounted && r == run) setState(() { error = e; loading = false; });
    }
  }

  static bool _done(Map? t) => t != null && ((t['progress'] as num) >= 1 || t['status'] == 'Failed');

  Future<void> _grab(Map<String, dynamic> p) async {
    final id = p['resultId'] as String;
    setState(() => sending.add(id));
    try {
      final j = await api.post('/api/files/software/grab', {'resultId': id});
      jobs[id] = j['id'];
      timer ??= Timer.periodic(const Duration(seconds: 3), (_) => _poll());
      if (mounted) snack(context, 'A letöltés elindult a szerveren.');
    } catch (e) {
      if (mounted) snack(context, e);
    }
    if (mounted) setState(() => sending.remove(id));
  }

  Future<void> _poll() async {
    try {
      final l = await api.get('/api/torrents') as List;
      if (!mounted) return;
      var finished = false;
      setState(() {
        for (final t in l.cast<Map<String, dynamic>>()) {
          if (!jobs.containsValue(t['id'])) continue;
          if (_done(t) && !_done(state[t['id']])) finished = true;
          state[t['id']] = t;
        }
      });
      if (finished) widget.onFinished();
      if (jobs.values.every((j) => _done(state[j]))) { timer?.cancel(); timer = null; }
    } catch (_) {} // a következő körben újra
  }

  Widget _row(Map<String, dynamic> p) {
    final id = p['resultId'] as String;
    final t = state[jobs[id]];
    return Padding(padding: const EdgeInsets.only(bottom: 10), child: Material(color: surface, borderRadius: BorderRadius.circular(18), child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(p['title'], maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text([?p['platform'], p['indexer'], fmtBytes((p['sizeBytes'] as num).toInt()), '▲ ${p['seeders']}'].join(' · '), style: const TextStyle(fontSize: 12, color: Colors.white54)),
        ])),
        const SizedBox(width: 8),
        if (sending.contains(id)) const Padding(padding: EdgeInsets.all(12), child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2)))
        else if (jobs.containsKey(id)) Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(
          t == null ? 'Beküldve' : t['status'] == 'Failed' ? 'Hiba' : _done(t) ? 'Kész' : '${((t['progress'] as num) * 100).round()}%',
          style: TextStyle(fontWeight: FontWeight.w700, color: t?['status'] == 'Failed' ? Colors.redAccent : accent)))
        else IconButton(tooltip: 'Letöltés a szerverre', onPressed: () => _grab(p), icon: const Icon(Icons.download_rounded)),
      ]),
    )));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final all = results ?? [];
    final platforms = {for (final p in all) if (p['platform'] != null) p['platform'] as String}.toList()..sort();
    final shown = all.where((p) => platform.isEmpty || p['platform'] == platform).toList();
    return ListView(padding: EdgeInsets.fromLTRB(16, 12, 16, 24 + MediaQuery.paddingOf(context).bottom), children: [
      TextField(controller: input, textInputAction: TextInputAction.search, onSubmitted: _search,
          decoration: InputDecoration(hintText: 'Program neve…', prefixIcon: const Icon(Icons.search), suffixIcon: IconButton(tooltip: 'Keresés', onPressed: () => _search(input.text), icon: const Icon(Icons.arrow_forward_rounded)))),
      const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Text('A torrentről letöltött programok kártevőt tartalmazhatnak: futtatás előtt ellenőrizd őket víruskeresővel.', style: TextStyle(fontSize: 12, color: Colors.white54))),
      if (loading) const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
      else if (error != null) ErrorRetry(errorText(error!), () => _search(q))
      else if (results != null) ...[
        if (platforms.length > 1) Padding(padding: const EdgeInsets.only(bottom: 10), child: Wrap(spacing: 8, children: [
          for (final p in ['', ...platforms]) ChoiceChip(label: Text(p.isEmpty ? 'Mind' : p), selected: platform == p, onSelected: (_) => setState(() => platform = p)),
        ])),
        if (shown.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Text('Nincs találat.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white54))),
        for (final p in shown) _row(p),
      ],
    ]);
  }
}
