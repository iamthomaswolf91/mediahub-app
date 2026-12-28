import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_epub_viewer/flutter_epub_viewer.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../continue.dart';
import '../main.dart' show accent, surface;

/// Olvasási téma.
enum ReaderTheme {
  dark('Sötét', Color(0xFF0E0E12), Color(0xFFE8E6E3)),
  sepia('Szépia', Color(0xFFF4ECD8), Color(0xFF3B2F22)),
  light('Világos', Color(0xFFFFFFFF), Color(0xFF1A1A1A));

  final String label;
  final Color bg, fg;
  const ReaderTheme(this.label, this.bg, this.fg);
  String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
  /// A könyv saját CSS-e (fix szín/háttér, rögzített szélesség, pre) felülírva: mindig olvasható szín és a képernyőhöz igazodó tördelés.
  EpubTheme get epub => EpubTheme.custom(backgroundDecoration: BoxDecoration(color: bg), foregroundColor: fg, customCss: {
        // A html/body méretét és oszlopait az epub.js állítja (lapozás) – ott csak szín, különben a lapok szétcsúsznak.
        'html, body': {'background': '${_hex(bg)} !important', 'color': '${_hex(fg)} !important'},
        'body': {'overflow-wrap': 'break-word', 'hyphens': 'auto', 'line-height': '1.5'},
        'body *': {'color': 'inherit !important', 'background': 'none !important', 'max-width': '100% !important', 'box-sizing': 'border-box'},
        'a, a *': {'color': '${_hex(Color.lerp(fg, const Color(0xFFE5A00D), .6)!)} !important'},
        'img, svg, image, video': {'max-width': '100% !important', 'max-height': '90% !important', 'height': 'auto !important', 'width': 'auto !important'},
        'pre, code': {'white-space': 'pre-wrap !important', 'word-break': 'break-word'},
        'table': {'width': '100% !important', 'table-layout': 'auto !important'},
      });
}

