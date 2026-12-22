import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../../core/presentation/widgets/manual_focus_grid.dart';
import '../../../../core/presentation/widgets/status_view.dart';
import '../../domain/entities/program.dart';
import '../../domain/entities/program_category.dart';
import '../providers/catalog_provider.dart';
import '../widgets/program_grid.dart';

/// A section of the catalog (Programas, Noticias, Series or Documentales) with
/// its search box. Needs a [CatalogProvider] above.
class CatalogScreen extends StatefulWidget {
  final ProgramCategory category;

  const CatalogScreen({super.key, required this.category});

  @override
  State<CatalogScreen> createState() => _CatalogScreenState();
}

class _CatalogScreenState extends State<CatalogScreen> {
  final _scrollController = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  final _gridKey = GlobalKey<ManualFocusGridState<Program>>();
  Timer? _debounce;
  Timer? _holdTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<CatalogProvider>().ensureLoaded();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _holdTimer?.cancel();
    _scrollController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      context.read<CatalogProvider>().search(query);
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchController.clear();
    context.read<CatalogProvider>().search('');
  }

  /// Down goes back to the program that had the focus; holding it, to the first.
  KeyEventResult _onSearchKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
    if (event is KeyDownEvent) {
      _holdTimer?.cancel();
      _holdTimer = Timer(const Duration(milliseconds: 500), () => _gridKey.currentState?.resetFocus());
    } else if (event is KeyUpEvent && (_holdTimer?.isActive ?? false)) {
      _holdTimer!.cancel();
      _gridKey.currentState?.restoreFocus();
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<CatalogProvider>();
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        titleSpacing: 12,
        title: Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: _onSearchKey,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: TextField(
              controller: _searchController,
              focusNode: _searchFocus,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _gridKey.currentState?.resetFocus(),
              onChanged: _onSearchChanged,
              decoration: InputDecoration(
                hintText: 'Buscar en todo el catálogo',
                filled: true,
                isDense: true,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: ValueListenableBuilder(
                  valueListenable: _searchController,
                  builder: (_, value, _) => value.text.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(tooltip: 'Borrar búsqueda', icon: const Icon(Icons.close), onPressed: _clearSearch),
                ),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
              ),
            ),
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Actualizar',
            onPressed: () => catalog.load(refresh: true),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (catalog.failures.isNotEmpty && catalog.programs.isNotEmpty)
            _PartialFailure(
              message: catalog.failures.values.map((f) => f.message).join('. '),
              onRetry: catalog.load,
            ),
          Expanded(child: _buildContent(catalog)),
        ],
      ),
    );
  }

  Widget _buildContent(CatalogProvider catalog) {
    if (catalog.programs.isEmpty) {
      if (catalog.isLoading || catalog.isSearching) return const Center(child: CircularProgressIndicator());
      if (catalog.query.isNotEmpty) {
        return StatusView(
          icon: Icons.search_off,
          title: 'Sin resultados para «${catalog.query}»',
          actionLabel: 'Borrar búsqueda',
          onAction: _clearSearch,
        );
      }
      if (catalog.failures.isNotEmpty) {
        return StatusView(
          icon: Icons.cloud_off,
          title: catalog.failures.values.map((f) => f.message).join('\n'),
          message: 'Comprueba la conexión e inténtalo de nuevo.',
          onAction: catalog.load,
        );
      }
      return StatusView(icon: Icons.tv_off, title: 'No hay ${widget.category.label} disponibles', onAction: catalog.load);
    }
    return RefreshIndicator(
      onRefresh: () => catalog.load(refresh: true),
      child: ProgramGrid(
        gridKey: _gridKey,
        programs: catalog.programs,
        scrollController: _scrollController,
        onExitUp: _searchFocus.requestFocus,
      ),
    );
  }
}

/// A provider failed but there is content from the others.
class _PartialFailure extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _PartialFailure({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              const Icon(Icons.cloud_off, size: 20),
              const SizedBox(width: 12),
              Expanded(child: Text(message)),
              TextButton(onPressed: onRetry, child: const Text('Reintentar')),
            ],
          ),
        ),
      );
}
