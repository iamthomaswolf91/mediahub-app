import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Olvasási nyelv: a magyar az elsődleges, az angol a második; más nyelvek nem jelennek meg.
enum ReadLang {
  huEn('Magyar és angol', 'Magyar elsőként, angol másodikként', ['hun', 'eng']),
  hu('Csak magyar', 'Kizárólag magyar kiadások', ['hun']),
  en('Csak angol', 'Kizárólag angol kiadások', ['eng']);

  final String title, subtitle;
  final List<String> codes;
  const ReadLang(this.title, this.subtitle, this.codes);

  /// Open Library keresőfeltétel.
  String get query => codes.length == 1 ? 'language:${codes.first}' : 'language:(${codes.join(' OR ')})';
}

class Settings extends ChangeNotifier {
  ReadLang lang = ReadLang.huEn;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    lang = ReadLang.values.firstWhere((e) => e.name == p.getString('lang'), orElse: () => ReadLang.huEn);
    notifyListeners();
  }

  Future<void> setLang(ReadLang l) async {
    if (l == lang) return;
    lang = l;
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('lang', l.name);
  }
}
