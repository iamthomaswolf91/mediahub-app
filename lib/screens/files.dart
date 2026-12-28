import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api.dart';
import '../main.dart' show accent, surface;
import '../media/models.dart' show fmtBytes;
import '../media/widgets.dart' show ErrorRetry, errorText, snack;
import '../modes.dart';
import 'programs.dart';

class RemoteFile {
  final String folderId, id, name, contentType;
  final int size;
  RemoteFile(this.folderId, Map<String, dynamic> j) : id = j['id'], name = j['name'], contentType = j['contentType'], size = (j['sizeBytes'] as num).toInt();
  String get key => '$folderId/$id';
  String get base => name.split('/').last;
  /// A telefon fájlrendszere által tiltott jelek nélkül.
  String get safeName => base.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
  IconData get icon {
    final e = base.toLowerCase().split('.').last;
    if (contentType.startsWith('video/')) return Icons.movie_outlined;
    if (contentType.startsWith('audio/')) return Icons.audiotrack;
    if (contentType.startsWith('image/')) return Icons.image_outlined;
    if (const {'srt', 'sub', 'ass', 'vtt'}.contains(e)) return Icons.subtitles_outlined;
    if (const {'zip', 'rar', '7z', 'iso'}.contains(e)) return Icons.folder_zip_outlined;
    if (const {'epub', 'mobi', 'pdf', 'azw3'}.contains(e)) return Icons.menu_book;
    return Icons.insert_drive_file_outlined;
  }
}

class RemoteFolder {
  final String id, name;
  final int size;
  final List<RemoteFile> files;
  RemoteFolder(Map<String, dynamic> j)
      : id = j['id'], name = j['name'], size = (j['sizeBytes'] as num).toInt(), files = [for (final f in j['files'] as List) RemoteFile(j['id'], f)];
}

/// Android DownloadManager állapotkódok (iOS-en az AppDelegate.swift ugyanezeket adja).
class _Saved {
  final int id, status, reason, done, total;
  _Saved(Map m) : id = m['id'], status = m['status'], reason = m['reason'], done = m['done'], total = m['total'];
  bool get ok => status == 8;
  bool get failed => status == 16;
  bool get running => !ok && !failed;
  double? get progress => total > 0 ? (done / total).clamp(0, 1).toDouble() : null;
  String get label => switch (status) {
        1 => 'Sorban',
        2 => progress == null ? 'Letöltés…' : 'Letöltés: ${(progress! * 100).round()}%',
        4 => reason == 3 ? 'Wi-Fi-re vár' : reason == 2 ? 'Hálózatra vár' : 'Szünetel, magától folytatja',
        8 => 'A telefonon',
        _ => reason == 1006 ? 'Nincs elég hely a telefonon' : 'Nem sikerült, koppints az újrapróbáláshoz',
      };
}

