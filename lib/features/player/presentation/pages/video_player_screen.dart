import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/utils/device_utils.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:provider/provider.dart';
import '../../data/picture_in_picture.dart';
import '../widgets/player_overlays.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/utils/logger_service.dart';
import '../../../../core/utils/m3u8_parser.dart';
import '../../../../core/utils/single_file_stream.dart';

class VideoPlayerScreen extends StatefulWidget {
  final String url;
  final String title;
  final String episodeId;
  // Live channel: no resume dialog, no progress saving, no seeking.
  final bool isLive;
  // Decides the request headers: the Atresplayer cookie never goes to other hosts.
  final ContentSource source;

  const VideoPlayerScreen({
    super.key, 
    required this.url, 
    required this.title,
    required this.episodeId,
    this.isLive = false,
    this.source = ContentSource.atresplayer,
  });

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late final Player player;
  late VideoController controller;
  Timer? _saveProgressTimer;

  // State to track if we are using HW acceleration
  bool _useHardwareAcceleration = true;
  bool _hasFallenBack = false; // To prevent infinite loops
  final FocusNode _videoFocusNode = FocusNode();

  // --- Android TV (D-pad) controls ---
  static const _overlayHideDelay = Duration(seconds: 4);
  static const _endCountdownSeconds = 5;

  bool? _isTv; // null while detecting (Android only)
  bool _overlayVisible = false;
  Timer? _overlayTimer;
  Duration? _pendingSeek; // Target shown while the user taps left/right
  Timer? _seekDebounce;
  int _seekRepeats = 0;

  // --- Start-up diagnostics: never leave the user on an endless spinner ---
  static const _startTimeout = Duration(seconds: 25);
  bool _started = false; // true once the first video frame size is known
  String? _playbackError;
  Timer? _startWatchdog;

  // --- End of playback ---
  StreamSubscription<bool>? _completedSub;
  bool _isEnding = false;
  int _endCountdown = _endCountdownSeconds;
  Timer? _endTimer;

  // --- Floating window (picture in picture) ---
  late final PictureInPicture _pip;
  final _pipAllowed = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    
    PlayerConfiguration config = const PlayerConfiguration(
      logLevel: MPVLogLevel.info,
    );

    player = Player(configuration: config);
    
    // Listen to logs for HW failures
    player.stream.log.listen((event) {
      // Harmless, and Mediaset's streams cause one for every frame: they would
      // fill the log file and push out everything else.
      if (event.text.contains('Invalid timestamps')) return;
      // Until the first frame, log everything mpv says (network, demuxer...) to diagnose slow/stuck starts.
      if (!_started || const {'fatal', 'error', 'warn'}.contains(event.level)) {
         LoggerService().debug('[MPV] ${event.prefix}: ${event.text.trim()}');
      }
      if (_useHardwareAcceleration && !_hasFallenBack) {
         if (event.text.contains('hwaccel') && event.text.contains('error') || 
             event.text.contains('GLSL') && event.text.contains('not supported')) {
            LoggerService().debug('[Player] Detected HW Acceleration failure. Falling back to Software...');
            _fallbackToSoftware();
         }
      }
    });

    player.stream.error.listen((event) {
      LoggerService().error('[Player] ERROR: $event');
      if (!_started && mounted) setState(() => _playbackError = event);
    });

    player.stream.buffering.listen((b) => LoggerService().debug('[Player] buffering=$b'));
    player.stream.playing.listen((p) {
      LoggerService().debug('[Player] playing=$p');
      _updatePip();
    });
    player.stream.width.listen((w) {
      LoggerService().debug('[Player] video width=$w');
      if ((w ?? 0) > 0) {
        _started = true;
        _startWatchdog?.cancel();
        if (_playbackError != null && mounted) setState(() => _playbackError = null);
      }
      _updatePip();
    });
    player.stream.height.listen((_) => _updatePip());
    _startWatchdog = Timer(_startTimeout, () {
      if (mounted && !_started) {
        LoggerService().debug('[Player] No video after ${_startTimeout.inSeconds}s');
        setState(() => _playbackError ??= 'El vídeo no ha empezado a reproducirse. Revisa la conexión o inténtalo de nuevo.');
      }
    });
    
