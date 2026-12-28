import 'config.dart';

class Me {
  final String id, status;
  final List<String> roles, permissions;
  Me(this.id, this.status, this.roles, this.permissions);
  factory Me.fromJson(Map<String, dynamic> j) => Me(j['id'], j['status'], List<String>.from(j['roles'] ?? []), List<String>.from(j['permissions'] ?? []));
  bool can(String p) => permissions.contains(p);
}

/// Könyv (Open Library mű). A `key` a mű azonosítója: /works/OL123W.
class Book {
  final String key, title;
  final List<String> authors;
  final int? coverId, year;
  final double? rating;
  final List<String> languages; // Open Library kódok (hun, eng, …)
  Book({required this.key, required this.title, this.authors = const [], this.coverId, this.year, this.rating, this.languages = const []});
  bool get hasHu => languages.contains('hun');
  bool get hasEn => languages.contains('eng');

  String get author => authors.isEmpty ? 'Ismeretlen szerző' : authors.take(2).join(', ');
  String? cover([String size = 'L']) => coverId == null || coverId! <= 0 ? null : '$apiBase/api/books/cover/$coverId-$size.jpg';

  /// Kereső / trending dokumentum (author_name, cover_i) és subject mű (authors[{name}], cover_id) egyaránt.
  factory Book.fromJson(Map<String, dynamic> j) => Book(
        key: j['key'] ?? '',
        title: j['title'] ?? '',
        authors: j['author_name'] != null
            ? List<String>.from(j['author_name'])
            : ((j['authors'] as List?) ?? []).map((a) => (a['name'] ?? '').toString()).where((s) => s.isNotEmpty).toList(),
        coverId: (j['cover_i'] ?? j['cover_id']) as int?,
        year: j['first_publish_year'] as int?,
        rating: (j['ratings_average'] as num?)?.toDouble(),
        languages: List<String>.from(j['language'] ?? const []),
      );
}

class BookDetail {
  final String? description;
  final List<String> subjects;
  final double? rating;
  final int ratingCount;
  final List<String> languages; // csak hun/eng
  final String? huTitle;
  BookDetail(this.description, this.subjects, this.rating, this.ratingCount, this.languages, this.huTitle);
}

/// Prowlarr könyv-forrás (backend SourceResult).
class Source {
  final String resultId, title, indexer;
  final int sizeBytes, seeders, leechers;
  Source.fromJson(Map<String, dynamic> j)
      : resultId = j['resultId'], title = j['title'], indexer = j['indexer'] ?? '',
        sizeBytes = (j['sizeBytes'] as num?)?.toInt() ?? 0, seeders = j['seeders'] ?? 0, leechers = j['leechers'] ?? 0,
        languages = List<String>.from(j['languages'] ?? const []);
  /// Nyelv a kiadás nevéből: a backend jelölése, ékezetes magyar betű, vagy a magyar cím egyezése.
  final List<String> languages;
  String lang = 'EN'; // megállapított nyelv: HU vagy EN
  String get format {
    final t = title.toLowerCase();
    for (final f in ['epub', 'pdf', 'mobi', 'azw3', 'fb2', 'djvu', 'cbz']) {
      if (t.contains(f)) return f.toUpperCase();
    }
    return '';
  }
}

class Torrent {
  final String id, name, status;
  final double progress;
  final int sizeBytes, downloadSpeed;
  final int? etaSeconds;
  final String? error;
  Torrent.fromJson(Map<String, dynamic> j)
      : id = j['id'], name = j['name'], status = j['status'], progress = (j['progress'] as num).toDouble(),
        sizeBytes = (j['sizeBytes'] as num).toInt(), downloadSpeed = (j['downloadSpeed'] as num).toInt(), etaSeconds = j['etaSeconds'], error = j['error'];
  bool get active => const ['Queued', 'Submitted', 'Downloading', 'Paused'].contains(status);
  bool get paused => status == 'Paused';
}

class BookFile {
  final int index, sizeBytes;
  final String name, contentType;
  BookFile.fromJson(Map<String, dynamic> j) : index = j['index'], name = j['name'], sizeBytes = (j['sizeBytes'] as num).toInt(), contentType = j['contentType'];
  String get ext => name.contains('.') ? name.split('.').last.toUpperCase() : '';
}

class BookDownload {
  final Torrent job;
  final List<BookFile> files;
  final List<BookFile> audio; // hangoskönyv fejezetek, természetes sorrendben
  BookDownload.fromJson(Map<String, dynamic> j)
      : job = Torrent.fromJson(j['job']), files = ((j['files'] as List?) ?? []).map((e) => BookFile.fromJson(e)).toList(),
        audio = ((j['audioFiles'] as List?) ?? []).map((e) => BookFile.fromJson(e)).toList();
  bool get isAudio => audio.isNotEmpty;
}

String fmtBytes(num b) {
  const u = ['B', 'KB', 'MB', 'GB', 'TB'];
  var i = 0;
  var v = b.toDouble();
  while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
  return '${v.toStringAsFixed(v < 10 && i > 0 ? 1 : 0)} ${u[i]}';
}

String fmtEta(int? s) {
  if (s == null || s <= 0) return '';
  if (s < 60) return '$s mp';
  if (s < 3600) return '${s ~/ 60} perc';
  return '${s ~/ 3600} ó ${(s % 3600) ~/ 60} p';
}

const statusHu = {
  'Queued': 'Sorban', 'Submitted': 'Indul', 'Downloading': 'Letöltés', 'Paused': 'Szüneteltetve', 'Completed': 'Kész',
  'Importing': 'Feldolgozás', 'Imported': 'Kész', 'NeedsApproval': 'Jóváhagyásra vár', 'Failed': 'Hiba', 'Deleted': 'Törölve',
};