/// Fájlok (csak admin): a szerverre torrenttel letöltött fájlok, telefonra mentés és továbbküldés.
class FilesScreen extends StatefulWidget {
  const FilesScreen({super.key});
  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _FilesScreenState extends State<FilesScreen> {
  static const _native = MethodChannel('bookshelf/files');
  late final Api api = context.read<Api>();
  List<RemoteFolder>? folders;
  Object? error;
  String q = '';
  bool mobile = false; // mobilneten is
  Map<String, int> ids = {}; // fájl → rendszerletöltés azonosítója
  Map<int, _Saved> saved = {};
  Timer? timer;

  @override
  void initState() {
    super.initState();
    _load();
    _restore();
    timer = Timer.periodic(const Duration(seconds: 2), (_) { if (saved.values.any((s) => s.running)) _status(); });
  }

  @override
  void dispose() { timer?.cancel(); super.dispose(); }

  Future<void> _load() async {
    try {
      final l = await api.get('/api/files', timeout: const Duration(seconds: 60)) as List;
      if (mounted) setState(() { folders = [for (final x in l) RemoteFolder(x)]; error = null; });
    } catch (e) {
      if (!mounted) return;
      if (folders != null) { snack(context, e); } else { setState(() => error = e); }
    }
  }

  Future<void> _restore() async {
    final p = await SharedPreferences.getInstance();
    ids = Map<String, int>.from(jsonDecode(p.getString('savedFiles') ?? '{}'));
    mobile = p.getBool('filesMobile') ?? false;
    await _status();
  }

  Future<void> _persist() async => (await SharedPreferences.getInstance()).setString('savedFiles', jsonEncode(ids));

  Future<void> _status() async {
    if (ids.isEmpty) { if (mounted) setState(() => saved = {}); return; }
    try {
      final l = await _native.invokeListMethod<Map>('status', {'ids': ids.values.toList()}) ?? [];
      if (!mounted) return;
      setState(() => saved = {for (final m in l) m['id'] as int: _Saved(m)});
    } on PlatformException catch (_) {
    } on MissingPluginException catch (_) {}
  }

  _Saved? _of(RemoteFile f) => saved[ids[f.key]];

  Future<void> _call(Future<void> Function() f) async {
    try { await f(); } on PlatformException catch (e) { if (mounted) snack(context, e.message ?? 'A művelet nem sikerült.'); } on MissingPluginException { if (mounted) snack(context, 'Ez a funkció ezen az eszközön nem érhető el.'); }
  }

  Future<void> _start(List<RemoteFile> files) => _call(() async {
        for (final f in files) {
          final old = _of(f);
          if (old != null && !old.failed) continue; // már fut vagy megvan
          if (old != null) await _native.invokeMethod('remove', {'id': old.id});
          ids[f.key] = (await _native.invokeMethod<int>('start', {'url': '${api.uri('/api/files/${f.folderId}/${f.id}')}', 'name': f.safeName, 'mime': f.contentType, 'mobile': mobile, 'headers': api.headers}))!;
        }
        await _persist();
        await _status();
      });

  Future<void> _saveAll(RemoteFolder d) async {
    final todo = d.files.where((f) => _of(f) == null || _of(f)!.failed).toList();
    if (todo.isEmpty) { snack(context, 'Minden fájl a telefonon van, vagy már töltődik.'); return; }
    final ok = await showDialog<bool>(context: context, builder: (c) => AlertDialog(
      title: const Text('Mindet a telefonra mented?'),
      content: Text('${todo.length} fájl, összesen ${fmtBytes(todo.fold<int>(0, (a, f) => a + f.size))}.'),
      actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Mégse')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Mentés'))],
    ));
    if (ok == true) await _start(todo);
  }

  Future<void> _remove(RemoteFile f) => _call(() async {
        final id = ids[f.key];
        if (id != null) await _native.invokeMethod('remove', {'id': id});
        ids.remove(f.key);
        await _persist();
        await _status();
      });

  Future<void> _act(String method, RemoteFile f) => _call(() => _native.invokeMethod(method, {'id': ids[f.key], 'mime': f.contentType}));

  Widget _file(RemoteFile f) {
    final s = _of(f);
    final dir = f.name.contains('/') ? f.name.substring(0, f.name.lastIndexOf('/')) : null;
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 16, right: 4),
      leading: Icon(f.icon, color: s?.ok ?? false ? Colors.greenAccent : Colors.white54),
      title: Text(f.base, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14)),
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text([fmtBytes(f.size), ?dir, ?s?.label].join(' · '), maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: s?.failed ?? false ? Colors.redAccent : s?.ok ?? false ? Colors.greenAccent : Colors.white54)),
        if (s != null && s.running) Padding(padding: const EdgeInsets.only(top: 6), child: LinearProgressIndicator(value: s.status == 2 ? s.progress : s.progress ?? 0, borderRadius: BorderRadius.circular(4))),
      ]),
      onTap: s == null || s.failed ? () => _start([f]) : s.ok ? () => _act('open', f) : null,
      trailing: s == null || s.failed
          ? IconButton(tooltip: 'Mentés a telefonra', onPressed: () => _start([f]), icon: const Icon(Icons.download_rounded))
          : s.running
              ? IconButton(tooltip: 'Megszakítás', onPressed: () => _remove(f), icon: const Icon(Icons.close))
              : PopupMenuButton<String>(tooltip: 'Műveletek', onSelected: (v) => v == 'remove' ? _remove(f) : _act(v, f), itemBuilder: (_) => const [
                  PopupMenuItem(value: 'open', child: Text('Megnyitás')),
                  PopupMenuItem(value: 'share', child: Text('Megosztás')),
                  PopupMenuItem(value: 'remove', child: Text('Törlés a telefonról')),
                ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final words = q.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    bool hit(String s) { final t = s.toLowerCase().replaceAll(RegExp('[._-]+'), ' '); return words.every((w) => t.contains(w) || s.toLowerCase().contains(w)); }
    final shown = (folders ?? []).where((d) => words.isEmpty || hit(d.name) || d.files.any((f) => hit(f.name))).toList();
    return DefaultTabController(length: 2, child: Scaffold(
      appBar: AppBar(
        leading: IconButton(tooltip: 'Váltás', onPressed: () => appMode.value = null, icon: const Icon(Icons.apps_rounded, color: accent)),
        title: const Text('Fájlok', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [PopupMenuButton<void>(tooltip: 'Beállítás', itemBuilder: (_) => [
          CheckedPopupMenuItem(checked: mobile, onTap: () async { setState(() => mobile = !mobile); await (await SharedPreferences.getInstance()).setBool('filesMobile', mobile); }, child: const Text('Mentés mobilneten is')),
        ])],
        bottom: const TabBar(tabs: [Tab(text: 'Letöltött fájlok'), Tab(text: 'Programok keresése')]),
      ),
      body: TabBarView(children: [error != null
          ? ErrorRetry(errorText(error!), () { setState(() => error = null); _load(); })
          : folders == null
              ? const Center(child: CircularProgressIndicator())
              : Column(children: [
                  Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 10), child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(hintText: 'Keresés a letöltött fájlok között…', prefixIcon: Icon(Icons.search)))),
                  Expanded(child: RefreshIndicator(
                    onRefresh: () async { await _load(); await _status(); },
                    child: ListView.builder(
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + MediaQuery.paddingOf(context).bottom), physics: const AlwaysScrollableScrollPhysics(),
                      itemCount: shown.isEmpty ? 1 : shown.length,
                      itemBuilder: (_, i) {
                        if (shown.isEmpty) return Padding(padding: const EdgeInsets.all(40), child: Text(q.isEmpty ? 'Még nincs letöltött fájl.' : 'Nincs találat.', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54)));
                        final d = shown[i];
                        final files = words.isEmpty || hit(d.name) ? d.files : d.files.where((f) => hit(f.name)).toList();
                        return Padding(padding: const EdgeInsets.only(bottom: 10), child: Material(
                          color: surface, borderRadius: BorderRadius.circular(18), clipBehavior: Clip.antiAlias,
                          child: d.files.length == 1 ? _file(d.files.first) : ExpansionTile(
                            key: PageStorageKey('${d.id}${words.isNotEmpty}'), shape: const Border(), initiallyExpanded: words.isNotEmpty,
                            leading: const Icon(Icons.folder_rounded, color: accent),
                            title: Text(d.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                            subtitle: Text('${d.files.length} fájl · ${fmtBytes(d.size)}', style: const TextStyle(fontSize: 12, color: Colors.white54)),
                            children: [
                              Align(alignment: Alignment.centerLeft, child: Padding(padding: const EdgeInsets.only(left: 8), child: TextButton.icon(onPressed: () => _saveAll(d), icon: const Icon(Icons.download_for_offline_outlined, size: 20), label: const Text('Mind a telefonra')))),
                              for (final f in files) _file(f),
                            ],
                          ),
                        ));
                      },
                    ),
                  )),
                ]),
        ProgramsTab(onFinished: _load),
      ]),
    ));
  }
}
