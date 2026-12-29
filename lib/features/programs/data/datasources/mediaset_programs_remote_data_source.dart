import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/utils/json_ld.dart';
import '../../../../core/utils/logger_service.dart';
import '../../domain/entities/program_category.dart';
import '../models/program_model.dart';
import 'programs_remote_data_source.dart';

/// Mediaset Infinity's on-demand catalog, from the site's server-rendered pages
/// (no account needed; it has no public API — see docs/mediaset_content_research.md).
///
/// The sitemaps list every program page (about 570) and each page carries its
/// metadata as JSON-LD (`TVSeries`). There is no endpoint per section, so — like
/// RTVE's — the catalog is read in batches and filtered here: a page of a section
/// fetches two batches of programs because a section is a fraction of the whole.
/// Parsed programs are kept in memory, and the repository saves them to the
/// database, so each program is only ever fetched once per session.
class MediasetProgramsRemoteDataSource implements ProgramsRemoteDataSource {
  final http.Client client;

  MediasetProgramsRemoteDataSource({required this.client});

  static const pageSize = 100;

  /// Batches of [pageSize] programs read for each page of a section.
  static const _batchesPerSectionPage = 2;

  /// Parallel fetches per batch: quick without opening a hundred connections
  /// from the phone.
  static const _concurrency = 20;

  static const _timeout = Duration(seconds: 20);

  // The image API of Mediaset Infinity: scales on the server, signature optional.
  static const _imageBase = 'https://img-prod-api2.mediasetplay.mediaset.it/api/images';

  Future<List<String>>? _catalog;

  final Map<String, ProgramModel> _models = {};

  @override
  Future<ProgramsPage> getPrograms({required ProgramCategory category, int page = 0, bool refresh = false}) async {
    if (refresh && page == 0) {
      _models.clear();
      _catalog = null;
    }
    final slugs = await _catalogSlugs();
    final windowSize = pageSize * _batchesPerSectionPage;
    final start = page * windowSize;
    if (start >= slugs.length) return const ProgramsPage([], isLast: true);

    final window = slugs.skip(start).take(windowSize).toList();
    final programs = await _fetchPrograms(window);
    LoggerService().debug('[Mediaset] ${category.name}, página $page: '
        '${programs.where((p) => ProgramCategory.of(p) == category).length} programas de ${window.length} páginas');
    return ProgramsPage(
      [for (final p in programs) if (ProgramCategory.of(p) == category) p],
      isLast: start + windowSize >= slugs.length,
    );
  }

  /// 'section/slug' of every program page, in sitemap order.
  Future<List<String>> _catalogSlugs() async {
    final cached = _catalog;
    if (cached != null) return cached;
    final future = _discover();
    _catalog = future;
    try {
      return await future;
    } catch (e) {
      // Don't remember failures. The caller gets the error from its own future.
      _catalog = null;
      rethrow;
    }
  }

  Future<List<String>> _discover() async {
    final index = await client
        .get(Uri.parse('${AppConstants.mediasetInfinityBaseUrl}/sitemap.xml'), headers: AppConstants.mediasetHeaders)
        .timeout(_timeout);
    if (index.statusCode != 200) throw ServerException(statusCode: index.statusCode);

    // The programs sitemaps list episodes; today only the series one carries
    // program pages, but both are read so a program never goes unseen.
    final sitemaps = parseSitemap(utf8.decode(index.bodyBytes))
        .where((url) => url.contains('/sitemapPrograms_') || url.contains('/sitemapSeries_'));
    final bodies = await Future.wait(sitemaps.map(_fetchSitemap));

    final slugs = <String>[];
    final seen = <String>{};
    for (final body in bodies) {
      for (final url in parseSitemap(body)) {
        // Program pages are two-segment paths ('/section/slug/'); the rest are episodes.
        final segments = Uri.parse(url).pathSegments.where((s) => s.isNotEmpty);
        if (segments.length != 2) continue;
        final id = segments.join('/');
        if (seen.add(id)) slugs.add(id);
      }
    }
    LoggerService().debug('[Mediaset] Catálogo: ${slugs.length} programas en los sitemaps');
    return slugs;
  }

