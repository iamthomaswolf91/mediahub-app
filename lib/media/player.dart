import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../api.dart';
import '../audio.dart' show AudioState;
import '../config.dart';
import 'models.dart';
import 'state.dart';
import 'widgets.dart' show ErrorRetry, errorText;

// Ezeket a hangkodekeket sok telefon nem játssza le (néma film): ilyenkor a szerver AAC-re kódolja át.
const _noNativeAudio = {'eac3', 'ac3', 'dts', 'truehd', 'dca', 'mlp', 'pcm_bluray'};

/// Saját natív lejátszó (nem WebView): direct play, hiba esetén vagy más hangsávnál HLS átkódolás.
class PlayerScreen extends StatefulWidget {
  final String mediaId;
  const PlayerScreen({super.key, required this.mediaId});
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final Api api = context.read<Api>();
  PlaybackInfo? info;
  VideoPlayerController? c;
  String? error;
  int? audio; // null = alapértelmezett (direct play)
  int sub = -1; // feliratsáv Jellyfin-indexe, -1 = ki
  bool ui = true, hls = false, completed = false, toNext = false, switching = false;
  Timer? hideTimer, reportTimer;
  double speed = 1;
  double? scrub; // húzás közben csak előnézet, az ugrás elengedéskor történik
  late final MediaState st = context.read<MediaState>();
  late final AppLifecycleListener _life = AppLifecycleListener(onHide: () { c?.pause(); _report(false); });

  Track? get _track => info!.audio.where((a) => audio != null ? a.index == audio : a.isDefault).firstOrNull ?? info!.audio.firstOrNull;

  @override
  void initState() {
    super.initState();
    _life;
    st;
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    WakelockPlus.enable(); // film közben ne aludjon el a kijelző
    context.read<AudioState>().player.pause(); // a háttérben szóló hangoskönyv megáll
    _start();
  }

  Future<void> _start() async {
    try {
      info = PlaybackInfo.fromJson(await api.post('/api/playback/sessions', {'mediaItemId': widget.mediaId}));
      if (!mounted) return;
      final a = _track;
      if (_noNativeAudio.contains(a?.codec?.toLowerCase())) audio = a!.index;
      await _open(from: Duration(seconds: info!.resumePositionSeconds));
      if (!mounted) return;
      _defaultSubtitle();
      reportTimer = Timer.periodic(const Duration(seconds: 10), (_) { if (c?.value.isPlaying ?? false) _report(false); });
    } catch (e) { if (mounted) setState(() => error = _err(e)); }
  }

  String _err(Object e) => e is PlatformException ? 'A videó nem játszható le.' : errorText(e);

  Future<void> _open({Duration? from}) async {
    final i = info!;
    final old = c;
    final useHls = hls || audio != null || i.maxHeight != null || i.needsTranscode;
    final url = useHls
        ? '$apiBase${i.hlsUrl}?${Uri(queryParameters: {'VideoCodec': 'h264', 'AudioCodec': 'aac', 'TranscodingMaxAudioChannels': '2', 'SegmentContainer': 'ts', 'MaxWidth': '1920', 'VideoBitRate': '10000000', 'SegmentLength': '1', 'MinSegments': '1', if (from != null && from.inSeconds > 5) 'start': '${from.inSeconds}', if (i.mediaSourceId != null) 'MediaSourceId': i.mediaSourceId!, if (audio != null) 'AudioStreamIndex': '$audio'}).query}'
        : '$apiBase${i.streamUrl}';
    final n = VideoPlayerController.networkUrl(Uri.parse(url), formatHint: useHls ? VideoFormat.hls : null, httpHeaders: api.headers);
    try {
      await n.initialize();
    } catch (_) {
      await n.dispose();
      if (!useHls) { hls = true; return _open(from: from); } // a natív lejátszó nem bírja a formátumot → átkódolás
      rethrow;
    }
    if (from != null && from.inSeconds > 5) {
      // HLS-nél a lista már a folytatás helyéről indul; fölösleges ugrás újraindítaná az átkódolást.
      final at = await n.position ?? Duration.zero;
      if ((at - from).inSeconds.abs() > 3) await n.seekTo(from);
    }
    if (!mounted) { await n.dispose(); return; } // közben kiléptek
    if (speed != 1) await n.setPlaybackSpeed(speed);
    await n.play();
    if (!mounted) { await n.dispose(); return; }
    n.addListener(() => _tick(n));
    setState(() => c = n);
    await old?.dispose();
    if (!mounted) return;
    if (sub >= 0) _applySub(sub);
    _poke();
  }