/// Beépített EPUB olvasó: a telefonra mentett fájlból, hálózat nélkül. Megjegyzi a pozíciót, betűméretet és témát.
class ReaderScreen extends StatefulWidget {
  final File file;
  final String title;
  const ReaderScreen({super.key, required this.file, required this.title});
  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  final ctl = EpubController();
  late final String _key = 'pos:${widget.file.path.split(Platform.pathSeparator).last}';
  SharedPreferences? prefs;
  String? initialCfi;
  double fontSize = 17;
  ReaderTheme theme = ReaderTheme.dark;
  List<EpubChapter> chapters = [];
  double progress = 0;
  bool chrome = true, loading = true, ready = false, scroll = false;
  String? cfi; // az aktuális oldal eleje
  List<Map<String, dynamic>> marks = [], highlights = []; // könyvjelzők / kiemelések: {cfi, text, p}
  EpubTextSelection? sel;
  double? _downX, _downY;
  String? error;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) => !mounted ? null : setState(() {
          prefs = p;
          scroll = p.getBool('reader.scroll') ?? false;
          List<Map<String, dynamic>> list(String k) { try { return (jsonDecode(p.getString(k) ?? '[]') as List).cast<Map<String, dynamic>>(); } catch (_) { return []; } }
          marks = list('bm:$_key');
          highlights = list('hl:$_key');
          final locs = p.getString('$_key:locs');
          if (locs != null) { try { pages = (jsonDecode(locs) as List).length; } catch (_) {} }
          initialCfi = p.getString(_key);
          fontSize = p.getDouble('reader.font') ?? 17;
          theme = ReaderTheme.values.firstWhere((t) => t.name == p.getString('reader.theme'), orElse: () => ReaderTheme.dark);
          ready = true;
        }));
  }

  void _setFont(double v) {
    setState(() => fontSize = v.clamp(12, 30));
    ctl.setFontSize(fontSize: fontSize);
    prefs?.setDouble('reader.font', fontSize);
  }

  void _saveNotes() { prefs?.setString('bm:$_key', jsonEncode(marks)); prefs?.setString('hl:$_key', jsonEncode(highlights)); }
  static const _hlColor = Color(0xFFFFD54F);

  bool get _marked => cfi != null && marks.any((m) => m['cfi'] == cfi);
  void _toggleMark() {
    if (cfi == null) return;
    setState(() {
      if (_marked) { marks.removeWhere((m) => m['cfi'] == cfi); } else {
        marks.add({'cfi': cfi, 'p': progress, 'text': '${(progress * 100).round()}% · ${DateTime.now().toString().substring(0, 16)}'});
        marks.sort((a, b) => (a['p'] as num).compareTo(b['p'] as num));
      }
    });
    _saveNotes();
  }

  void _highlight() {
    final x = sel;
    if (x == null) return;
    ctl.addHighlight(cfi: x.selectionCfi, color: _hlColor, opacity: .4);
    ctl.clearSelection();
    setState(() { highlights.add({'cfi': x.selectionCfi, 'text': x.selectedText.trim(), 'p': progress}); sel = null; });
    _saveNotes();
  }

  void _notes() => showModalBottomSheet(
        context: context, backgroundColor: surface, showDragHandle: true, isScrollControlled: true,
        builder: (ctx) => DefaultTabController(
          length: 2,
          child: StatefulBuilder(builder: (ctx, set) => SizedBox(
                height: MediaQuery.sizeOf(ctx).height * .7,
                child: Column(children: [
                  const TabBar(indicatorColor: accent, labelColor: accent, tabs: [Tab(text: 'Könyvjelzők'), Tab(text: 'Kiemelések')]),
                  Expanded(child: TabBarView(children: [
                    for (final (list, hl) in [(marks, false), (highlights, true)])
                      list.isEmpty
                          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(hl ? 'Jelölj ki szöveget, majd „Kiemelés”.' : 'A felső sáv könyvjelző gombjával jelölhetsz meg oldalt.', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54))))
                          : ListView.builder(
                              itemCount: list.length,
                              itemBuilder: (_, i) {
                                final m = list[i];
                                return ListTile(
                                  leading: Icon(hl ? Icons.format_quote_rounded : Icons.bookmark_rounded, color: hl ? _hlColor : accent),
                                  title: Text(m['text'] ?? '', maxLines: hl ? 3 : 1, overflow: TextOverflow.ellipsis),
                                  subtitle: hl ? Text('${((m['p'] as num? ?? 0) * 100).round()}%') : null,
                                  trailing: IconButton(icon: const Icon(Icons.delete_outline, color: Colors.white38), onPressed: () {
                                    if (hl) ctl.removeHighlight(cfi: m['cfi']);
                                    setState(() => list.removeAt(i));
                                    set(() {});
                                    _saveNotes();
                                  }),
                                  onTap: () { Navigator.pop(ctx); ctl.display(cfi: m['cfi']); },
                                );
                              },
                            ),
                  ])),
                ]),
              )),
        ),
      );

  void _setScroll(bool v) {
    setState(() => scroll = v);
    ctl.setFlow(flow: v ? EpubFlow.scrolled : EpubFlow.paginated);
    prefs?.setBool('reader.scroll', v);
  }

  void _setTheme(ReaderTheme t) {
    setState(() => theme = t);
    ctl.updateTheme(theme: t.epub);
    prefs?.setString('reader.theme', t.name);
  }

  void _settings() => showModalBottomSheet(
        context: context,
        backgroundColor: surface,
        showDragHandle: true,
        builder: (ctx) => StatefulBuilder(builder: (ctx, set) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Betűméret', style: TextStyle(fontWeight: FontWeight.w700)),
                  Row(children: [
                    IconButton(onPressed: () { _setFont(fontSize - 1); set(() {}); }, icon: const Icon(Icons.text_decrease)),
                    Expanded(child: Slider(value: fontSize, min: 12, max: 30, divisions: 18, activeColor: accent, label: fontSize.round().toString(),
                        onChanged: (v) { _setFont(v); set(() {}); })),
                    IconButton(onPressed: () { _setFont(fontSize + 1); set(() {}); }, icon: const Icon(Icons.text_increase)),
                  ]),
                  const SizedBox(height: 8),
                  const Text('Téma', style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  Row(children: [
                    for (final t in ReaderTheme.values)
                      Expanded(child: GestureDetector(
                        onTap: () { _setTheme(t); set(() {}); },
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          height: 56,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: t.bg, borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: theme == t ? accent : Colors.white24, width: theme == t ? 2.5 : 1)),
                          child: Text('Aa  ${t.label}', style: TextStyle(color: t.fg, fontWeight: FontWeight.w700)),
                        ),
                      )),
                  ]),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero, activeThumbColor: accent,
                    title: const Text('Görgetős mód', style: TextStyle(fontWeight: FontWeight.w700)),
                    subtitle: const Text('Lapozás helyett folyamatos görgetés – rosszul tördelt könyvekhez', style: TextStyle(fontSize: 12)),
                    value: scroll, onChanged: (v) { _setScroll(v); set(() {}); },
                  ),
                ]),
              ),
            )),
      );

  void _toc() => showModalBottomSheet(
        context: context,
        backgroundColor: surface,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) {
          final flat = <(EpubChapter, int)>[];
          void walk(List<EpubChapter> l, int d) { for (final c in l) { flat.add((c, d)); walk(c.subitems, d + 1); } }
          walk(chapters, 0);
          return SizedBox(
            height: MediaQuery.sizeOf(ctx).height * .7,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text('Tartalom', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
              Expanded(
                child: flat.isEmpty
                    ? const Center(child: Text('Nincs tartalomjegyzék.', style: TextStyle(color: Colors.white54)))
                    : ListView.builder(
                        itemCount: flat.length,
                        itemBuilder: (_, i) => ListTile(
                          contentPadding: EdgeInsets.only(left: 20.0 + flat[i].$2 * 16, right: 20),
                          title: Text(flat[i].$1.title.trim(), maxLines: 2, overflow: TextOverflow.ellipsis),
                          onTap: () { Navigator.pop(ctx); ctl.display(cfi: flat[i].$1.href); },
                        ),
                      ),
              ),
            ]),
          );
        },
      );

  int pages = 0; // epub.js „location” ≈ 1600 karakter ≈ egy képernyőoldal; ebből becsült oldalszám
  void _countPages(String l) { try { final n = (jsonDecode(l) as List).length; if (mounted) setState(() => pages = n); } catch (_) {} }
  String get _pageLabel => pages > 0
      ? '${(progress * pages).floor().clamp(0, pages - 1) + 1}. / $pages oldal · ${(progress * 100).round()}%'
      : '${(progress * 100).round()}%';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: theme.bg,
      body: Stack(children: [
        if (ready)
          SafeArea(
            child: EpubViewer(
              epubController: ctl,
              epubSource: EpubSource.fromFile(widget.file),
              initialCfi: initialCfi,
              // Egy oldal (nincs kétoldalas nézet), natív, csúszó lapozás.
              displaySettings: EpubDisplaySettings(fontSize: fontSize.round(), flow: scroll ? EpubFlow.scrolled : EpubFlow.paginated, spread: EpubSpread.none, snap: !scroll, useSnapAnimationAndroid: true, theme: theme.epub),
              initialLocations: prefs?.getString('$_key:locs'),
              onLocationsGenerated: (l) { prefs?.setString('$_key:locs', l); _countPages(l); },
              onChaptersLoaded: (c) { if (mounted) setState(() => chapters = c); },
              onEpubLoaded: () {
                if (!mounted) return;
                setState(() => loading = false);
                for (final h in highlights) { ctl.addHighlight(cfi: h['cfi'], color: _hlColor, opacity: .4); }
              },
              onTextSelected: (x) { if (mounted && x.selectedText.trim().isNotEmpty) setState(() => sel = x); },
              onDeselection: () { if (mounted && sel != null) setState(() => sel = null); },
              onLoadError: (e) { if (mounted) setState(() { loading = false; error = 'A könyv nem nyitható meg: ${e.message}'; }); },
              onRelocated: (loc) {
                if (mounted) setState(() { progress = loc.progress; cfi = loc.startCfi; });
                LastActivity.save(LastActivity(kind: 'book', id: widget.file.path, title: widget.title, progress: loc.progress));
                prefs?.setString(_key, loc.startCfi);
                prefs?.setDouble('$_key:p', loc.progress);
              },
              // Bal szél = előző, jobb szél = következő oldal, közép = menü.
              // Csak valódi koppintás (nem húzás) lapoz – különben a swipe mellé még egy lapozás jönne.
              onTouchDown: (x, y) { _downX = x; _downY = y; },
              onTouchUp: (x, y) {
                if (_downX != null && ((x - _downX!).abs() > .04 || (y - _downY!).abs() > .04)) return;
                if (!scroll && x < .25) { ctl.prev(); } else if (!scroll && x > .75) { ctl.next(); } else { setState(() => chrome = !chrome); }
              },
            ),
          ),
        if (loading && error == null) Center(child: CircularProgressIndicator(color: theme.fg.withValues(alpha: .6))),
        if (error != null) Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(error!, textAlign: TextAlign.center, style: TextStyle(color: theme.fg)))),
        // Kijelölés után: kiemelés gomb.
        if (sel != null)
          Positioned(right: 16, bottom: 90 + MediaQuery.paddingOf(context).bottom,
              child: FloatingActionButton.extended(backgroundColor: _hlColor, foregroundColor: Colors.black, onPressed: _highlight,
                  icon: const Icon(Icons.border_color_rounded), label: const Text('Kiemelés', style: TextStyle(fontWeight: FontWeight.w700)))),
        // Mindig látható oldalszám alul (a menü rejtett állapotában is).
        if (!chrome && !loading && error == null)
          Positioned(left: 0, right: 0, bottom: 4 + MediaQuery.paddingOf(context).bottom,
              child: IgnorePointer(child: Text(_pageLabel, textAlign: TextAlign.center, style: TextStyle(color: theme.fg.withValues(alpha: .45), fontSize: 11)))),
        // Felső és alsó sáv (középre koppintva elrejthető).
        AnimatedPositioned(
          duration: const Duration(milliseconds: 200),
          top: chrome ? 0 : -120, left: 0, right: 0,
          child: Container(
            padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
            color: theme.bg.withValues(alpha: .96),
            child: Row(children: [
              IconButton(onPressed: () => Navigator.pop(context), icon: Icon(Icons.arrow_back, color: theme.fg)),
              Expanded(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: theme.fg, fontWeight: FontWeight.w700))),
              IconButton(tooltip: 'Könyvjelző', onPressed: _toggleMark, icon: Icon(_marked ? Icons.bookmark_rounded : Icons.bookmark_border_rounded, color: _marked ? accent : theme.fg)),
              IconButton(tooltip: 'Jegyzetek', onPressed: _notes, icon: Icon(Icons.collections_bookmark_outlined, color: theme.fg)),
              IconButton(onPressed: _toc, icon: Icon(Icons.toc, color: theme.fg)),
              IconButton(onPressed: _settings, icon: Icon(Icons.text_fields, color: theme.fg)),
            ]),
          ),
        ),
        AnimatedPositioned(
          duration: const Duration(milliseconds: 200),
          bottom: chrome ? 0 : -100, left: 0, right: 0,
          child: Container(
            padding: EdgeInsets.fromLTRB(8, 4, 8, 8 + MediaQuery.paddingOf(context).bottom),
            color: theme.bg.withValues(alpha: .96),
            child: Row(children: [
              IconButton(onPressed: ctl.prev, icon: Icon(Icons.chevron_left, color: theme.fg)),
              Expanded(child: Column(mainAxisSize: MainAxisSize.min, children: [
                LinearProgressIndicator(value: progress, color: accent, backgroundColor: theme.fg.withValues(alpha: .15), minHeight: 3, borderRadius: BorderRadius.circular(2)),
                const SizedBox(height: 4),
                Text(_pageLabel, style: TextStyle(color: theme.fg.withValues(alpha: .7), fontSize: 12)),
              ])),
              IconButton(onPressed: ctl.next, icon: Icon(Icons.chevron_right, color: theme.fg)),
            ]),
          ),
        ),
      ]),
    );
  }
}
