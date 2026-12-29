import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/presentation/layout.dart';
import '../../../../core/presentation/widgets/adaptive_sheet.dart';
import '../../../../core/providers/navigation_provider.dart';
import '../../../../core/utils/logger_service.dart';
import '../../../../injection_container.dart';
import '../../../player/data/download_paths.dart';
import '../../../player/data/picture_in_picture.dart';
import '../../data/diagnostics_service.dart';
import '../providers/settings_provider.dart';
import '../widgets/diagnostics_section.dart';
import '../widgets/settings_section.dart';

/// Every change is saved at once; there is no "Guardar" button.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const _subtitles = {'off': 'Desactivados', 'es': 'Español', 'en': 'Inglés'};
  static const _qualities = {
    'auto': 'Automática',
    '1080': '1080p',
    '720': '720p',
    '480': '480p (ahorra datos)',
  };

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            SettingsSection(
              title: 'Proveedores',
              children: [
                for (final source in ContentSource.values)
                  SwitchListTile(
                    secondary: const Icon(Icons.tv),
                    title: Text(source.label),
                    subtitle: Text(_describe(source)),
                    value: settings.isSourceEnabled(source),
                    onChanged: (enabled) => _setSource(context, settings, source, enabled),
                  ),
              ],
            ),
            SettingsSection(
              title: 'General',
              children: [
                _ChoiceTile<AppTab>(
                  icon: Icons.home_outlined,
                  title: 'Sección al iniciar',
                  value: settings.defaultSection,
                  options: {
                    for (final tab in AppTab.values)
                      if (tab != AppTab.settings) tab: tab.label,
                  },
                  onChanged: settings.setDefaultSection,
                ),
                _ChoiceTile<String>(
                  icon: Icons.high_quality_outlined,
                  title: 'Calidad de reproducción',
                  value: settings.defaultQuality,
                  options: _qualities,
                  onChanged: settings.setDefaultQuality,
                ),
                _ChoiceTile<String>(
                  icon: Icons.subtitles_outlined,
                  title: 'Subtítulos',
                  value: settings.defaultSubtitleLanguage,
                  options: _subtitles,
                  onChanged: settings.setDefaultSubtitleLanguage,
                ),
                FutureBuilder(
                  future: PictureInPicture.isSupported(),
                  builder: (_, supported) => supported.data != true
                      ? const SizedBox.shrink()
                      : _ChoiceTile<PipMode>(
                          icon: Icons.picture_in_picture_alt_outlined,
                          title: 'Ventana flotante (picture in picture)',
                          value: settings.pipMode,
                          options: {for (final mode in PipMode.values) mode: mode.label},
                          onChanged: settings.setPipMode,
                        ),
                ),
              ],
            ),
            SettingsSection(
              title: 'Descargas',
              children: [
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: const Text('Carpeta de descargas'),
                  subtitle: Text(settings.downloadPath, maxLines: 3, overflow: TextOverflow.ellipsis),
                  onTap: () => _changeFolder(context, settings),
                ),
              ],
            ),
            if (settings.isSourceEnabled(ContentSource.atresplayer))
              SettingsSection(
                title: 'Cuenta de Atresplayer',
                children: [
                  ListTile(
                    leading: Icon(settings.cookie.isEmpty ? Icons.lock_open_outlined : Icons.lock_outlined),
                    title: const Text('Cookie de sesión'),
                    subtitle: Text(settings.cookie.isEmpty
                        ? 'Sin configurar. Solo hace falta para el contenido de tu suscripción.'
                        : 'Configurada'),
                    onTap: () => _changeCookie(context, settings),
                  ),
                ],
              ),
            const DiagnosticsSection(),
            const _About(),
          ],
        ),
      ),
    );
  }

  static String _describe(ContentSource source) => switch (source) {
        ContentSource.atresplayer => 'Antena 3, laSexta, Neox, Nova, Mega…',
        ContentSource.rtve => 'Programas a la carta y La 1, La 2, Teledeporte, 24h y Clan en directo. No necesita cuenta',
        ContentSource.mediaset => 'Telecinco, Cuatro, Energy, FDF, Divinity, Boing, Be Mad, mtmad y los canales Infinity en directo, y vídeos de sus programas. Los episodios completos se abren en Mediaset. No necesita cuenta',
      };

  static void _tell(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _setSource(BuildContext context, SettingsProvider settings, ContentSource source, bool enabled) async {
    final changed = await settings.setSourceEnabled(source, enabled);
    if (!changed && context.mounted) _tell(context, 'Tiene que quedar al menos un proveedor activado.');
  }

  Future<void> _changeFolder(BuildContext context, SettingsProvider settings) async {
    final String? path;
    if (Platform.isAndroid) {
      // The system folder picker doesn't give paths ffmpeg can write to.
      final private = (await getApplicationDocumentsDirectory()).path;
      if (!context.mounted) return;
      const other = '';
      final folders = {
        private: ('Dentro de la app', 'Se borran al desinstalarla'),
        '/storage/emulated/0/Movies/TVMax': ('Películas', 'Visibles en la galería y otros reproductores'),
        '/storage/emulated/0/Download/TVMax': ('Descargas', 'Visibles en el gestor de archivos'),
        other: ('Otra carpeta…', 'Escribir la ruta, por ejemplo de una tarjeta SD'),
      };
      final chosen = await showOptions<String>(
        context,
        title: 'Carpeta de descargas',
        options: folders.keys.toList(),
        selected: settings.downloadPath,
        labelOf: (folder) => folders[folder]!.$1,
        detailOf: (folder) => folders[folder]!.$2,
      );
      if (!context.mounted) return;
      path = chosen == other ? await _askFolder(context, settings) : chosen;
    } else {
      path = await _pickFolder(context, settings);
    }
    if (path == null || path.trim().isEmpty || path == settings.downloadPath) return;

    try {
      await DownloadPaths.ensureWritable(path.trim());
      await settings.setDownloadPath(path.trim());
      if (context.mounted) _tell(context, 'Las próximas descargas se guardarán ahí.');
    } on FolderNotWritableException {
      if (context.mounted) _tell(context, 'TVMax no puede escribir en esa carpeta. Elige otra.');
    }
  }

  Future<String?> _pickFolder(BuildContext context, SettingsProvider settings) async {
    try {
      final folder = await FilePicker.pickDirectory(
        dialogTitle: 'Carpeta de descargas',
        initialDirectory: settings.downloadPath,
      );
      return folder?.toFilePath();
    } catch (e) {
      LoggerService().warning('[Settings] Sin diálogo de carpetas: $e');
      return context.mounted ? _askFolder(context, settings) : null;
    }
  }

  Future<String?> _askFolder(BuildContext context, SettingsProvider settings) => showDialog<String>(
        context: context,
        builder: (_) => _TextDialog(
          title: 'Carpeta de descargas',
          label: 'Ruta completa',
          initialValue: settings.downloadPath,
        ),
      );

  Future<void> _changeCookie(BuildContext context, SettingsProvider settings) async {
    final cookie = await showDialog<String>(
      context: context,
      builder: (_) => _TextDialog(
        title: 'Cookie de Atresplayer',
        label: 'Valor de la cabecera «Cookie»',
        initialValue: settings.cookie,
        maxLines: 4,
      ),
    );
    if (cookie == null) return;
    await settings.setCookie(cookie);
    if (context.mounted) _tell(context, cookie.trim().isEmpty ? 'Cookie borrada' : 'Cookie guardada');
  }
}

