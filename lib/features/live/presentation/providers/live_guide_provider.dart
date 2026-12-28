import 'package:flutter/foundation.dart';

import '../../../../core/entities/content_source.dart';
import '../../../../core/utils/logger_service.dart';
import '../../data/live_guide_service.dart';

/// Keeps what every channel is showing up to date.
class LiveGuideProvider extends ChangeNotifier {
  final LiveGuideService service;
  final DateTime Function() _now;

  LiveGuideProvider({required this.service, DateTime Function()? now}) : _now = now ?? DateTime.now;

  static const _maxAge = Duration(minutes: 5);
  static const _maxFrameAge = Duration(minutes: 2);
  static const _minAge = Duration(minutes: 1);

  final Map<ContentSource, Map<String, LiveProgram>> _programs = {};
  final Map<ContentSource, DateTime> _askedAt = {};
  bool _disposed = false;

  /// The programme on air, or null when it is not known.
  LiveProgram? programOn(String channelId) {
    for (final programs in _programs.values) {
      final program = programs[channelId];
      if (program != null) return program.hasEnded(_now()) ? null : program;
    }
    return null;
  }

  /// Asks again for the [sources] whose information is old. The others are
  /// left alone unless [force] is set. Never throws: what is known stays.
  Future<void> refresh(Iterable<ContentSource> sources, {bool force = false}) =>
      Future.wait([for (final source in sources) if (force || _isOld(source)) _load(source)]);

  bool _isOld(ContentSource source) {
    final askedAt = _askedAt[source];
    if (askedAt == null) return true;
    final age = _now().difference(askedAt);
    if (age < _minAge) return false;
    final programs = _programs[source]?.values ?? const <LiveProgram>[];
    if (programs.any((p) => p.hasEnded(_now()))) return true;
    return age >= (programs.any((p) => p.isFrame) ? _maxFrameAge : _maxAge);
  }

  Future<void> _load(ContentSource source) async {
    _askedAt[source] = _now();
    try {
      _programs[source] = await service.load(source);
    } catch (e) {
      LoggerService().debug('[Live] Sin programación de ${source.label}: $e');
    }
    if (!_disposed) notifyListeners();
  }

  /// The time goes by: programmes advance and end.
  void tick() => notifyListeners();

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
