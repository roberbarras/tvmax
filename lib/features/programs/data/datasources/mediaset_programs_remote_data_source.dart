import 'dart:convert';
import 'dart:isolate';
import 'package:http/http.dart' as http;
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/utils/logger_service.dart';
import '../../../../core/utils/next_data.dart';
import '../../domain/entities/program_category.dart';
import '../models/program_model.dart';
import 'programs_remote_data_source.dart';

/// Mediaset Infinity's catalog (no account needed; see
/// docs/mediaset_content_research.md).
///
/// The site has a page per collection ("Todos los programas", "Todas las
/// series"...) whose data holds the title, section, description and pictures of
/// every program in it. Ten of them, under 2 MB, cover almost everything, so the
/// whole catalog is read at once and shared by the sections.
class MediasetProgramsRemoteDataSource implements ProgramsRemoteDataSource {
  final http.Client client;

  MediasetProgramsRemoteDataSource({required this.client});

  static const _timeout = Duration(seconds: 20);
  static const _site = AppConstants.mediasetInfinityBaseUrl;

  /// Collections to read, by the name in their address (what comes before the
  /// `_e…` id, which changes). The first ones set the order of the catalog.
  static const _collections = [
    'todos-los-programas',
    'todas-las-series',
    'series',
    'universo-mtmad',
    'informativos-y-deportes',
    'talent-y-reality',
    'basadas-en-hechos-reales',
    'contenido-disponible-en-infinity-internacional',
  ];

  /// Kept as a future so that sections asking at the same time share one load.
  Future<List<ProgramModel>>? _catalog;

  @override
  Future<ProgramsPage> getPrograms({required ProgramCategory category, int page = 0, bool refresh = false}) async {
    if (page > 0) return const ProgramsPage([], isLast: true);
    if (refresh) _catalog = null;
    final programs = await _programs();
    return ProgramsPage([for (final p in programs) if (ProgramCategory.of(p) == category) p], isLast: true);
  }

  Future<List<ProgramModel>> _programs() {
    if (_catalog case final loading?) return loading;
    final loading = _load();
    _catalog = loading;
    return loading.onError((Object error, StackTrace stack) {
      // Failures are not remembered: the next one to ask tries again.
      if (identical(_catalog, loading)) _catalog = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  Future<List<ProgramModel>> _load() async {
    final addresses = collectionAddresses(await _get('$_site/sitemapListingPages_0.xml'));
    // One that fails only takes its own programs with it.
    final pages = await Future.wait(addresses.map((address) async {
      try {
        return await _get(address);
      } catch (e) {
        LoggerService().warning('[Mediaset] No se pudo leer $address: $e');
        return null;
      }
    }));
    final programs = await _parseInBackground([...pages.nonNulls]);
    if (programs.isEmpty) throw ServerException(statusCode: 503);
    LoggerService().debug('[Mediaset] ${programs.length} programas de ${pages.nonNulls.length} colecciones');
    return programs;
  }

  Future<String> _get(String address) async {
    final response = await client.get(Uri.parse(address), headers: AppConstants.mediasetHeaders).timeout(_timeout);
    if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);
    return utf8.decode(response.bodyBytes);
  }

  /// These pages unpack to several megabytes: read here they would freeze the
  /// screen. Static, so that the closure doesn't drag the client along.
  static Future<List<ProgramModel>> _parseInBackground(List<String> pages) => Isolate.run(() {
        final programs = <String, ProgramModel>{};
        for (final program in pages.expand(parseCollection)) {
          programs.putIfAbsent(program.id, () => program); // Many are in several collections.
        }
        return programs.values.toList();
      }, debugName: 'mediaset-catalog');

  /// Addresses of the [_collections] in the sitemap, in that order.
  static List<String> collectionAddresses(String sitemap) {
    final addresses = {for (final m in RegExp(r'<loc>([^<]+)').allMatches(sitemap)) m.group(1)!.trim()};
    String nameOf(String address) => Uri.parse(address).pathSegments.last.split('_').first;
    return [
      for (final name in _collections)
        for (final address in addresses)
          if (nameOf(address) == name) address,
    ];
  }

  /// The programs of a collection page, in page order. The ones that need a
  /// subscription as a whole are left out.
  static List<ProgramModel> parseCollection(String html) {
    final addresses = <String, String>{};
    final items = <String, Map<String, dynamic>>{};
    NextData.visitObjects(html, (object) {
      // The card says the address and the item inside it, everything else.
      if (object case {'referenceType': 'series', 'referenceId': final String guid, 'value': final String address}) {
        addresses.putIfAbsent(guid, () => address);
      } else if (object case {'__typename': 'SeriesItem', 'guid': final String guid, 'cardTitle': String()}) {
        items.putIfAbsent(guid, () => object);
      }
    });
    return [
      for (final MapEntry(key: guid, value: item) in items.entries)
        if (item['channelLabels'] == null)
          if (_idOf(addresses[guid]) case final id?) _program(id, guid, item),
    ];
  }

  /// 'section/slug', which is the address of the program inside the site.
  static String? _idOf(String? address) {
    if (address == null || !address.startsWith('$_site/')) return null;
    final segments = Uri.parse(address).pathSegments.where((s) => s.isNotEmpty);
    return segments.length == 2 ? segments.join('/') : null;
  }

  static ProgramModel _program(String id, String guid, Map<String, dynamic> item) {
    final description = item['cardText'] as String? ?? '';
    // Scaled on the server, which doesn't ask for the signature the site adds.
    const images = '${AppConstants.mediasetImagesBaseUrl}/mse/v5/esp';
    return ProgramModel(
      id: id,
      title: (item['cardTitle'] as String).trim(),
      // Long texts are a reference ("$1a") to another row.
      description: description.startsWith(r'$') ? '' : description,
      imageUrlHorizontal: '$images/$guid/image_header_poster/640/336',
      imageUrlVertical: '$images/$guid/image_vertical/400/600',
      channel: 'Mediaset',
      categoryId: ProgramCategory.fromMediaset(section: id.split('/').first, genre: item['cardEditorialMetadata'] as String?)
          .idFor(ContentSource.mediaset),
      source: ContentSource.mediaset,
    );
  }
}
