import '../../../../core/entities/content_source.dart';
import 'program.dart';

/// Catalog sections shared by every provider. Each one is a tab.
enum ProgramCategory {
  programs(label: 'programas', atresplayerId: '5a6a1ba0986b281d18a512b9'),
  news(label: 'noticias', atresplayerId: '5a6a215e986b281d18a512bc'),
  series(label: 'series', atresplayerId: '5a6a1b22986b281d18a512b8'),
  documentaries(label: 'documentales', atresplayerId: '5b067bf3986b28b0a27c2f42');

  /// Lower-case plural, to build texts such as "Buscar series...".
  final String label;

  /// Category id in Atresplayer's API. Also what favorites have always stored.
  final String atresplayerId;

  const ProgramCategory({required this.label, required this.atresplayerId});

  /// What [Program.categoryId] holds for this category in [source].
  String idFor(ContentSource source) => source == ContentSource.atresplayer ? atresplayerId : name;

  /// Category of a program, or null when it was saved without one (favorites
  /// from older versions).
  static ProgramCategory? of(Program program) {
    for (final category in values) {
      if (program.categoryId == category.idFor(program.source)) return category;
    }
    return null;
  }

  // RTVE classifies by genre. Uids from /api/medios/850/programas.json; genres
  // that are not here (sports, culture, music, kids...) go to "Programas".
  static const _rtveGenres = {
    'GE_SERIES': series,
    'GE_TVMOVI': series,
    'GE_POYDSUS': series,
    'GE_DRAMA': series,
    'GE_COMED': series,
    'GE_INFOR': news,
    'GE_CIENFU': documentaries,
    'GEN_HISTO': documentaries,
    'GEN_BIOGR': documentaries,
    'GEN_VIAJE': documentaries,
  };

  /// A program can have several genres: fiction wins over news, and news over
  /// documentaries ("Historia" + "Series" is a period drama, not a documentary).
  static ProgramCategory fromRtveGenres(Iterable<String> genreUids) {
    final found = {for (final uid in genreUids) _rtveGenres[uid]};
    for (final category in const [series, news, documentaries]) {
      if (found.contains(category)) return category;
    }
    return programs;
  }

  // Mediaset Infinity classifies by a free-text genre in the program page's
  // JSON-LD. Values seen on 2026-12-28: Actualidad, Reportajes, Reality,
  // Telenovela, Dating Show, Deporte, Acción, Microdrama. A genre not here
  // (or missing) returns null and the caller falls back to the section.
  static const _mediasetGenres = {
    'actualidad': news,
    'informativos': news,
    'noticias': news,
    'política': news,
    'politica': news,
    'reportajes': documentaries,
    'documental': documentaries,
    'documentales': documentaries,
    'historia': documentaries,
    'naturaleza': documentaries,
    'viajes': documentaries,
    'ciencia': documentaries,
    'serie': series,
    'series': series,
    'telenovela': series,
    'microdrama': series,
    'ficción': series,
    'ficcion': series,
    'acción': series,
    'accion': series,
    'comedia': series,
    'drama': series,
  };

  /// The category of a Mediaset genre, or null when it doesn't map to one.
  static ProgramCategory? fromMediasetGenre(String? genre) {
    if (genre == null) return null;
    return _mediasetGenres[genre.toLowerCase().trim()];
  }
}
