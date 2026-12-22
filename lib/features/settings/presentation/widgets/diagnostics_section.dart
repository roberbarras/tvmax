import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../../core/utils/logger_service.dart';
import '../../../../injection_container.dart';
import '../../../player/presentation/providers/downloads_provider.dart';
import '../../data/diagnostics_service.dart';
import '../providers/settings_provider.dart';
import 'settings_section.dart';

/// The log: whether to keep it, and how to get it out of the device.
class DiagnosticsSection extends StatefulWidget {
  const DiagnosticsSection({super.key});

  @override
  State<DiagnosticsSection> createState() => _DiagnosticsSectionState();
}

class _DiagnosticsSectionState extends State<DiagnosticsSection> {
  bool _busy = false;

  Future<String> _report() => sl<DiagnosticsService>().buildReport(
        settings: context.read<SettingsProvider>(),
        downloads: context.read<DownloadsProvider>().downloads,
      );

  void _tell(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run(String failureMessage, Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (e, stack) {
      LoggerService().error('[Diagnostics] $failureMessage', e, stack);
      _tell(failureMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _share(BuildContext tile) => _run('No se pudo compartir el registro', () async {
        final box = tile.findRenderObject() as RenderBox?;
        final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
        await sl<DiagnosticsService>().share(await _report(), origin: origin);
      });

  Future<void> _save() => _run('No se pudo guardar el registro', () async {
        final place = await sl<DiagnosticsService>().save(await _report());
        if (place != null) _tell('Registro guardado: $place');
      });

  Future<void> _view() => _run('No se pudo leer el registro', () async {
        final report = await _report();
        if (!mounted) return;
        await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _LogScreen(report)));
      });

  Future<void> _clear() async {
    await LoggerService().clear();
    _tell('Registro borrado');
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return SettingsSection(
      title: 'Diagnóstico',
      children: [
        SwitchListTile(
          secondary: const Icon(Icons.bug_report_outlined),
          title: const Text('Guardar registros'),
          subtitle: const Text('Anota en el dispositivo lo que hace la app, para averiguar por qué falla algo. '
              'No incluye cookies ni enlaces privados, y no se envía a nadie si no lo compartes tú.'),
          isThreeLine: true,
          value: settings.saveLogs,
          onChanged: settings.setSaveLogs,
        ),
        if (DiagnosticsService.canShare)
          Builder(
            builder: (tile) => ListTile(
              enabled: !_busy,
              leading: const Icon(Icons.share_outlined),
              title: const Text('Compartir registro'),
              subtitle: const Text('Enviarlo por WhatsApp, Telegram, correo…'),
              onTap: () => _share(tile),
            ),
          ),
        ListTile(
          enabled: !_busy,
          leading: const Icon(Icons.save_alt),
          title: const Text('Guardar en un fichero'),
          onTap: _save,
        ),
        ListTile(
          enabled: !_busy,
          leading: const Icon(Icons.article_outlined),
          title: const Text('Ver registro'),
          onTap: _view,
        ),
        ListTile(
          enabled: !_busy,
          leading: const Icon(Icons.delete_outline),
          title: const Text('Borrar registro'),
          onTap: _clear,
        ),
      ],
    );
  }
}

class _LogScreen extends StatefulWidget {
  final String report;

  const _LogScreen(this.report);

  @override
  State<_LogScreen> createState() => _LogScreenState();
}

class _LogScreenState extends State<_LogScreen> {
  late final _lines = widget.report.split('\n');
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final direction = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      _ => 0,
    };
    if (direction == 0) return KeyEventResult.ignored;
    final position = _scrollController.position;
    // At the top, up leaves for the app bar buttons.
    if (direction < 0 && position.pixels <= 0) return KeyEventResult.ignored;
    _scrollController.jumpTo((position.pixels + direction * 120).clamp(0.0, position.maxScrollExtent));
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Registro'),
          actions: [
            IconButton(
              tooltip: 'Copiar',
              icon: const Icon(Icons.copy),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: widget.report));
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Registro copiado')));
              },
            ),
            const SizedBox(width: 8),
          ],
        ),
        body: Focus(
          autofocus: true,
          onKeyEvent: _onKey,
          child: SelectionArea(
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.all(16),
              itemCount: _lines.length,
              itemBuilder: (_, index) =>
                  Text(_lines[index], style: const TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.4)),
            ),
          ),
        ),
      );
}
