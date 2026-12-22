import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

String formatPosition(Duration position) {
  final d = position.isNegative ? Duration.zero : position;
  String two(int n) => n.toString().padLeft(2, '0');
  final time = '${two(d.inMinutes.remainder(60))}:${two(d.inSeconds.remainder(60))}';
  return d.inHours > 0 ? '${two(d.inHours)}:$time' : time;
}

/// "Normal", "1,25×"…
String formatRate(double rate) =>
    rate == 1 ? 'Normal' : '${rate.toString().replaceFirst(RegExp(r'\.0$'), '').replaceFirst('.', ',')}×';

/// Title, progress and key hints for Android TV. Only shows things: the keys
/// are handled by the player screen.
class TvPlayerOverlay extends StatelessWidget {
  final Player player;
  final String title;
  final bool isLive;

  /// What the Down key offers: "calidad", "velocidad"…
  final List<String> options;
  final bool visible;

  /// Position the user is seeking to, shown before the video gets there.
  final Duration? pendingSeek;

  const TvPlayerOverlay({
    super.key,
    required this.player,
    required this.title,
    required this.isLive,
    required this.options,
    required this.visible,
    required this.pendingSeek,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Spinner while buffering (always visible so a stalled stream is obvious)
            Center(
              child: StreamBuilder<bool>(
                stream: player.stream.buffering,
                initialData: player.state.buffering,
                builder: (_, snap) => (snap.data ?? false)
                    ? const CircularProgressIndicator(color: Colors.orange)
                    : const SizedBox.shrink(),
              ),
            ),
            AnimatedOpacity(
              opacity: visible ? 1 : 0,
              duration: const Duration(milliseconds: 200),
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.black87, Colors.transparent, Colors.transparent, Colors.black87],
                    stops: [0, 0.25, 0.65, 1],
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(48, 32, 48, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    Expanded(
                      child: Center(
                        child: StreamBuilder<bool>(
                          stream: player.stream.playing,
                          initialData: player.state.playing,
                          builder: (_, snap) => (snap.data ?? false)
                              ? const SizedBox.shrink()
                              : const Icon(Icons.pause_circle_filled, size: 96, color: Colors.white70),
                        ),
                      ),
                    ),
                    if (isLive)
                      const Row(
                        children: [
                          Icon(Icons.circle, size: 12, color: Colors.red),
                          SizedBox(width: 8),
                          Text('EN DIRECTO', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                        ],
                      )
                    else
                    StreamBuilder<Duration>(
                      stream: player.stream.duration,
                      initialData: player.state.duration,
                      builder: (_, durSnap) {
                        final duration = durSnap.data ?? Duration.zero;
                        return StreamBuilder<Duration>(
                          stream: player.stream.position,
                          initialData: player.state.position,
                          builder: (_, posSnap) {
                            final position = pendingSeek ?? posSnap.data ?? Duration.zero;
                            final progress = duration.inMilliseconds > 0
                                ? (position.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0)
                                : 0.0;
                            return Row(
                              children: [
                                StreamBuilder<bool>(
                                  stream: player.stream.playing,
                                  initialData: player.state.playing,
                                  builder: (_, snap) => Icon(
                                    (snap.data ?? false) ? Icons.play_arrow : Icons.pause,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(formatPosition(position), style: const TextStyle(color: Colors.white)),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: LinearProgressIndicator(
                                    value: progress.toDouble(),
                                    minHeight: 6,
                                    backgroundColor: Colors.white24,
                                    valueColor: const AlwaysStoppedAnimation(Colors.orange),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Text(formatPosition(duration), style: const TextStyle(color: Colors.white)),
                              ],
                            );
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    Text(
                      [
                        'OK: pausa / reanudar',
                        if (!isLive) '◀ ▶: -10 s / +10 s (mantén para ir más rápido)',
                        '▲: subtítulos',
                        if (options.isNotEmpty) '▼: ${options.join(' y ')}',
                      ].join('    '),
                      style: const TextStyle(color: Colors.white54, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class PlayerErrorBanner extends StatelessWidget {
  final String message;

  const PlayerErrorBanner(this.message, {super.key});

  @override
  Widget build(BuildContext context) => Positioned(
        // Below the back button, which has to stay reachable.
        top: 64 + MediaQuery.paddingOf(context).top,
        left: 24,
        right: 24,
        child: IgnorePointer(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.red[900], borderRadius: BorderRadius.circular(8)),
            child: Row(
              children: [
                const Icon(Icons.error_outline, color: Colors.white),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    message,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Shown when the video ends: covers the frozen last frame and counts down.
class PlayerEndOverlay extends StatelessWidget {
  final String title;
  final int secondsLeft;
  final bool isTv;
  final VoidCallback onExit;

  const PlayerEndOverlay({
    super.key,
    required this.title,
    required this.secondsLeft,
    required this.isTv,
    required this.onExit,
  });

  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: GestureDetector(
          onTap: onExit,
          child: ColoredBox(
            color: Colors.black,
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.check_circle_outline, size: 72, color: Colors.orange),
                    const SizedBox(height: 16),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Volviendo al listado en $secondsLeft s…',
                      style: const TextStyle(color: Colors.white70, fontSize: 18),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      isTv ? 'Pulsa OK para volver ahora' : 'Toca la pantalla para volver ahora',
                      style: const TextStyle(color: Colors.white54),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