  void _tick(VideoPlayerController n) {
    if (!mounted || n != c) return;
    final v = n.value;
    if (switching) return;
    if (v.hasError && error == null) {
      // lejátszás közbeni hiba: előbb átkódolással próbáljuk, onnan folytatva
      if (!hls && audio == null) {
        hls = switching = true;
        _open(from: v.position).catchError((Object e) { if (mounted) setState(() => error = _err(e)); }).whenComplete(() => switching = false);
        return;
      }
      setState(() => error = 'A lejátszás megszakadt.');
      return;
    }
    if (v.isCompleted && !completed) {
      completed = true;
      _report(true).whenComplete(() { if (mounted) info?.nextEpisodeId != null ? _next() : Navigator.pop(context); });
    } else if (!v.isCompleted && completed && v.isPlaying) {
      completed = false; // visszatekert a vége után
    }
    setState(() {});
  }

  void _defaultSubtitle() {
    final i = info!;
    if (_track?.language == 'hun') return;
    for (final l in ['hun', 'eng']) {
      final t = i.subtitles.where((s) => s.language == l).firstOrNull;
      if (t != null) { _applySub(t.index); return; }
    }
  }

  Future<void> _applySub(int index) async {
    setState(() => sub = index);
    final ctl = c;
    if (ctl == null) return;
    if (index < 0) { await ctl.setClosedCaptionFile(null); return; }
    try {
      final r = await http.get(api.uri('/api/playback/${widget.mediaId}/subtitles/$index.vtt'), headers: api.headers);
      if (r.statusCode == 200 && mounted) await ctl.setClosedCaptionFile(Future.value(WebVTTCaptionFile(utf8.decode(r.bodyBytes, allowMalformed: true))));
    } catch (_) {}
  }

  Future<void> _report(bool completed) async {
    final v = c?.value;
    if (v == null || !v.isInitialized || v.position.inSeconds <= 0) return;
    try { await api.post('/api/playback/${widget.mediaId}/progress', {'positionSeconds': v.position.inSeconds, 'completed': completed}); } catch (_) {}
  }

  Future<void> _setAudio(int idx) async {
    final pos = c?.value.position;
    audio = idx;
    try { await _open(from: pos); } catch (e) { if (mounted) setState(() => error = _err(e)); }
  }

  void _seek(int d) {
    final v = c!.value;
    final to = v.position + Duration(seconds: d);
    c!.seekTo(to < Duration.zero ? Duration.zero : to > v.duration ? v.duration : to);
    _poke();
  }

  void _poke() {
    setState(() => ui = true);
    hideTimer?.cancel();
    hideTimer = Timer(const Duration(seconds: 3), () { if (mounted && (c?.value.isPlaying ?? false)) setState(() => ui = false); });
  }

