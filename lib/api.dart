import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'config.dart';

class ApiException implements Exception {
  final int status;
  final String message;
  ApiException(this.status, this.message);
  @override
  String toString() => message;
}

/// Backend-kliens: Bearer eszköztoken (Keychain/Keystore-ban tárolva). Az API-kulcsok és a belső szolgáltatások sosem érhetők el közvetlenül.
class Api {
  static const _storage = FlutterSecureStorage();
  String? token;
  void Function()? onUnauthorized;

  Future<void> load() async => token = await _storage.read(key: 'token');
  Future<void> saveToken(String? t) async {
    token = t;
    t == null ? await _storage.delete(key: 'token') : await _storage.write(key: 'token', value: t);
  }

  Map<String, String> get headers => {if (token != null) 'Authorization': 'Bearer $token'};
  Uri uri(String path) => Uri.parse('$apiBase$path');
  String imageUrl(String id, {String type = 'Primary'}) => '$apiBase/api/library/$id/image?type=$type';

  Future<dynamic> _handle(http.Response r) async {
    if (r.statusCode == 401) { onUnauthorized?.call(); throw ApiException(401, 'A munkamenet lejárt.'); }
    if (r.statusCode >= 400) {
      var msg = 'Hiba (${r.statusCode})';
      try { final j = jsonDecode(utf8.decode(r.bodyBytes)); msg = (j['detail'] ?? j['title'] ?? msg).toString(); } catch (_) {}
      throw ApiException(r.statusCode, msg);
    }
    return r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
  }

  static const _send = Duration(seconds: 90); // válasz nélkül se pörögjön örökké
  Future<dynamic> get(String path, {Duration timeout = const Duration(seconds: 20)}) async => _handle(await http.get(uri(path), headers: headers).timeout(timeout));
  Future<dynamic> post(String path, [Object? body]) async =>
      _handle(await http.post(uri(path), headers: {...headers, 'Content-Type': 'application/json'}, body: body == null ? null : jsonEncode(body)).timeout(_send));
  Future<dynamic> put(String path, [Object? body]) async =>
      _handle(await http.put(uri(path), headers: {...headers, if (body != null) 'Content-Type': 'application/json'}, body: body == null ? null : jsonEncode(body)).timeout(_send));
  Future<dynamic> delete(String path) async => _handle(await http.delete(uri(path), headers: headers).timeout(_send));

  Future<dynamic> upload(String path, String field, String filename, List<int> bytes) async {
    final req = http.MultipartRequest('POST', uri(path))..headers.addAll(headers)..files.add(http.MultipartFile.fromBytes(field, bytes, filename: filename));
    return _handle(await http.Response.fromStream(await req.send()));
  }
}
