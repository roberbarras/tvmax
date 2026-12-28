import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/presentation/widgets/tv_focus_wrapper.dart';
import '../../../../core/utils/logger_service.dart';
import '../../../../injection_container.dart';
import '../../../player/presentation/pages/video_player_screen.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../data/live_service.dart';

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  String? _loadingChannelId;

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
    'mtmad-24h': Color(0xFF00838F),
  };

  Future<void> _open(LiveChannel channel) async {
    if (_loadingChannelId != null) return; // Ignore extra OK presses while loading
    setState(() => _loadingChannelId = channel.id);

    try {
      final stream = await sl<LiveService>().getStream(channel);
      if (!mounted) return;
      final onAir = stream.programTitle;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => VideoPlayerScreen(
            url: stream.url,
            title: onAir == null || onAir.isEmpty ? channel.name : '${channel.name} · $onAir',
            episodeId: 'live_${channel.id}',
            isLive: true,
            source: channel.source,
          ),
        ),
      );
    } catch (e) {
      LoggerService().error('[Live] No se pudo abrir ${channel.name}', e);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_messageFor(e, channel.name))));
    } finally {
      if (mounted) setState(() => _loadingChannelId = null);
    }
  }

  static String _messageFor(Object error, String channel) => switch (error) {
        DrmProtectedException() => 'El directo de $channel es contenido protegido, no disponible.',
        ServerException(statusCode: 403 || 404) => 'El directo de $channel no está disponible (¿fuera de España?).',
        _ => 'No se pudo abrir el directo de $channel. Inténtalo de nuevo.',
      };

  @override
  Widget build(BuildContext context) {
    final sources = context.select<SettingsProvider, Set<ContentSource>>((s) => s.enabledSources);
    final channels = LiveService.channels.where((c) => sources.contains(c.source)).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Directo')),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 340,
          childAspectRatio: 16 / 9,
          crossAxisSpacing: 16,
          mainAxisSpacing: 16,
        ),
        itemCount: channels.length,
        itemBuilder: (context, index) {
          final channel = channels[index];
          return _ChannelCard(
            key: ValueKey(channel.id),
            channel: channel,
            color: _brandColors[channel.id] ?? Colors.orange,
            loading: _loadingChannelId == channel.id,
            onTap: () => _open(channel),
          );
        },
      ),
    );
  }
}

class _ChannelCard extends StatelessWidget {
  final LiveChannel channel;
  final Color color;
  final bool loading;
  final VoidCallback onTap;

  const _ChannelCard({
    super.key,
    required this.channel,
    required this.color,
    required this.loading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusWrapper(
      onTap: onTap,
      semanticLabel: '${channel.name}, en directo',
      child: Card(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [color, Color.lerp(color, Colors.black, 0.45)!],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  // Shrinks instead of overflowing on two-column phones.
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: loading
                        ? const CircularProgressIndicator(color: Colors.white)
                        : Text(
                            channel.name,
                            style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold),
                          ),
                  ),
                ),
                const Align(
                  alignment: Alignment.bottomLeft,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      children: [
                        Icon(Icons.circle, size: 9, color: Colors.white),
                        SizedBox(width: 6),
                        Text('EN DIRECTO',
                            style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
