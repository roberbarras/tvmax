import 'package:equatable/equatable.dart';
import '../../episodes/domain/entities/episode.dart';
import '../../programs/domain/entities/program.dart';

/// A film: the [video] and the [cycle] that broadcasts it, such as "Somos cine".
class Film extends Equatable {
  final Program cycle;
  final Episode video;

  const Film({required this.cycle, required this.video});

  @override
  List<Object?> get props => [cycle, video];
}
