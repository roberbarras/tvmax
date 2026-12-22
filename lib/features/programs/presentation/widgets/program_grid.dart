import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../../../core/presentation/widgets/manual_focus_grid.dart';
import '../../../../core/providers/navigation_provider.dart';
import '../../../../injection_container.dart';
import '../../../episodes/presentation/pages/episodes_screen.dart';
import '../../../episodes/presentation/providers/episodes_provider.dart';
import '../../domain/entities/program.dart';
import 'program_card.dart';

/// Grid of programs, used by the catalog and by favorites.
class ProgramGrid extends StatelessWidget {
  final List<Program> programs;
  final ScrollController scrollController;
  final GlobalKey<ManualFocusGridState<Program>>? gridKey;
  final VoidCallback? onExitUp;

  const ProgramGrid({
    super.key,
    required this.programs,
    required this.scrollController,
    this.gridKey,
    this.onExitUp,
  });

  @override
  Widget build(BuildContext context) {
    final navigation = context.read<NavigationProvider>();
    final barAtSide = context.select<NavigationProvider, bool>((n) => n.barAtSide);
    return ManualFocusGrid<Program>(
      key: gridKey,
      items: programs,
      scrollController: scrollController,
      onExitUp: onExitUp,
      onExitDown: navigation.focusBar,
      onExitLeft: barAtSide ? navigation.focusBar : null,
      itemBuilder: (context, program, focusNode) => ProgramCard(
        key: ValueKey(program.id),
        program: program,
        focusNode: focusNode,
        onTap: () => openProgram(context, program),
      ),
    );
  }
}

void openProgram(BuildContext context, Program program) {
  Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => ChangeNotifierProvider(
        create: (_) => sl<EpisodesProvider>(),
        child: EpisodesScreen(program: program),
      ),
    ),
  );
}