/// Setting with a few fixed values. Opens a list, which a remote handles
/// better than a dropdown.
class _ChoiceTile<T> extends StatelessWidget {
  final IconData icon;
  final String title;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;

  const _ChoiceTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(options[value] ?? '$value'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
          final chosen = await showOptions<T>(
            context,
            title: title,
            options: options.keys.toList(),
            labelOf: (option) => options[option]!,
            selected: value,
          );
          if (chosen != null) onChanged(chosen);
        },
      );
}

class _TextDialog extends StatefulWidget {
  final String title;
  final String label;
  final String initialValue;
  final int maxLines;

  const _TextDialog({required this.title, required this.label, required this.initialValue, this.maxLines = 1});

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _controller = TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _accept() => Navigator.pop(context, _controller.text);

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true, // the keyboard leaves little room in landscape
        title: Text(widget.title),
        content: SizedBox(
          width: 480,
          child: TextField(
            controller: _controller,
            autofocus: true,
            maxLines: widget.maxLines,
            onSubmitted: widget.maxLines == 1 ? (_) => _accept() : null,
            decoration: InputDecoration(labelText: widget.label, border: const OutlineInputBorder()),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          FilledButton(onPressed: _accept, child: const Text('Guardar')),
        ],
      );
}

class _About extends StatefulWidget {
  const _About();

  @override
  State<_About> createState() => _AboutState();
}

class _AboutState extends State<_About> {
  late final _version = sl<DiagnosticsService>().version();

  @override
  Widget build(BuildContext context) => FutureBuilder(
        future: _version,
        builder: (context, version) => Text(
          'TVMax ${version.data ?? ''}',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );
}
