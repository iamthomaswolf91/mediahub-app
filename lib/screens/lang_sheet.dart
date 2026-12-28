import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../main.dart' show accent, surface;
import '../settings.dart';

/// Kis nyelvjelvény (HU / EN).
class LangBadge extends StatelessWidget {
  final String code; // 'hun' | 'eng' | 'HU' | 'EN'
  final bool large;
  const LangBadge(this.code, {super.key, this.large = false});
  @override
  Widget build(BuildContext context) {
    final hu = code.toLowerCase().startsWith('hu');
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 8 : 5, vertical: large ? 3 : 1),
      decoration: BoxDecoration(
        color: hu ? const Color(0xFF2E7D4F) : const Color(0xFF2B4C8C),
        borderRadius: BorderRadius.circular(5),
        boxShadow: const [BoxShadow(color: Colors.black45, blurRadius: 4)],
      ),
      child: Text(hu ? 'HU' : 'EN', style: TextStyle(fontSize: large ? 12 : 9.5, fontWeight: FontWeight.w900, letterSpacing: .5, color: Colors.white)),
    );
  }
}

/// Olvasási nyelv kiválasztása (alsó lap).
void showLangSheet(BuildContext context) => showModalBottomSheet(
      context: context,
      backgroundColor: surface,
      showDragHandle: true,
      builder: (ctx) {
        final s = ctx.watch<Settings>();
        return SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 4), child: Text('Olvasási nyelv', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800))),
            const Padding(padding: EdgeInsets.fromLTRB(20, 0, 20, 8), child: Text('A könyvek és letöltési források ezekre szűrődnek.', style: TextStyle(color: Colors.white54))),
            RadioGroup<ReadLang>(
              groupValue: s.lang,
              onChanged: (v) { if (v != null) { s.setLang(v); Navigator.pop(ctx); } },
              child: Column(children: [
                for (final l in ReadLang.values)
                  RadioListTile<ReadLang>(
                    value: l,
                    activeColor: accent,
                    title: Text(l.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(l.subtitle),
                    secondary: Row(mainAxisSize: MainAxisSize.min, children: [for (final c in l.codes) Padding(padding: const EdgeInsets.only(left: 4), child: LangBadge(c, large: true))]),
                  ),
              ]),
            ),
            const SizedBox(height: 8),
          ]),
        );
      },
    );

/// Kerek gomb a fejlécbe: mutatja az aktuális nyelvet, koppintásra választó.
class LangButton extends StatelessWidget {
  const LangButton({super.key});
  @override
  Widget build(BuildContext context) {
    final l = context.watch<Settings>().lang;
    return Material(
      color: Colors.black38,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: () => showLangSheet(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.translate, size: 16),
            const SizedBox(width: 6),
            for (final c in l.codes) Padding(padding: const EdgeInsets.only(right: 3), child: LangBadge(c)),
          ]),
        ),
      ),
    );
  }
}