  Future<String> _fetchSitemap(String url) async {
    final response = await client.get(Uri.parse(url), headers: AppConstants.mediasetHeaders).timeout(_timeout);
    if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);
    return utf8.decode(response.bodyBytes);
  }

  /// The programs of [ids], skipping the ones whose page can't be read. Throws
  /// when not a single one could be read, so the repository can fall back to
  /// the saved catalog.
  Future<List<ProgramModel>> _fetchPrograms(List<String> ids) async {
    final programs = <ProgramModel>[];
    var failures = 0;
    for (var i = 0; i < ids.length; i += _concurrency) {
      final end = i + _concurrency;
      final results = await Future.wait(ids.sublist(i, end <= ids.length ? end : ids.length).map(_program));
      for (final program in results.whereType<ProgramModel>()) {
        programs.add(program);
      }
      failures += results.where((r) => r == null).length;
    }
    if (programs.isEmpty && failures > 0) throw ServerException(statusCode: 503);
    return programs;
  }

  Future<ProgramModel?> _program(String id) async {
    final saved = _models[id];
    if (saved != null) return saved;
    try {
      final uri = Uri.parse('${AppConstants.mediasetInfinityBaseUrl}/$id/');
      final response = await client.get(uri, headers: AppConstants.mediasetHeaders).timeout(_timeout);
      if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);
      final program = parseProgramPage(utf8.decode(response.bodyBytes), id: id);
      if (program != null) _models[id] = program;
      return program;
    } catch (e) {
      LoggerService().warning('[Mediaset] Catálogo, $id: $e');
      return null;
    }
  }

  /// The [TVSeries] block of a program page as a [ProgramModel], or null when
  /// the page has none. [id] is the 'section/slug' the page was found at.
  static ProgramModel? parseProgramPage(String html, {required String id}) {
    for (final object in jsonLdObjects(html)) {
      if (jsonLdIsType(object, 'TVSeries')) return _fromSeries(object, id: id);
    }
    return null;
  }

  static ProgramModel _fromSeries(Map<String, dynamic> series, {required String id}) {
    // Names come as «Horizonte T7 | Mediaset Infinity», sometimes with the
    // edition too («El programa de Ana Rosa 2026»): only the suffix goes.
    final title = '${series['name'] ?? ''}'.replaceAll(RegExp(r'\s*\|\s*Mediaset Infinity\s*$'), '');
    final category = ProgramCategory.fromMediasetGenre(series['genre'] as String?) ?? _sectionCategory(id);

    // The poster id (MS…) is all the image API needs: it scales on the server
    // and its signature is optional.
    final poster = RegExp(r'/esp/(MS\d+)/').firstMatch('${series['image'] ?? ''}')?.group(1);
    return ProgramModel(
      id: id,
      title: title,
      description: series['description'] as String? ?? '',
      imageUrlHorizontal: poster == null ? null : '$_imageBase/mse/v5/esp/$poster/image_header_poster/640/336',
      imageUrlVertical: poster == null ? null : '$_imageBase/mse/v5/esp/$poster/image_vertical/400/600',
      channel: 'Mediaset',
      categoryId: category.idFor(ContentSource.mediaset),
      source: ContentSource.mediaset,
    );
  }

  /// The <loc> values of a sitemap (or of the sitemap index), in order.
  static List<String> parseSitemap(String xml) =>
      RegExp(r'<loc>([^<]+)</loc>').allMatches(xml).map((m) => m.group(1)!).toList();

  // Sections whose genre doesn't map to a category (see [ProgramCategory.fromMediasetGenre]).
  static const _sectionCategories = {
    'series-online': ProgramCategory.series,
    'miniseries': ProgramCategory.series,
    'kanal-d-drama': ProgramCategory.series,
    'dizi': ProgramCategory.series,
    'series-vertical': ProgramCategory.series,
    'a-contra-plus': ProgramCategory.series,
    'informativos': ProgramCategory.news,
  };

  static ProgramCategory _sectionCategory(String id) => _sectionCategories[id.split('/').first] ?? ProgramCategory.programs;
}