import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../../../core/presentation/theme/app_theme.dart';
import '../../../../core/presentation/widgets/tv_focus_wrapper.dart';
import '../../data/live_guide_service.dart';
import '../../data/live_service.dart';

/// A live channel with what it is showing now. As a [row] the texts go beside
/// the image, which reads better on a phone; otherwise they go over it.
class ChannelCard extends StatelessWidget {
  final LiveChannel channel;
  final LiveProgram? program;
  final bool loading;
  final bool row;
  final VoidCallback onTap;

  const ChannelCard({
    super.key,
    required this.channel,
    required this.program,
    required this.loading,
    required this.onTap,
    this.row = false,
  });

  static const _brandColors = {
    '5a6a165a7ed1a834493ebf6a': Color(0xFFE65100), // Antena 3
    '5a6a172c7ed1a834493ebf6b': Color(0xFFAD1457), // laSexta
    '1688877': Color(0xFFB71C1C), // La 1
    '1688885': Color(0xFF00695C), // La 2
    '1712295': Color(0xFF43A047), // Teledeporte
    '1694255': Color(0xFFC62828), // 24h
    '5466990': Color(0xFF6A1B9A), // Clan
    'telecinco': Color(0xFF00A651),
    'cuatro': Color(0xFF0288D1),
    'energy': Color(0xFFAB47BC),
    'fdf': Color(0xFFEF6C00),
    'divinity': Color(0xFF5E35B1),
    'boing': Color(0xFFFFB300),
    'bemad': Color(0xFFD81B60),
    'mitele-comedia': Color(0xFF00796B),
    'mitele-top-series': Color(0xFF3949AB),
    'mitele-en-la-calle': Color(0xFF6D4C41),
    'mitele-viajes': Color(0xFF558B2F),
    'mtmad-24h': Color(0xFF00838F),
  };

  Color get _color => _brandColors[channel.id] ?? AppColors.neutral;

  static String? _endsAt(BuildContext context, LiveProgram? program) {
    final end = program?.end;
    if (end == null) return null;
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(end), alwaysUse24HourFormat: true);
    return 'Hasta las $time';
  }

  @override
  Widget build(BuildContext context) {
    final title = program?.title;
    final endsAt = _endsAt(context, program);
    return TvFocusWrapper(
      onTap: onTap,
      scaleFactor: row ? 1.01 : 1.04,
      semanticLabel: [
        '${channel.name}, en directo',
        ?title,
        ?endsAt,
        if (loading) 'abriendo',
      ].join('. '),
      child: Card(child: row ? _row(context, title, endsAt) : _tile(context, title, endsAt)),
    );
  }

  /// The image takes the height of the texts when they need more than it does.
  Widget _row(BuildContext context, String? title, String? endsAt) => LayoutBuilder(
        builder: (context, constraints) {
          final imageWidth = (constraints.maxWidth * 0.42).clamp(110.0, 200.0);
          return Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned(top: 0, bottom: 0, left: 0, width: imageWidth, child: _picture(showName: false)),
              Positioned(bottom: 0, left: 0, width: imageWidth, child: _progressBar()),
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: imageWidth * 9 / 16),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(imageWidth + 12, 8, 12, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _ChannelName(channel.name, color: _color),
                      const SizedBox(height: 6),
                      ..._texts(title, endsAt),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      );

  Widget _tile(BuildContext context, String? title, String? endsAt) => Stack(
        fit: StackFit.expand,
        children: [
          _picture(showName: program?.imageUrl == null),
          if (program?.imageUrl != null)
            Positioned(top: 10, left: 10, right: 10, child: _ChannelName(channel.name, color: _color)),
          if (title != null || endsAt != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [Color(0xF0000000), Color(0xB0000000), Colors.transparent],
                    stops: [0, 0.6, 1],
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 32, 12, 12),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: _texts(title, endsAt),
                  ),
                ),
              ),
            ),
          Positioned(left: 0, right: 0, bottom: 0, child: _progressBar()),
        ],
      );

  List<Widget> _texts(String? title, String? endsAt) => [
        Text(
          title ?? 'En directo',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: title == null ? Colors.white70 : Colors.white,
            fontSize: 15,
            height: 1.2,
            fontWeight: title == null ? FontWeight.w400 : FontWeight.w600,
          ),
        ),
        if (endsAt != null) ...[
          const SizedBox(height: 3),
          Text(
            endsAt,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ];

  /// How much of the programme has gone by.
  Widget _progressBar() => switch (program?.progress(DateTime.now())) {
        null => const SizedBox.shrink(),
        final progress => LinearProgressIndicator(value: progress, minHeight: 3, backgroundColor: Colors.white30),
      };

  /// What is on. Without an image it is the color of the channel, with its
  /// name if [showName].
  Widget _picture({required bool showName}) => Stack(
          fit: StackFit.expand,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [_color, Color.lerp(_color, Colors.black, 0.45)!],
                ),
              ),
              child: showName && !loading
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          channel.name,
                          style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold),
                        ),
                      ),
                    )
                  : null,
            ),
            if (program?.imageUrl case final url?)
              Image(
                // The frames are not worth keeping: in a minute there is another one.
                image: ResizeImage(
                  program!.isFrame ? NetworkImage(url) : CachedNetworkImageProvider(url) as ImageProvider,
                  width: 640,
                  policy: ResizeImagePolicy.fit,
                ),
                fit: BoxFit.cover,
                gaplessPlayback: true,
                frameBuilder: (_, child, frame, wasLoaded) => wasLoaded
                    ? child
                    : AnimatedOpacity(
                        opacity: frame == null ? 0 : 1,
                        duration: const Duration(milliseconds: 200),
                        child: child,
                      ),
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            if (loading)
              const ColoredBox(
                color: Color(0x99000000),
                child: Center(child: CircularProgressIndicator(color: Colors.white)),
              ),
          ],
      );
}

/// Name of the channel over its color: easier to find than small logos.
class _ChannelName extends StatelessWidget {
  final String name;
  final Color color;

  const _ChannelName(this.name, {required this.color});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        heightFactor: 1,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              name,
              style: TextStyle(
                color: ThemeData.estimateBrightnessForColor(color) == Brightness.light ? Colors.black : Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
      );
}
