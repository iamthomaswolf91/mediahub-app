import 'package:bookshelf/api.dart';
import 'package:bookshelf/audio.dart';
import 'package:bookshelf/auth.dart';
import 'package:bookshelf/library_state.dart';
import 'package:bookshelf/models.dart';
import 'package:bookshelf/modes.dart';
import 'package:bookshelf/screens/chooser.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> show(WidgetTester t, List<String> perms, {bool offline = false}) async {
    SharedPreferences.setMockInitialValues({});
    appMode.value = null;
    final api = Api();
    final auth = AuthState(api)..me = Me('1', 'Approved', const [], perms)..offline = offline..phase = AuthPhase.ready;
    await t.pumpWidget(MultiProvider(providers: [
      ChangeNotifierProvider.value(value: auth),
      ChangeNotifierProvider(create: (_) => AudioState(LibraryState(api))),
    ], child: const MaterialApp(home: ModeChooser())));
    await t.pump();
  }

  testWidgets('jogosultsággal mindhárom rész választható', (t) async {
    await show(t, ['library.read', 'home.access']);
    for (final (label, mode) in [('Könyvek', AppMode.books), ('Médiaközpont', AppMode.media), ('Okosotthon', AppMode.home)]) {
      await t.tap(find.text(label));
      expect(appMode.value, mode);
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('a Fájlok csak adminnak látszik', (t) async {
    await show(t, ['library.read', 'home.access', 'torrents.read']);
    expect(find.text('Fájlok'), findsNothing);
    await t.pumpWidget(const SizedBox());
    await show(t, ['library.read', 'system.configure']);
    await t.ensureVisible(find.text('Fájlok'));
    await t.tap(find.text('Fájlok'));
    expect(appMode.value, AppMode.files);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('jog nélkül az Okosotthon zárolt, offline csak a Könyvek nyílik', (t) async {
    await show(t, ['library.read']);
    await t.tap(find.text('Okosotthon'));
    expect(appMode.value, isNull);
    await t.pumpWidget(const SizedBox());
    await show(t, ['library.read', 'home.access'], offline: true);
    await t.tap(find.text('Médiaközpont'));
    expect(appMode.value, isNull);
    await t.tap(find.text('Könyvek'));
    expect(appMode.value, AppMode.books);
    await t.pumpWidget(const SizedBox());
  });
}
