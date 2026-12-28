import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../api.dart';
import '../auth.dart';
import '../main.dart' show surface;
import 'state.dart';
import 'widgets.dart';

const _langs = {'HU': 'Magyar', 'EN': 'Angol', 'DE': 'Német', 'FR': 'Francia', 'ES': 'Spanyol', 'IT': 'Olasz', 'JA': 'Japán', 'RU': 'Orosz'};

/// Médiabeállítások: nyelvek, streaming előfizetések, IMDb export – ugyanaz, mint a webes Profil oldalon.
class MediaProfileScreen extends StatefulWidget {
  const MediaProfileScreen({super.key});
  @override
  State<MediaProfileScreen> createState() => _MediaProfileScreenState();
}

class _MediaProfileScreenState extends State<MediaProfileScreen> {
  late final MediaState st = context.read<MediaState>();
  late final Api api = context.read<Api>();
  String? audio, sub;
  final ids = <int>{};
  bool filled = false;
  String q = '';
  bool busy = false;
  (int, int)? imdb;

  @override
  void initState() { super.initState(); _imdb(); if (!st.prefsOk) st.loadPrefs(); }

  Future<void> _imdb() async {
    try { final r = await api.get('/api/profile/imdb'); if (mounted) setState(() => imdb = (r['count'], r['rated'])); } catch (_) {}
  }

  Future<void> _run(Future<void> Function() f, String done) async {
    setState(() => busy = true);
    try { await f(); if (mounted) snack(context, done); } catch (e) { if (mounted) snack(context, e); }
    if (mounted) setState(() => busy = false);
  }

  Future<void> _upload() async {
    final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['csv']);
    final f = files.firstOrNull;
    if (f?.path == null || !mounted) return;
    await _run(() async { await api.upload('/api/profile/imdb', 'file', f!.name, await File(f.path!).readAsBytes()); await _imdb(); }, 'Az IMDb lista feltöltve.');
  }

  Widget _box(String title, String hint, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: 14), padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          Padding(padding: const EdgeInsets.only(top: 2, bottom: 10), child: Text(hint, style: const TextStyle(color: Colors.white54, fontSize: 13))),
          ...children,
        ]),
      );

  Widget _lang(String label, String? value, ValueChanged<String?> on) => Row(children: [
        Expanded(child: Text(label)),
        DropdownButton<String?>(value: value, underline: const SizedBox.shrink(), onChanged: on, items: [
          const DropdownMenuItem(value: null, child: Text('Nincs')),
          for (final e in _langs.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
          if (value != null && !_langs.containsKey(value)) DropdownMenuItem(value: value, child: Text(value)),
        ]),
      ]);

  @override
  Widget build(BuildContext context) {
    final providers = context.watch<MediaState>().providers;
    if (!filled && st.prefsOk) { filled = true; audio = st.audioLanguage; sub = st.subtitleLanguage; ids.addAll(st.providerIds); }
    final shown = providers.where((p) => ids.contains(p.id) || p.name.toLowerCase().contains(q.toLowerCase())).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Médiabeállítások')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        _box('Alapértelmezett nyelv', 'Letöltésnél előre sorolja a megfelelő kiadásokat.', [
          _lang('Hang', audio, (v) => setState(() => audio = v)),
          _lang('Felirat', sub, (v) => setState(() => sub = v)),
        ]),
        if (providers.isNotEmpty)
          _box('Előfizetéseim', 'Csak jelölés, fiókadatot nem tárol. A Felfedezés ezekhez gyűjti a címeket.', [
            TextField(decoration: const InputDecoration(hintText: 'Keresés (pl. HBO, Disney)…', prefixIcon: Icon(Icons.search), fillColor: Colors.white10), onChanged: (v) => setState(() => q = v)),
            const SizedBox(height: 10),
            ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260), child: SingleChildScrollView(child: Wrap(spacing: 8, runSpacing: 2, children: [
              for (final p in shown) FilterChip(label: Text(p.name), selected: ids.contains(p.id), onSelected: (v) => setState(() => v ? ids.add(p.id) : ids.remove(p.id))),
            ]))),
          ]),
        FilledButton(onPressed: busy || !filled ? null : () => _run(() => st.savePrefs(audio, sub, ids.toList()), 'Mentve.'), child: const Text('Mentés')),
        const SizedBox(height: 18),
        _box('IMDb értékeléseim', 'Az IMDb „Export” CSV-je (ratings vagy watchlist). Az ajánlások a Felfedezés Ajánlott nézetében jelennek meg.', [
          if ((imdb?.$1 ?? 0) > 0) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Feltöltve: ${imdb!.$1} cím, ebből ${imdb!.$2} értékelt.')),
          Wrap(spacing: 10, children: [
            FilledButton.tonalIcon(onPressed: busy ? null : _upload, icon: const Icon(Icons.upload_file, size: 18), label: const Text('CSV feltöltése')),
            if ((imdb?.$1 ?? 0) > 0) TextButton(onPressed: busy ? null : () => _run(() async { await api.delete('/api/profile/imdb'); await _imdb(); }, 'Törölve.'), child: const Text('Törlés', style: TextStyle(color: Colors.redAccent))),
          ]),
        ]),
        TextButton.icon(onPressed: () => context.read<AuthState>().logout(), icon: const Icon(Icons.logout), label: const Text('Kijelentkezés')),
      ]),
    );
  }
}
