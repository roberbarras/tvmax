import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/presentation/layout.dart';
import '../../../../core/providers/navigation_provider.dart';
import '../../../../core/utils/logger_service.dart';
import '../../../../injection_container.dart';
import '../../../player/presentation/pages/video_player_screen.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../data/live_service.dart';
import '../providers/live_guide_provider.dart';
import '../widgets/channel_card.dart';

class LiveScreen extends StatefulWidget {
  const LiveScreen({super.key});

  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> {
  String? _loadingChannelId;

  final _guide = sl<LiveGuideProvider>();
  late final Timer _timer;
  late final AppLifecycleListener _lifecycle;
  bool _visible = false;
  Set<ContentSource> _sources = const {};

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
      if (mounted) {
        setState(() => _loadingChannelId = null);
        _refresh(); // Something else may be on after watching for a while.
      }
    }
  }

  static String _messageFor(Object error, String channel) => switch (error) {
        DrmProtectedException() => 'El directo de $channel es contenido protegido, no disponible.',
        ServerException(statusCode: 403 || 404) => 'El directo de $channel no está disponible (¿fuera de España?).',
        _ => 'No se pudo abrir el directo de $channel. Inténtalo de nuevo.',
      };

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      _guide.tick();
      _refresh();
    });
    _lifecycle = AppLifecycleListener(onResume: _refresh);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = context.watch<NavigationProvider>().currentTab == AppTab.live;
    _sources = context.watch<SettingsProvider>().enabledSources;
    _refresh();
  }

  @override
  void dispose() {
    _timer.cancel();
    _lifecycle.dispose();
    _guide.dispose();
    super.dispose();
  }

  /// Only while someone is looking: not from another tab, behind the player or
  /// with the app in the background.
  void _refresh() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (!_visible || (state != null && state != AppLifecycleState.resumed)) return;
    if (ModalRoute.of(context)?.isCurrent == false) return;
    _guide.refresh(_sources);
  }

  @override
  Widget build(BuildContext context) {
    final channels = LiveService.channels.where((c) => _sources.contains(c.source)).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ahora en directo'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Actualizar',
            onPressed: () => _guide.refresh(_sources, force: true),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _guide.refresh(_sources, force: true),
        child: LayoutBuilder(
          builder: (context, constraints) => ListenableBuilder(
            listenable: _guide,
            builder: (context, _) => _channelList(channels, rows: constraints.maxWidth < Breakpoints.compact),
          ),
        ),
      ),
    );
  }

  Widget _channelList(List<LiveChannel> channels, {required bool rows}) {
    ChannelCard card(int index) => ChannelCard(
          key: ValueKey(channels[index].id),
          channel: channels[index],
          program: _guide.programOn(channels[index].id),
          loading: _loadingChannelId == channels[index].id,
          row: rows,
          onTap: () => _open(channels[index]),
        );
    if (rows) {
      return ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
        itemCount: channels.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, index) => card(index),
      );
    }
    return GridView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 360,
        childAspectRatio: 16 / 9,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
      ),
      itemCount: channels.length,
      itemBuilder: (_, index) => card(index),
    );
  }
}
