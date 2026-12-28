import 'dart:io' as io;
import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api.dart';
import '../main.dart' show accent, bg;
import '../modes.dart';

/// Home Assistant beágyazva. A szerver kapuja csak webes sütit fogad, ezért az eszköztokenből
/// 12 órás webes munkamenetet kérünk, és azt adjuk a WebView-nak; külön HA-belépés nem kell.
class HomeAssistantScreen extends StatefulWidget {
  const HomeAssistantScreen({super.key});

  /// Kijelentkezéskor: a webes munkamenet és a HA helyi adatai se maradjanak a telefonon.
  static Future<void> clearSession() async {
    try {
      await CookieManager.instance().deleteAllCookies();
      if (io.Platform.isIOS) { // a deleteAllData csak Androidon létezik
        await WebStorageManager.instance().removeDataModifiedSince(dataTypes: WebsiteDataType.ALL, date: DateTime.fromMillisecondsSinceEpoch(0));
      } else {
        await WebStorageManager.instance().deleteAllData();
      }
    } catch (_) {}
  }

  @override
  State<HomeAssistantScreen> createState() => _HomeAssistantScreenState();
}

class _HomeAssistantScreenState extends State<HomeAssistantScreen> {
  late final Api api = context.read<Api>();
  late final AppLifecycleListener _life = AppLifecycleListener(onResume: _onResume);
  InAppWebViewController? web;
  WebUri? url;
  String? error;
  DateTime _issued = DateTime(0);
  bool _renewed = false; // 401 után egyszer újítunk, nem végtelen ciklusban
  double progress = 0;

  @override
  void initState() { super.initState(); _life; _start(); }
  @override
  void dispose() { _life.dispose(); super.dispose(); }

  Future<void> _start() async {
    setState(() { error = null; url = null; web = null; _renewed = false; });
    try {
      final home = Uri.tryParse(((await api.get('/api/system/home'))['url'] ?? '').toString());
      if (home == null || home.scheme != 'https' || home.host.isEmpty) throw ApiException(0, 'A Home Assistant címe nincs beállítva a szerveren.');
      final u = WebUri.uri(home);
      await _session(u);
      if (mounted) setState(() => url = u);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.status == 403 ? 'Ehhez a fiókhoz nincs Home Assistant hozzáférés.' : e.message);
    } catch (_) {
      if (mounted) setState(() => error = 'A szerver nem érhető el.');
    }
  }

  Future<void> _session(WebUri home) async {
    // dart:io kliens: több Set-Cookie fejlécet is helyesen szétválaszt.
    final client = io.HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.postUrl(api.uri('/api/auth/mobile/web-session'));
      api.headers.forEach(req.headers.set);
      req.contentLength = 0;
      final res = await req.close().timeout(const Duration(seconds: 20));
      await res.drain<void>();
      if (res.statusCode == 401) api.onUnauthorized?.call();
      if (res.statusCode != 204) throw ApiException(res.statusCode, 'A Home Assistant munkamenet nem jött létre (${res.statusCode}).');
      for (final c in res.cookies) {
        await CookieManager.instance().setCookie(
          url: home, name: c.name, value: c.value, domain: c.domain, path: c.path ?? '/',
          expiresDate: c.expires?.millisecondsSinceEpoch, isSecure: true, isHttpOnly: true, sameSite: HTTPCookieSameSitePolicy.LAX,
        );
      }
      _issued = DateTime.now();
    } finally {
      client.close(force: true);
    }
  }

  /// Hosszabb háttérben töltött idő után lejárat előtt megújítjuk a munkamenetet.
  Future<void> _onResume() async {
    final u = url;
    if (u == null || DateTime.now().difference(_issued) < const Duration(hours: 6)) return;
    try { await _session(u); await web?.reload(); } catch (_) {}
  }

  Future<void> _denied() async {
    final u = url;
    if (u == null) return;
    if (_renewed) { if (mounted) setState(() => error = 'A Home Assistant nem fogadta el a belépést.'); return; }
    _renewed = true;
    try { await _session(u); await web?.loadUrl(urlRequest: URLRequest(url: u)); } catch (e) { if (mounted) setState(() => error = '$e'); }
  }

  /// Vissza: a HA-n belül lép, de a belépő (/auth/) oldalra nem, mert az azonnal visszadobna.
  Future<void> _back() async {
    final h = await web?.getCopyBackForwardList();
    final i = h?.currentIndex ?? 0;
    final prev = i > 0 ? h!.list![i - 1].url : null;
    if (error == null && prev != null && prev.host == url?.host && !prev.path.startsWith('/auth/')) { await web?.goBack(); } else { appMode.value = null; }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) { if (!didPop) _back(); },
        child: Scaffold(
          appBar: AppBar(
            toolbarHeight: 46,
            backgroundColor: const Color(0xFF111116),
            leading: IconButton(tooltip: 'Váltás', onPressed: () => appMode.value = null, icon: const Icon(Icons.apps_rounded, color: accent)),
            title: const Text('Okosotthon', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            actions: [IconButton(tooltip: 'Frissítés', onPressed: () => error != null || web == null ? _start() : web!.reload(), icon: const Icon(Icons.refresh))],
            bottom: progress > 0 && progress < 1 && error == null
                ? PreferredSize(preferredSize: const Size.fromHeight(2), child: LinearProgressIndicator(value: progress, minHeight: 2, color: accent, backgroundColor: Colors.transparent))
                : null,
          ),
          body: SafeArea(
            top: false,
            child: error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(32), child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.home_outlined, size: 56, color: Colors.white24),
                    const SizedBox(height: 12),
                    Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 16),
                    FilledButton(onPressed: _start, child: const Text('Újra')),
                  ])))
                : url == null
                    ? const Center(child: CircularProgressIndicator())
                    : InAppWebView(
                        initialUrlRequest: URLRequest(url: url),
                        initialSettings: InAppWebViewSettings(
                          useShouldOverrideUrlLoading: true, mediaPlaybackRequiresUserGesture: false, allowsInlineMediaPlayback: true,
                          underPageBackgroundColor: bg, supportZoom: false, allowFileAccess: false, allowContentAccess: false,
                        ),
                        onWebViewCreated: (c) => web = c,
                        onProgressChanged: (_, p) { if (mounted) setState(() => progress = p / 100); },
                        // Csak a saját HA marad az appban; minden más webcím a böngészőben nyílik.
                        shouldOverrideUrlLoading: (_, nav) async {
                          final u = nav.request.url;
                          if (u == null || !nav.isForMainFrame || (u.scheme == 'https' && u.host == url!.host)) return NavigationActionPolicy.ALLOW;
                          if (u.scheme == 'https' || u.scheme == 'http') await launchUrl(u.uriValue, mode: LaunchMode.externalApplication);
                          return NavigationActionPolicy.CANCEL;
                        },
                        onReceivedHttpError: (_, req, res) {
                          if (!(req.isForMainFrame ?? false)) return;
                          final s = res.statusCode ?? 0;
                          if (s == 401) { _denied(); } else if (mounted && s >= 400) { setState(() => error = s == 403 ? 'Ehhez a fiókhoz nincs Home Assistant hozzáférés.' : 'A Home Assistant nem érhető el ($s).'); }
                        },
                        onReceivedError: (_, req, e) {
                          if ((req.isForMainFrame ?? false) && e.type != WebResourceErrorType.CANCELLED && mounted) setState(() => error = 'A Home Assistant nem érhető el.');
                        },
                      ),
          ),
        ),
      );
}
