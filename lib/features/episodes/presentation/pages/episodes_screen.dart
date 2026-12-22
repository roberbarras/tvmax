import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/failures.dart';
import '../../../../core/utils/constants.dart';
import '../../../programs/domain/entities/program.dart';
import '../../domain/entities/episode.dart';
import '../providers/episodes_provider.dart';
import '../../../../core/providers/navigation_provider.dart';
// import '../widgets/episode_detail_dialog.dart'; // To be implemented
import '../../../../features/player/presentation/providers/downloads_provider.dart';
import '../../../../features/player/presentation/pages/video_player_screen.dart';
import '../../../../features/player/presentation/widgets/download_actions.dart';
import '../widgets/availability_banner.dart';
import '../../../../core/utils/m3u8_parser.dart';

class EpisodesScreen extends StatefulWidget {
  final Program program;

  const EpisodesScreen({super.key, required this.program});

  @override
  State<EpisodesScreen> createState() => _EpisodesScreenState();
}

class _EpisodesScreenState extends State<EpisodesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadEpisodes());
  }

  Future<void> _loadEpisodes() async {
    final episodesProvider = context.read<EpisodesProvider>();
    final downloadsProvider = context.read<DownloadsProvider>();
    await Future.wait([
      episodesProvider.fetchEpisodes(widget.program.id, source: widget.program.source),
      downloadsProvider.refresh(), // files may have been deleted since the last check
    ]);
    // Files downloaded by older versions have no entry yet: find them by name.
    await downloadsProvider.adoptExistingFiles(
      programId: widget.program.id,
      programTitle: widget.program.title,
      episodes: episodesProvider.episodes,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.program.title),
      ),
      body: Consumer<EpisodesProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (provider.failure != null) {
             return Center(child: Text(provider.failure!.message));
          }

          if (provider.episodes.isEmpty) {
            return const Center(child: Text('No hay episodios disponibles.'));
          }

          final downloads = context.watch<DownloadsProvider>();

          return ListView.builder(
            itemCount: provider.episodes.length,
            itemBuilder: (context, index) {
              final episode = provider.episodes[index];
              return ListTile(
                autofocus: index == 0,
                leading: Stack(
                  children: [
                    episode.imageUrl != null
                        ? CachedNetworkImage(
                            imageUrl: episode.imageUrl!,
                            width: 100,
                            fit: BoxFit.cover,
                            // Optimize memory: Decode only to 300px width (landscape thumbnail)
                            memCacheWidth: 300,
                            placeholder: (context, url) => Container(color: Colors.grey),
                            errorWidget: (context, url, err) => const Icon(Icons.error),
                          )
                        : const SizedBox(
                            width: 100,
                            height: 56, // Approx standard list tile image height
                            child: Icon(Icons.movie),
                          ),
                    // Availability Banner for this episode
                    if (provider.episodeAvailability.containsKey(episode.id))
                         Positioned(
                           top: 0,
                           right: 0, 
                           child: _buildAvailabilityBanner(provider.episodeAvailability[episode.id]),
                         ),
                    if (downloads.isDownloaded(episode.id))
                      const Positioned(
                        top: 0,
                        left: 0,
                        child: AvailabilityBanner(
                          text: 'DESCARGADO',
                          color: Color(0xFF1565C0),
                          corner: BannerCorner.topLeft,
                          size: 56,
                        ),
                      )
                    else if (downloads.isDownloading(episode.id))
                      const Positioned(
                        top: 0,
                        left: 0,
                        child: AvailabilityBanner(
                          text: 'DESCARGANDO',
                          color: Color(0xFF546E7A),
                          corner: BannerCorner.topLeft,
                          size: 56,
                        ),
                      ),
                  ],
                ),
                title: Text(episode.title),
                subtitle: Text(episode.description, maxLines: 2, overflow: TextOverflow.ellipsis),
                onTap: () {
                   if (episode.drmProtected ||
                       provider.episodeAvailability[episode.id] == EpisodesProvider.drmProtectedStatus) {
                     _showDrmProtectedDialog(context);
                     return;
                   }
                   // Show dialog
                   _showEpisodeOptions(context, episode);
                },
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildAvailabilityBanner(int? statusCode) {
    if (statusCode == null) return const SizedBox.shrink();

    String text;
    Color color;

    if (statusCode == 200) {
      text = 'OK';
      color = Colors.green;
    } else if (statusCode == EpisodesProvider.drmProtectedStatus) {
      text = 'PROTEGIDO';
      color = Colors.blueGrey;
    } else if (statusCode == 403 || statusCode == 401) {
      text = 'PREMIUM';
      color = Colors.red;
    } else if (statusCode == 404) {
      text = 'NO DISP.';
      color = Colors.red;
    } else {
      text = 'ERR $statusCode';
      color = Colors.orange;
    }
    
    return AvailabilityBanner(text: text, color: color);
  }

  void _showEpisodeOptions(BuildContext context, Episode episode) {
    // Capture providers from the valid context BEFORE showing the dialog
    final episodesProvider = Provider.of<EpisodesProvider>(context, listen: false);
    final downloadsProvider = Provider.of<DownloadsProvider>(context, listen: false);
    final download = downloadsProvider.downloadFor(episode.id);
    final downloaded = downloadsProvider.isDownloaded(episode.id);
    final downloading = download?.isActive ?? false;

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(episode.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
             Text(episode.description),
             if (downloaded) ...[
               const SizedBox(height: 16),
               const Row(
                 children: [
                   Icon(Icons.download_done, color: Color(0xFF42A5F5)),
                   SizedBox(width: 8),
                   Expanded(child: Text('Descargado: se reproducirá desde el fichero.')),
                 ],
               ),
             ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cerrar'),
          ),
          if (downloaded) ...[
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                confirmDeleteDownload(context, downloadsProvider, download!);
              },
              style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
              child: const Text('Borrar descarga'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(dialogContext);
                _playVideoInternal(context, episode, episodesProvider, online: true);
              },
              child: const Text('Ver online'),
            ),
          ],
          ElevatedButton(
            autofocus: true,
            onPressed: () {
               Navigator.pop(dialogContext);
               _playVideoInternal(context, episode, episodesProvider);
            },
            child: const Text('Ver Ahora'),
          ),
          if (!downloaded)
            ElevatedButton(
               onPressed: downloading
                   ? null
                   : () {
                       Navigator.pop(dialogContext);
                       // We use the captured providers here
                       // ERROR FIX: Use 'context' (parent) not 'dialogContext' because dialog is popped
                       _startDownloadWithProvider(context, episode, episodesProvider, downloadsProvider);
                     },
               child: Text(downloading ? 'Descargando...' : 'Descargar'),
            )
        ],
      ),
    );
  }

  /// Plays the downloaded file when there is one, otherwise (or with
  /// [online]) streams the episode.
  Future<void> _playVideoInternal(
    BuildContext context,
    Episode episode,
    EpisodesProvider episodesProvider, {
    bool online = false,
  }) async {
    final downloadsProvider = context.read<DownloadsProvider>();
    final download = downloadsProvider.downloadFor(episode.id);
    if (!online && download != null && downloadsProvider.isDownloaded(episode.id)) {
      if (await playDownloadedFile(context, downloadsProvider, download)) return;
      // The file was deleted meanwhile: stream it instead.
    }
    if (!context.mounted) return;

    try {
      final url = await episodesProvider.fetchStreamingUrl(episode.id, source: episode.source);
      
      if (url != null) {
         if (!context.mounted) return;
         Navigator.push(
           context,
           MaterialPageRoute(
             builder: (_) => VideoPlayerScreen(
                url: url, 
                title: episode.title,
                episodeId: episode.id,
                source: episode.source,
             ),
           ),
         );
      } else if (context.mounted) {
        _showPlaybackFailure(context, episodesProvider.playbackFailure);
      }
    } catch (e) {
      print('Error playing video: $e');
    }
  }

  void _showPlaybackFailure(BuildContext context, Failure? failure) {
    if (failure is DrmProtectedFailure) {
      _showDrmProtectedDialog(context);
    } else if (failure is PremiumContentFailure) {
      _showPremiumErrorDialog(context);
    } else if (failure != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: ${failure.message}')),
      );
    }
  }

  // TVMax never plays or works around DRM: the episode is listed but skipped.
  void _showDrmProtectedDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Contenido protegido'),
        content: const Text(
          'Este vídeo está protegido con DRM y no está disponible en TVMax.\n\n'
          'Prueba con otro episodio.'
        ),
        actions: [
          TextButton(
            autofocus: true,
            onPressed: () => Navigator.pop(context),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  void _showPremiumErrorDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Contenido Premium'),
        content: const Text(
          'Este contenido no está disponible con tu suscripción actual (o falta la cookie).\n\n'
          'Intenta actualizar tu cookie en Ajustes o prueba con contenido gratuito (últimos episodios).'
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Entendido'),
          ),
          TextButton(
             onPressed: () {
               Navigator.pop(context);
               context.read<NavigationProvider>().setTab(AppTab.settings);
               Navigator.popUntil(context, (route) => route.isFirst);
             },
             child: const Text('Ir a Ajustes'),
          )
        ],
      ),
    );
  }

  Future<void> _startDownloadWithProvider(
      BuildContext context, 
      Episode episode, 
      EpisodesProvider episodesProvider, 
      DownloadsProvider downloadsProvider
  ) async {
      try {
        final url = await episodesProvider.fetchStreamingUrl(episode.id, source: episode.source);
        
        if (url == null) {
           if (context.mounted) _showPlaybackFailure(context, episodesProvider.playbackFailure);
        } else {
           // 1. Fetch Qualities
           if (!context.mounted) return;
           
           // Show loading indicator
           showDialog(
             context: context,
             barrierDismissible: false,
             builder: (_) => const Center(child: CircularProgressIndicator()),
           );
           
           // Atresplayer playlists are fetched without headers, as before.
           final qualities = await M3u8QualityParser.getQualities(
             url,
             headers: episode.source == ContentSource.rtve ? AppConstants.rtveHeaders : null,
           );
           
           if (!context.mounted) return;
           Navigator.pop(context); // Dismiss loading
           
           if (qualities.isNotEmpty) {
              // 2. Show Selection Dialog
              _showQualitySelectionDialog(context, episode, qualities, downloadsProvider);
           } else {
              // Fallback to master URL if no qualities found (or not master playlist)
              _triggerDownload(context, episode, url, "Auto", downloadsProvider);
           }
        }
      } catch (e) {
        print('Error starting download: $e');
      }
  }

  void _showQualitySelectionDialog(
      BuildContext context, 
      Episode episode, 
      List<VideoQuality> qualities, 
      DownloadsProvider downloadsProvider
  ) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: Colors.grey[900],
          title: const Text('Seleccionar Calidad', style: TextStyle(color: Colors.white)),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: qualities.length,
              itemBuilder: (context, index) {
                final q = qualities[index];
                return ListTile(
                  autofocus: index == 0,
                  title: Text(q.label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                  subtitle: Text(q.description, style: const TextStyle(color: Colors.white70)),
                  trailing: const Icon(Icons.download, color: Colors.orange),
                  onTap: () {
                     Navigator.pop(context);
                     _triggerDownload(context, episode, q.url, q.label, downloadsProvider, audioUrl: q.audioUrl);
                  },
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      );
  }

  void _triggerDownload(BuildContext context, Episode episode, String url, String qualityLabel, DownloadsProvider provider, {String? audioUrl}) {
       final fileName = '${widget.program.title} - ${episode.title} [$qualityLabel]';
       provider.addDownload(
         episode.id,
         fileName,
         url,
         audioUrl: audioUrl,
         episodeTitle: episode.title,
         programId: widget.program.id,
         programTitle: widget.program.title,
         source: episode.source,
         imageUrl: episode.imageUrl ?? widget.program.imageUrlHorizontal,
         quality: qualityLabel,
       );
       
       if (mounted) {
         _showDownloadNotification(context, widget.program.title, episode.title);
       }
  }

  void _showDownloadNotification(BuildContext context, String programTitle, String episodeTitle) {
    OverlayEntry? overlayEntry;
    
    overlayEntry = OverlayEntry(
      builder: (context) => Positioned(
        top: 50,
        right: 20,
        child: Material(
          color: Colors.transparent,
          child: Container(
            width: 300,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.grey[900],
              borderRadius: BorderRadius.circular(8),
              boxShadow: const [BoxShadow(blurRadius: 10, color: Colors.black45)],
              border: Border.all(color: Colors.orange, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: const [
                    Icon(Icons.download_rounded, color: Colors.orange),
                    SizedBox(width: 8),
                    Text('Descarga iniciada', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white)),
                  ],
                ),
                const SizedBox(height: 8),
                Text('$programTitle\n$episodeTitle', style: const TextStyle(color: Colors.white70, fontSize: 12)),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () {
                      overlayEntry?.remove();
                      // Navigate to Downloads tab
                      context.read<NavigationProvider>().setTab(AppTab.downloads);
                      Navigator.popUntil(context, (route) => route.isFirst);
                    },
                    child: const Text('VER DESCARGAS'),
                  ),
                )
              ],
            ),
          ),
        ),
      ),
    );

    // Insert overlay
    Overlay.of(context).insert(overlayEntry);

    // Remove after 4 seconds
    Future.delayed(const Duration(seconds: 4), () {
      if (overlayEntry?.mounted ?? false) {
        overlayEntry?.remove();
      }
    });
  }
}