    _completedSub = player.stream.completed.listen((completed) {
       if (completed) {
         LoggerService().debug('[Player] Playback completed');
         _onPlaybackCompleted();
       }
    });

    player.stream.tracks.listen(_applySubtitles);

    _initializeController();
    
    _pip = PictureInPicture(onAction: _onPipAction);
    _pip.active.addListener(_onPipChanged);
    unawaited(_allowPip());

    unawaited(_start());
    _detectTv();
  }

  Future<void> _allowPip() async {
    if (context.read<SettingsProvider>().pipMode == PipMode.off) return;
    final supported = await PictureInPicture.isSupported();
    if (!mounted) return;
    _pipAllowed.value = supported;
    _updatePip();
  }

  void _updatePip() {
    if (!mounted || !_pipAllowed.value) return;
    _pip.update(
      auto: _started && !_isEnding && context.read<SettingsProvider>().pipMode == PipMode.auto,
      playing: player.state.playing,
      canSeek: !widget.isLive,
      width: player.state.width,
      height: player.state.height,
    );
  }

  Future<void> _enterPip() async {
    if (await _pip.enter() || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Android no permite a TVMax abrir la ventana flotante. '
          'Puedes permitirlo en los ajustes del sistema, en Aplicaciones > TVMax.'),
    ));
  }

  void _onPipChanged() {
    // The window has room for the video only: close any open dialog.
    if (_pip.active.value && mounted) {
      Navigator.of(context, rootNavigator: true).popUntil((route) => route is! PopupRoute);
    }
  }

  void _onPipAction(PipAction action) {
    switch (action) {
      case PipAction.play:
        player.play();
      case PipAction.pause:
        player.pause();
      case PipAction.rewind || PipAction.forward:
        _seekRepeats = 0; // Always 10 s: only holding a key accelerates.
        _seekBy(action == PipAction.forward);
    }
  }

  /// Qualities of the stream, best first. Empty for a downloaded file.
  /// A notifier because the video controls (also in full screen) are not rebuilt
  /// with this widget.
  final _qualities = ValueNotifier<List<VideoQuality>>(const []);
  VideoQuality? _quality;

  /// Bitrate cap of "Automática" on Android, good for 720p.
  static const _mobileMaxBitrate = 2500000;

  Future<void> _start() async {
    if (widget.url.startsWith('http') && Uri.parse(widget.url).path.endsWith('.m3u8')) {
      final setting = context.read<SettingsProvider>().defaultQuality;
      final headers = _headers; // Read now: the screen may close while waiting.
      final lowEnd = await DeviceUtils.isLowEnd();
      final qualities = await M3u8QualityParser.getQualities(widget.url, headers: headers)
          .timeout(const Duration(seconds: 6), onTimeout: () => const []);
      if (!mounted) return;
      setState(() {
        _qualities.value = qualities;
        _quality = M3u8QualityParser.choose(
          qualities,
          height: int.tryParse(setting),
          maxHeight: lowEnd ? 720 : null,
          maxBitrate: Platform.isAndroid ? _mobileMaxBitrate : null,
        );
      });
      LoggerService().debug('[Player] Calidades: ${qualities.map((q) => q.label).join(', ')}. '
          'Preferencia: $setting. Elegida: ${_quality?.label}');
    }
    await _open();
    if (!mounted || widget.isLive) return;
    _startProgressSaver();
    await _checkSavedProgress();
  }

  /// Opens the stream in [_quality]. mpv only takes it into account on opening,
  /// so changing it means opening the stream again.
  Future<void> _open({Duration? start, bool play = true}) async {
    LoggerService().debug('[Player] Abriendo el vídeo');
    final platform = player.platform;
    final bitrate = _quality?.bitrate ?? (Platform.isAndroid ? _mobileMaxBitrate : null);
    if (bitrate != null && platform is NativePlayer) {
      await platform.setProperty('hls-bitrate', '$bitrate');
      if (!mounted) return;
    }
    final quality = _quality;
    final hadAudioFile = _files?.audio != null;
    final headers = _headers;
    _files = quality?.audioUrl != null && !widget.isLive && widget.source == ContentSource.rtve
        ? await SingleFileStream.find(widget.url, quality!, headers: headers)
        : null;
    if (!mounted) return;
    _subtitlesApplied = false;
    _subtitlesAdded = false;
    final audio = _files?.audio;
    if (platform is NativePlayer && (audio != null || hadAudioFile)) {
      // It is a list, and an address may have its separator.
      final separator = Platform.isWindows ? ';' : ':';
      await platform.setProperty('audio-files', audio?.replaceAll(separator, '\\$separator') ?? '');
      if (!mounted) return;
    }
    // With the whole playlist, mpv downloads the beginning of every quality
    // before it starts. When the chosen one has everything, open just that one.
    final url = _files?.video ?? (quality != null && quality.isSelfContained ? quality.url : widget.url);
    await player.open(Media(url, httpHeaders: _headers, start: start), play: play);
  }

  void _changeQuality(VideoQuality quality) {
    if (quality == _quality) return;
    setState(() => _quality = quality);
    _open(start: widget.isLive ? null : player.state.position, play: player.state.playing);
  }

  late final Map<String, String> _headers = _mediaHeaders();

  // Live streams are public, so the session cookie is only sent for on-demand Atresplayer content.
  Map<String, String> _mediaHeaders() {
    if (widget.isLive && widget.source == ContentSource.atresplayer) return AppConstants.liveHeaders;
    return AppConstants.headersFor(widget.source, context.read<SettingsProvider>().cookie);
  }

  // Android TV exposes the leanback feature. There we replace the touch
  // controls with D-pad ones (OK = play/pause, left/right = seek).
  Future<void> _detectTv() async {
    final tv = await DeviceUtils.isAndroidTv();
    if (!mounted) return;
    setState(() => _isTv = tv);
    if (tv) _showOverlay();
  }

  void _initializeController() {
     controller = VideoController(
      player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: !Platform.isLinux, // Fix Blue Screen on Linux (Force Software)
      ),
    );
  }
  
  void _fallbackToSoftware() {
     if (!mounted) return;
     _hasFallenBack = true;
     _useHardwareAcceleration = false;
     
     // Re-create controller on the fly
     setState(() {
       _initializeController();
     });
     
     // Useful: restart playback to clear bad state
     _open(start: widget.isLive ? null : player.state.position);
  }
  
  /// Set when the stream is opened by its files instead of its playlist.
  SingleFileStream? _files;
  bool _subtitlesAdded = false;

  Future<void> _addSubtitles(List<SubtitleFile> subtitles) async {
    final platform = player.platform;
    if (platform is! NativePlayer) return;
    for (final (:url, :name, :language) in subtitles) {
      await platform.command(['sub-add', url, 'auto', name, language]);
    }
  }

  bool _subtitlesApplied = false;

  /// What the user has chosen in the player; until then, the one of Ajustes.
  SubtitleTrack? _subtitle;

  void _applySubtitles(Tracks tracks) {
    // The first lists only have the "auto" and "no" entries mpv always adds.
    if (_subtitlesApplied || !mounted || !tracks.video.any((t) => (t.h ?? 0) > 0)) return;
    final files = _files;
    if (files != null && files.subtitles.isNotEmpty) {
      if (!_subtitlesAdded) {
        _subtitlesAdded = true;
        unawaited(_addSubtitles(files.subtitles));
      }
      // Each one brings a new list.
      if (tracks.subtitle.length < 2 + files.subtitles.length) return;
    }
    _subtitlesApplied = true;
    final setting = context.read<SettingsProvider>().defaultSubtitleLanguage;
    final chosen = _subtitle;
    final track = tracks.subtitle
        .where((t) => chosen != null ? t.id == chosen.id : _isLanguage(t.language ?? t.title, setting))
        .firstOrNull ??
        (chosen == null && files?.defaultSubtitles != null
            ? tracks.subtitle.where((t) => t.title == files!.defaultSubtitles!.name).firstOrNull
            : null);
    player.setSubtitleTrack(track ?? SubtitleTrack.no());
  }

  /// [setting] is 'off', 'es' or 'en'; tracks may say "es", "spa", "Español"...
  static bool _isLanguage(String? track, String setting) {
    final names = switch (setting) {
      'es' => const ['es', 'spa', 'cas'],
      'en' => const ['en', 'ing'],
      _ => const <String>[],
    };
    return track != null && names.any(track.toLowerCase().startsWith);
  }

  @override
  void dispose() {
    _saveProgressTimer?.cancel();
    _startWatchdog?.cancel();
    _overlayTimer?.cancel();
    _seekDebounce?.cancel();
    _endTimer?.cancel();
    _completedSub?.cancel();
    _saveCurrentProgress(); // Save on exit
    _videoFocusNode.dispose();
    _qualities.dispose();
    _pip.dispose();
    _pipAllowed.dispose();
    _rate.dispose();
    player.dispose();
    super.dispose();
  }

  Future<void> _checkSavedProgress() async {
    final prefs = await SharedPreferences.getInstance();
    final savedPos = prefs.getInt('progress_${widget.episodeId}');
    
    if (savedPos != null && savedPos > 5000) { // More than 5 seconds
       // Pause playback while offering resume option
       await player.pause();
       
       if (mounted) {
         _showResumeDialog(savedPos);
       }
    }
  }

  void _startProgressSaver() {
    _saveProgressTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      _saveCurrentProgress();
    });
  }

  Future<void> _saveCurrentProgress() async {
    if (widget.isLive) return;
    final pos = player.state.position.inMilliseconds;
    final duration = player.state.duration.inMilliseconds;
    
    // Save only if valid and not near the end
    if (duration > 0 && pos > 0 && pos < (duration - 5000)) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt('progress_${widget.episodeId}', pos);
    } else if (duration > 0 && pos >= (duration - 5000)) {
        // Finished or almost finished, remove progress
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('progress_${widget.episodeId}');
    }
  }

  void _showResumeDialog(int positionMs) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: const Text('Reanudar reproducción', style: TextStyle(color: Colors.white)),
        content: Text(
          '¿Quieres continuar por donde lo dejaste? (${formatPosition(Duration(milliseconds: positionMs))})',
          style: const TextStyle(color: Colors.white70)
        ),
        actions: [
          TextButton(
            onPressed: () {
               // Start from beginning
               player.play();
               Navigator.pop(context);
            },
            child: const Text('Empezar de cero'),
          ),
          TextButton(
            onPressed: () async {
               Navigator.pop(context);
               
               LoggerService().debug('[Player] User chose to resume at $positionMs ms');
               
               // Show a loading indicator (optional, but good UX? For now just logical fix)
               
               // Robust Seek Sequence:
               // 1. Ensure playing to trigger buffering
               await player.play(); 
               
               // 2. Wait until we have a valid duration (metadata loaded)
               // This is the CRITICAL missing step for HLS streams
               bool ready = false;
               int retries = 0;
               while (!ready && retries < 20) { // Max 10 seconds wait
                 if (player.state.duration.inMilliseconds > 0) {
                   ready = true;
                   break;
                 }
                 await Future.delayed(const Duration(milliseconds: 500));
                 retries++;
                 LoggerService().debug('[Player] Waiting for metadata... ($retries/20)');
               }
               
               if (ready) {
                 LoggerService().debug('[Player] Metadata loaded. Duration: ${player.state.duration}. Seeking to $positionMs...');
                 await player.seek(Duration(milliseconds: positionMs));
                 LoggerService().debug('[Player] Seek command sent.');
               } else {
                 LoggerService().debug('[Player] Timed out waiting for metadata. Seek might fail.');
                 // Try anyway
                 await player.seek(Duration(milliseconds: positionMs));
               }
               
               await player.play(); 
            },
            autofocus: true,
            child: const Text('Continuar', style: TextStyle(color: Colors.orange)),
          ),
        ],
      ),
    ).then((_) => _restoreVideoFocus());
  }

  void _showQualitySelection() {
    final qualities = _qualities.value;
    if (qualities.length < 2) return;
    _showSelectionDialog<VideoQuality>(
      title: 'Calidad',
      items: qualities,
      selected: _quality ?? qualities.first,
      labelOf: (quality, _) => '${quality.height}p · ${quality.description}',
      onSelect: _changeQuality,
    );
  }

  static const _rates = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
  final _rate = ValueNotifier(1.0);

  /// Not for live channels: there is no video ahead to play faster.
  void _showSpeedSelection() {
    if (widget.isLive) return;
    _showSelectionDialog<double>(
      title: 'Velocidad',
      items: _rates,
      selected: _rate.value,
      labelOf: (rate, _) => formatRate(rate),
      onSelect: (rate) {
        LoggerService().debug('[Player] Velocidad: $rate');
        player.setRate(rate);
        _rate.value = rate;
      },
    );
  }

  /// What the Down key of a TV remote offers.
  List<(String, VoidCallback)> get _tvOptions => [
        if (_qualities.value.length > 1) ('Calidad', _showQualitySelection),
        if (!widget.isLive) ('Velocidad', _showSpeedSelection),
      ];

  void _showTvOptions() {
    final options = _tvOptions;
    if (options.length < 2) {
      options.firstOrNull?.$2();
      return;
    }
    _showSelectionDialog<(String, VoidCallback)>(
      title: 'Opciones',
      items: options,
      labelOf: (option, _) => option.$1,
      onSelect: (option) => option.$2(),
    );
  }

  void _showSubtitleSelection() {
    // mpv's list always starts with "auto" and "no".
    final own = player.state.tracks.subtitle.where((t) => t != SubtitleTrack.auto() && t != SubtitleTrack.no());
    final subtitles = [SubtitleTrack.no(), ...own];
    _showSelectionDialog<SubtitleTrack>(
      title: 'Subtítulos',
      items: subtitles,
      selected: player.state.track.subtitle,
      labelOf: (track, index) {
        if (track == SubtitleTrack.no()) return 'Desactivar';
        final lang = track.language?.toLowerCase();
        if (lang == 'es' || lang == 'spa') return 'Español';
        if (lang == 'en' || lang == 'eng') return 'Inglés';
        return track.title ?? track.language ?? 'Pista $index';
      },
      onSelect: (track) {
        _subtitle = track;
        player.setSubtitleTrack(track);
      },
    );
  }

  // Shared list dialog. The current option gets autofocus so that on a TV the
  // first OK press selects it instead of just moving focus into the dialog.
  Future<void> _showSelectionDialog<T>({
    required String title,
    required List<T> items,
    T? selected,
    required String Function(T item, int index) labelOf,
    required void Function(T item) onSelect,
  }) {
    final selectedIndex = selected == null ? -1 : items.indexOf(selected);
    final focusIndex = selectedIndex >= 0 ? selectedIndex : 0;

    return showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.grey[900],
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: SizedBox(
          width: 360,
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: items.length,
            itemBuilder: (_, index) {
              final isSelected = index == selectedIndex;
              return ListTile(
                autofocus: index == focusIndex,
                selected: isSelected,
                selectedColor: Colors.orange,
                textColor: Colors.white,
                leading: isSelected ? const Icon(Icons.check, color: Colors.orange, size: 16) : null,
                title: Text(labelOf(items[index], index)),
                onTap: () {
                  Navigator.pop(dialogContext); // First: the choice may open another dialog.
                  onSelect(items[index]);
                },
              );
            },
          ),
        ),
      ),
    ).then((_) => _restoreVideoFocus());
  }

  void _restoreVideoFocus() {
    if (!mounted || _isTv != true) return;
    // Not while another dialog has taken its place.
    if (ModalRoute.of(context)?.isCurrent ?? true) _videoFocusNode.requestFocus();
  }

  // ---------------------------------------------------------------------------
  // Android TV remote controls
  // ---------------------------------------------------------------------------

  bool _isSelectKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.select ||
      key == LogicalKeyboardKey.enter ||
      key == LogicalKeyboardKey.numpadEnter ||
      key == LogicalKeyboardKey.gameButtonA;

  bool _isSeekKey(LogicalKeyboardKey key) =>
      key == LogicalKeyboardKey.arrowLeft ||
      key == LogicalKeyboardKey.arrowRight ||
      key == LogicalKeyboardKey.mediaRewind ||
      key == LogicalKeyboardKey.mediaFastForward;

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;

    if (event is KeyUpEvent) {
      if (_isSeekKey(key)) _seekRepeats = 0;
      return KeyEventResult.ignored;
    }

    // Playback finished: OK returns right away, Back also works (system pop).
    if (_isEnding) {
      if (event is KeyDownEvent && (_isSelectKey(key) || key == LogicalKeyboardKey.space)) {
        _exitPlayer();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }

    // Holding left/right repeats (and accelerates); everything else is once per press.
    if (_isSeekKey(key)) {
      if (widget.isLive) return KeyEventResult.handled; // Nothing to seek in a live stream
      final forward = key == LogicalKeyboardKey.arrowRight || key == LogicalKeyboardKey.mediaFastForward;
      _seekBy(forward);
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent) {
      // Swallow repeats of keys we own so they don't trigger focus traversal.
      return _isSelectKey(key) || key == LogicalKeyboardKey.space ? KeyEventResult.handled : KeyEventResult.ignored;
    }

    if (_isSelectKey(key) ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.mediaPlayPause) {
      player.playOrPause();
      _showOverlay();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPlay) {
      player.play();
      _showOverlay();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaPause) {
      player.pause();
      _showOverlay();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      // First press reveals the bar; once visible, Up = subtitles, Down = quality and speed.
      if (!_overlayVisible) {
        _showOverlay();
      } else if (key == LogicalKeyboardKey.arrowUp) {
        _showSubtitleSelection();
      } else {
        _showTvOptions();
      }
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.contextMenu) {
      _showSubtitleSelection();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _showOverlay() {
    if (!_overlayVisible && mounted) setState(() => _overlayVisible = true);
    _scheduleOverlayHide();
  }

  void _scheduleOverlayHide() {
    _overlayTimer?.cancel();
    _overlayTimer = Timer(_overlayHideDelay, () {
      if (!mounted || _isEnding) return;
      // Stay visible while loading/paused or while a seek is pending; check again later.
      if (!player.state.playing || _pendingSeek != null) {
        _scheduleOverlayHide();
        return;
      }
      setState(() => _overlayVisible = false);
    });
  }

  // 10 s per tap; holding the key accelerates. The real seek is debounced so
  // we don't flood the HLS stream with requests while the key is held down.
  void _seekBy(bool forward) {
    _seekRepeats++;
    final step = _seekRepeats < 8
        ? 10
        : _seekRepeats < 20
            ? 30
            : 60;
    final duration = player.state.duration;
    final base = _pendingSeek ?? player.state.position;
    var target = base + Duration(seconds: forward ? step : -step);
    if (target < Duration.zero) target = Duration.zero;
    // Stay just short of the end so seeking doesn't trigger "completed" by accident.
    final max = duration - const Duration(seconds: 1);
    if (duration > Duration.zero && target > max) target = max < Duration.zero ? Duration.zero : max;

    setState(() => _pendingSeek = target);
    _showOverlay();

    _seekDebounce?.cancel();
    _seekDebounce = Timer(const Duration(milliseconds: 400), () async {
      final t = _pendingSeek;
      if (t == null) return;
      await player.seek(t);
      if (!mounted) return;
      setState(() => _pendingSeek = null);
      _showOverlay();
    });
  }

  // ---------------------------------------------------------------------------
  // End of playback: no frozen last frame, 5 s countdown, back to the list
  // ---------------------------------------------------------------------------

  void _onPlaybackCompleted() {
    if (_isEnding || !mounted) return;
    // Ignore spurious "completed" before the stream has loaded.
    if (player.state.duration <= Duration.zero) return;

    _saveProgressTimer?.cancel();
    _seekDebounce?.cancel();
    _overlayTimer?.cancel();
    SharedPreferences.getInstance().then((p) => p.remove('progress_${widget.episodeId}'));

    // In the floating window there is no list to go back to: close it.
    if (_pip.active.value) {
      _isEnding = true;
      _pip.close();
      _exitPlayer();
      return;
    }

    setState(() {
      _isEnding = true;
      _pendingSeek = null;
      _overlayVisible = false;
      _endCountdown = _endCountdownSeconds;
    });
    _updatePip();

    _endTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_endCountdown <= 1) {
        timer.cancel();
        _exitPlayer();
      } else {
        setState(() => _endCountdown--);
      }
    });
  }

  void _exitPlayer() {
    _endTimer?.cancel();
    if (!mounted) return;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    // Close any open dialog (quality, subtitles...) first, then leave the player.
    if (route != null) navigator.popUntil((r) => r == route);
    navigator.pop();
  }

  // ---------------------------------------------------------------------------
  // Touch and mouse controls
  // ---------------------------------------------------------------------------

  List<Widget> get _topBar => [
        const BackButton(color: Colors.white),
        const SizedBox(width: 8),
        // Takes the room left, so a long title is cut instead of overflowing.
        Expanded(
          child: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
          ),
        ),
      ];

  /// Shows the current speed, highlighted when it is not the normal one.
  Widget get _speedButton => widget.isLive
      ? const SizedBox.shrink()
      : ValueListenableBuilder(
          valueListenable: _rate,
          builder: (_, rate, _) => IconButton(
            icon: Text(
              rate == 1 ? '1×' : formatRate(rate),
              style: TextStyle(
                color: rate == 1 ? Colors.white : Colors.orange,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
            ),
            tooltip: 'Velocidad',
            onPressed: _showSpeedSelection,
          ),
        );

  Widget get _pipButton => ValueListenableBuilder(
        valueListenable: _pipAllowed,
        builder: (_, allowed, _) => allowed
            ? IconButton(
                icon: const Icon(Icons.picture_in_picture_alt, color: Colors.white),
                tooltip: 'Ventana flotante',
                onPressed: _enterPip,
              )
            : const SizedBox.shrink(),
      );

  /// None in the floating window: the system adds its own there.
  Widget _touchControls(VideoState state) => ValueListenableBuilder(
        valueListenable: _pip.active,
        builder: (_, inWindow, _) => inWindow ? const SizedBox.shrink() : AdaptiveVideoControls(state),
      );

  List<Widget> get _trackButtons => [
        ValueListenableBuilder(
          valueListenable: _qualities,
          builder: (_, qualities, _) => qualities.length < 2
              ? const SizedBox.shrink()
              : IconButton(
                  icon: const Icon(Icons.high_quality, color: Colors.white),
                  tooltip: 'Calidad',
                  onPressed: _showQualitySelection,
                ),
        ),
        IconButton(
          icon: const Icon(Icons.subtitles, color: Colors.white),
          tooltip: 'Subtítulos',
          onPressed: _showSubtitleSelection,
        ),
      ];

  /// [padding] keeps them off the status and gesture bars. In full screen
  /// media_kit takes care of it.
  ///
  /// [seekBarOffset] is how far the seek bar is from the bottom. At the very
  /// edge it is hard to see, and dragging it triggers the system gestures.
  MaterialVideoControlsThemeData _mobileControls({EdgeInsets? padding, required double seekBarOffset}) {
    const touchArea = 36.0;
    return MaterialVideoControlsThemeData(
      padding: padding,
      seekOnDoubleTap: !widget.isLive,
      displaySeekBar: !widget.isLive,
      seekBarMargin: EdgeInsets.fromLTRB(24, 0, 24, seekBarOffset - touchArea / 2),
      seekBarContainerHeight: touchArea,
      seekBarAlignment: Alignment.center,
      seekBarHeight: 4,
      seekBarThumbSize: 16,
      seekBarColor: Colors.white38,
      seekBarPositionColor: Colors.orange,
      seekBarThumbColor: Colors.orange,
      topButtonBar: [..._topBar, _pipButton],
      // Right above the touch area of the seek bar.
      bottomButtonBarMargin: EdgeInsets.fromLTRB(12, 0, 12, seekBarOffset + touchArea / 2 - 4),
      bottomButtonBar: [
        // A phone held upright has no room for it, and there is another in the middle.
        Builder(
          builder: (context) => MediaQuery.sizeOf(context).width < 480
              ? const SizedBox(width: 12)
              : const MaterialPlayOrPauseButton(),
        ),
        Expanded(
          child: widget.isLive
              ? const SizedBox.shrink()
              : const FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: MaterialPositionIndicator(),
                ),
        ),
        _speedButton,
        ..._trackButtons,
        const MaterialFullscreenButton(),
      ],
    );
  }

  MaterialDesktopVideoControlsThemeData get _desktopControls => MaterialDesktopVideoControlsThemeData(
        seekBarPositionColor: Colors.orange,
        seekBarThumbColor: Colors.orange,
        displaySeekBar: !widget.isLive,
        topButtonBar: _topBar,
        bottomButtonBar: [
          const MaterialDesktopPlayOrPauseButton(),
          const MaterialDesktopVolumeButton(),
          if (!widget.isLive) const MaterialDesktopPositionIndicator(),
          const Spacer(),
          _speedButton,
          ..._trackButtons,
          const MaterialDesktopFullscreenButton(),
        ],
      );

  @override
  Widget build(BuildContext context) {
    // Still detecting whether this is an Android TV
    if (Platform.isAndroid && _isTv == null) {
      return const Scaffold(backgroundColor: Colors.black);
    }
    final isTv = _isTv ?? false;
    // Determine controls based on platform (TV gets its own D-pad controls)
    final isMobile = (Platform.isAndroid || Platform.isIOS) && !isTv;
    
    final video = Center(
      child: isTv
          ? Video(controller: controller, controls: NoVideoControls)
          : isMobile
              ? MaterialVideoControlsTheme(
                  normal: _mobileControls(padding: MediaQuery.paddingOf(context), seekBarOffset: 20),
                  fullscreen: _mobileControls(seekBarOffset: 40),
                  child: Video(controller: controller, controls: _touchControls),
                )
              : MaterialDesktopVideoControlsTheme(
                  normal: _desktopControls,
                  fullscreen: _desktopControls,
                  child: Video(controller: controller, controls: MaterialDesktopVideoControls),
                ),
    );

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (isTv)
            Focus(
              focusNode: _videoFocusNode,
              autofocus: true,
              onKeyEvent: _onKeyEvent,
              child: video,
            )
          else
            video,
          if (isTv)
            TvPlayerOverlay(
              player: player,
              title: widget.title,
              isLive: widget.isLive,
              options: [for (final (name, _) in _tvOptions) name.toLowerCase()],
              visible: _overlayVisible,
              pendingSeek: _pendingSeek,
            ),
          if (_playbackError != null && !_isEnding) PlayerErrorBanner(_playbackError!),
          if (_isEnding)
            PlayerEndOverlay(title: widget.title, secondsLeft: _endCountdown, isTv: isTv, onExit: _exitPlayer),
        ],
      ),
    );
  }
}
