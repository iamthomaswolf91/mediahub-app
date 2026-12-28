import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'config.dart';
import 'models.dart';
import 'screens/home_assistant.dart' show HomeAssistantScreen;

enum AuthPhase { loading, signedOut, ready }

class AuthState extends ChangeNotifier {
  final Api api;
  AuthState(this.api) { api.onUnauthorized = () { if (phase == AuthPhase.ready) { me = null; phase = AuthPhase.signedOut; notifyListeners(); } }; }
  AuthPhase phase = AuthPhase.loading;
  Me? me;
  String? error;

  static String _b64(List<int> b) => base64Url.encode(b).replaceAll('=', '');

  Future<void> init() async {
    try { await api.load().timeout(const Duration(seconds: 5)); } catch (_) { api.token = null; }
    if (api.token == null) { phase = AuthPhase.signedOut; notifyListeners(); return; }
    await refreshMe();
  }

  /// Offline: a szerver nem érhető el, a legutóbbi profil alapján megy tovább az app (katalógus és letöltött könyvek).
  bool offline = false;

  Future<void> refreshMe() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final j = await api.get('/api/auth/me').timeout(const Duration(seconds: 12));
      me = Me.fromJson(j);
      offline = false;
      phase = AuthPhase.ready;
      await prefs.setString('me', jsonEncode(j));
    } on ApiException catch (e) {
      if (e.status == 401) { await api.saveToken(null); await prefs.remove('me'); phase = AuthPhase.signedOut; } else { _offline(prefs, e.message); }
    } catch (_) {
      _offline(prefs, 'A szerver nem érhető el.');
    }
    notifyListeners();
  }

  void _offline(SharedPreferences prefs, String msg) {
    final cached = prefs.getString('me');
    if (cached != null) {
      me = Me.fromJson(jsonDecode(cached));
      offline = true;
      phase = AuthPhase.ready;
    } else {
      error = msg;
      phase = AuthPhase.signedOut;
    }
  }

  /// Google belépés a rendszerböngészőben + PKCE; a custom-scheme átirányítás csak rövid életű, egyszer használható kódot visz.
  Future<void> login() async {
    error = null;
    final rnd = Random.secure();
    final verifier = _b64(List<int>.generate(32, (_) => rnd.nextInt(256)));
    final challenge = _b64(sha256.convert(ascii.encode(verifier)).bytes);
    final state = _b64(List<int>.generate(12, (_) => rnd.nextInt(256)));
    try {
      final result = await FlutterWebAuth2.authenticate(
        url: '$apiBase/api/auth/mobile/login?challenge=$challenge&state=$state&app=$callbackScheme',
        callbackUrlScheme: callbackScheme,
      );
      final uri = Uri.parse(result);
      if (uri.queryParameters['state'] != state) throw ApiException(400, 'Érvénytelen válasz (state).');
      final r = await api.post('/api/auth/mobile/token', {'code': uri.queryParameters['code'], 'verifier': verifier, 'deviceName': Platform.operatingSystem});
      await api.saveToken(r['token']);
      await refreshMe();
    } catch (e) {
      error = e is ApiException ? e.message : 'A belépés megszakadt.';
      phase = AuthPhase.signedOut;
      notifyListeners();
    }
  }

  Future<void> logout() async {
    try { await api.post('/api/auth/mobile/logout'); } catch (_) {}
    await api.saveToken(null);
    (await SharedPreferences.getInstance()).remove('me');
    await HomeAssistantScreen.clearSession();
    me = null;
    phase = AuthPhase.signedOut;
    notifyListeners();
  }
}
