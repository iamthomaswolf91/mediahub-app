// A MediaHub médiarészének modelljei (a felhasználó – Me – a közös lib/models.dart-ban van).
class Media {
  final String id, type, title;
  final int? year, runtimeMinutes, seasonNumber, episodeNumber;
  final String? overview, parentId;
  final double? rating;
  final List<String> genres;
  final bool hasPoster;
  Media.fromJson(Map<String, dynamic> j)
      : id = j['id'], type = j['type'], title = j['title'], year = j['year'], overview = j['overview'], parentId = j['parentId'],
        runtimeMinutes = j['runtimeMinutes'], rating = (j['rating'] as num?)?.toDouble(), seasonNumber = j['seasonNumber'],
        episodeNumber = j['episodeNumber'], genres = List<String>.from(j['genres'] ?? []), hasPoster = j['hasPoster'] ?? false;
}

class Track {
  final int index;
  final String label;
  final String? language, codec;
  final bool isDefault;
  Track.fromJson(Map<String, dynamic> j) : index = j['index'], label = j['label'], language = j['language'], isDefault = j['isDefault'] ?? false, codec = j['codec'];
}

class PlaybackInfo {
  final String mediaItemId, title, streamUrl, hlsUrl;
  final String? mediaSourceId, nextEpisodeId;
  final int resumePositionSeconds;
  final bool needsTranscode; // 10 bites H.264 vagy HDR: rögtön átkódolva kérjük
  final int? maxHeight; // 720: a szerver csak átkódolva adja (nem admin)
  final List<Track> audio, subtitles;
  PlaybackInfo.fromJson(Map<String, dynamic> j)
      : mediaItemId = j['mediaItemId'], title = j['title'], streamUrl = j['streamUrl'], hlsUrl = j['hlsUrl'],
        needsTranscode = j['needsTranscode'] ?? false, maxHeight = j['maxHeight'], mediaSourceId = j['mediaSourceId'], nextEpisodeId = j['nextEpisodeId'], resumePositionSeconds = (j['resumePositionSeconds'] as num).toInt(),
        audio = ((j['audioTracks'] ?? []) as List).map((e) => Track.fromJson(e)).toList(),
        subtitles = ((j['subtitleTracks'] ?? []) as List).map((e) => Track.fromJson(e)).toList();
}

class Torrent {
  final String id, name, status;
  final double progress, ratio;
  final int sizeBytes, downloadSpeed, uploadSpeed;
  final int? etaSeconds;
  final String? error;
  Torrent.fromJson(Map<String, dynamic> j)
      : id = j['id'], name = j['name'], status = j['status'], progress = (j['progress'] as num).toDouble(), ratio = (j['ratio'] as num).toDouble(),
        sizeBytes = (j['sizeBytes'] as num).toInt(), downloadSpeed = (j['downloadSpeed'] as num).toInt(), uploadSpeed = (j['uploadSpeed'] as num).toInt(),
        etaSeconds = (j['etaSeconds'] as num?)?.toInt(), error = j['error'];
}

String fmtBytes(num b) {
  const u = ['B', 'KB', 'MB', 'GB', 'TB'];
  var i = 0;
  var v = b.toDouble();
  while (v >= 1024 && i < u.length - 1) { v /= 1024; i++; }
  return '${v.toStringAsFixed(i == 0 ? 0 : 1)} ${u[i]}';
}

String fmtTime(num seconds) {
  final s = seconds.toInt();
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:${sec.toString().padLeft(2, '0')}' : '$m:${sec.toString().padLeft(2, '0')}';
}
