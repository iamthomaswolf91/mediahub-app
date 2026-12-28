import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../catalog.dart';
import '../models.dart';
import '../settings.dart';
import 'hungarian.dart';
import 'widgets.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  Timer? _debounce;
  String q = '';
  Future<List<Book>>? results;
  bool hungarian = false; // false = katalógus, true = magyar tracker-kínálat

  void _changed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () {
      final t = v.trim();
      setState(() { q = t; results = t.length < 2 ? null : context.read<Catalog>().search(t, context.read<Settings>().lang); });
    });
  }

  @override
  void dispose() { _debounce?.cancel(); super.dispose(); }

  @override
  Widget build(BuildContext context) => SafeArea(
        bottom: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.fromLTRB(20, 16, 20, 12), child: Text('Keresés', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800))),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: TextField(onChanged: _changed, textInputAction: TextInputAction.search,
                decoration: const InputDecoration(hintText: 'Cím, szerző vagy ISBN…', prefixIcon: Icon(Icons.search))),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, icon: Icon(Icons.public), label: Text('Katalógus')),
                ButtonSegment(value: true, icon: Icon(Icons.flag_rounded), label: Text('Magyar kínálat')),
              ],
              selected: {hungarian},
              onSelectionChanged: (s) => setState(() => hungarian = s.first),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: hungarian
                ? HungarianList(key: ValueKey('hu:$q'), query: q)
                : results == null
                ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(Icons.menu_book_rounded, size: 64, color: Colors.white12),
                    SizedBox(height: 12),
                    Text('Milyen könyvet keresel?', style: TextStyle(color: Colors.white38)),
                  ]))
                : FutureBuilder<List<Book>>(
                    key: ValueKey(q),
                    future: results,
                    builder: (_, s) {
                      if (s.hasError) return const Center(child: Text('A keresés nem sikerült.'));
                      if (!s.hasData) return const Center(child: CircularProgressIndicator());
                      if (s.data!.isEmpty) return const Center(child: Text('Nincs találat.', style: TextStyle(color: Colors.white54)));
                      return BookGrid(s.data!);
                    },
                  ),
          ),
        ]),
      );
}