  void _next() {
    final n = info?.nextEpisodeId;
    if (n == null) return;
    toNext = true; // a következő rész lejátszója veszi át a fekvő módot
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => PlayerScreen(mediaId: n)));
  }

  @override
  void dispose() {
    _life.dispose();
    // a Megkezdett sor csak a mentés után frissül
    (completed ? Future<void>.value() : _report(false)).whenComplete(st.changed);
    hideTimer?.cancel();
    reportTimer?.cancel();
    c?.dispose();
    if (!toNext) {
      WakelockPlus.disable();
      SystemChrome.setPreferredOrientations(DeviceOrientation.values);
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctl = c;
    if (error != null) return Scaffold(backgroundColor: Colors.black, appBar: AppBar(), body: ErrorRetry(error!, () { final pos = c?.value.position; setState(() => error = null); info == null ? _start() : _open(from: pos).catchError((Object e) { if (mounted) setState(() => error = _err(e)); }); }));
    if (ctl == null || info == null) return Scaffold(backgroundColor: Colors.black, appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    final v = ctl.value;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: () => ui ? setState(() => ui = false) : _poke(),
        child: Stack(fit: StackFit.expand, children: [
          Center(child: AspectRatio(aspectRatio: v.aspectRatio == 0 ? 16 / 9 : v.aspectRatio, child: VideoPlayer(ctl))),
          if (v.caption.text.isNotEmpty)
            Positioned(left: 24, right: 24, bottom: ui ? 90 : 28, child: Center(child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), color: Colors.black54, child: Text(v.caption.text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 18))))),
          if (v.isBuffering) const Center(child: CircularProgressIndicator()),
          if (ui) ...[
            Positioned(top: 0, left: 0, right: 0, child: Container(color: Colors.black54, padding: const EdgeInsets.all(8), child: Row(children: [
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.arrow_back)),
              Expanded(child: Text(info!.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
              if (info!.audio.length > 1)
                PopupMenuButton<int>(icon: const Icon(Icons.audiotrack), tooltip: 'Hangsáv', onSelected: _setAudio, itemBuilder: (_) => [for (final a in info!.audio) CheckedPopupMenuItem(value: a.index, checked: _track?.index == a.index, child: Text(a.label))]),
              if (info!.subtitles.isNotEmpty)
                PopupMenuButton<int>(icon: const Icon(Icons.subtitles), tooltip: 'Felirat', onSelected: _applySub, itemBuilder: (_) => [CheckedPopupMenuItem(value: -1, checked: sub < 0, child: const Text('Felirat ki')), for (final s in info!.subtitles) CheckedPopupMenuItem(value: s.index, checked: sub == s.index, child: Text(s.label))]),
              PopupMenuButton<double>(icon: const Icon(Icons.speed), tooltip: 'Sebesség', onSelected: (s) { speed = s; ctl.setPlaybackSpeed(s); }, itemBuilder: (_) => [for (final s in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0]) CheckedPopupMenuItem(value: s, checked: speed == s, child: Text('$s×'))]),
            ]))),
            Center(child: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(iconSize: 40, tooltip: '10 mp vissza', onPressed: () => _seek(-10), icon: const Icon(Icons.replay_10)),
              const SizedBox(width: 16),
              IconButton(iconSize: 64, onPressed: () { v.isPlaying ? ctl.pause() : ctl.play(); _poke(); }, icon: Icon(v.isPlaying ? Icons.pause_circle : Icons.play_circle)),
              const SizedBox(width: 16),
              IconButton(iconSize: 40, tooltip: '30 mp előre', onPressed: () => _seek(30), icon: const Icon(Icons.forward_30)),
            ])),
            Positioned(bottom: 0, left: 0, right: 0, child: Container(color: Colors.black54, padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4), child: Row(children: [
              Text(fmtTime(scrub ?? v.position.inSeconds)),
              Expanded(child: Slider(
                max: v.duration.inSeconds.clamp(1, 1 << 31).toDouble(), activeColor: const Color(0xFFE5A00D), inactiveColor: Colors.white24,
                secondaryTrackValue: v.buffered.isEmpty ? null : v.buffered.last.end.inSeconds.clamp(0, v.duration.inSeconds.clamp(1, 1 << 31)).toDouble(),
                value: (scrub ?? v.position.inSeconds.toDouble()).clamp(0, v.duration.inSeconds.clamp(1, 1 << 31)).toDouble(),
                onChanged: (x) { hideTimer?.cancel(); setState(() => scrub = x); },
                onChangeEnd: (x) { ctl.seekTo(Duration(seconds: x.round())); setState(() => scrub = null); _poke(); },
              )),
              Text(fmtTime(v.duration.inSeconds)),
              if (info!.nextEpisodeId != null) IconButton(tooltip: 'Következő rész', onPressed: _next, icon: const Icon(Icons.skip_next)),
            ]))),
          ],
        ]),
      ),
    );
  }
}
