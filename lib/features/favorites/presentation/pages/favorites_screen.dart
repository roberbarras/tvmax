import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/presentation/widgets/status_view.dart';
import '../../../programs/presentation/widgets/program_grid.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../providers/favorites_provider.dart';

class FavoritesScreen extends StatefulWidget {
  const FavoritesScreen({super.key});

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<FavoritesProvider>();
    final sources = context.select<SettingsProvider, Set<Object>>((s) => s.enabledSources);
    // Those of a disabled provider are kept, and come back when it is enabled.
    final favorites = provider.favorites.where((p) => sources.contains(p.source)).toList();
    final hidden = provider.favorites.length - favorites.length;

    return Scaffold(
      appBar: AppBar(title: const Text('Favoritos')),
      body: provider.isLoading
          ? const Center(child: CircularProgressIndicator())
          : favorites.isEmpty
              ? StatusView(
                  icon: Icons.favorite_border,
                  title: 'Aún no tienes favoritos',
                  message: hidden > 0
                      ? 'Hay $hidden de proveedores desactivados. Actívalos en Ajustes para verlos.'
                      : 'Toca el corazón de un programa, o mantén pulsado OK en el mando.',
                )
              : ProgramGrid(programs: favorites, scrollController: _scrollController),
    );
  }
}
