import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/utils/logger_service.dart';
import '../../domain/entities/program_category.dart';
import '../models/program_model.dart';
import 'programs_remote_data_source.dart';

/// RTVE's television catalog, from its public API (no account needed).
///
/// RTVE has no sections like Atresplayer's, only genres, and its API can't
/// filter by them. So the whole catalog is read (about 15 pages) and split here;
/// the pages are kept in memory because every section needs all of them.
class RtveProgramsRemoteDataSource implements ProgramsRemoteDataSource {
  final http.Client client;

  RtveProgramsRemoteDataSource({required this.client});

  static const pageSize = 100;

  /// API pages read for each page of a section. A section is a fraction of the
  /// catalog, so one by one they would come almost empty.
  static const _pagesPerBatch = 5;

  final Map<int, Future<RtveCatalogPage>> _pages = {};

  @override
  Future<ProgramsPage> getPrograms({required ProgramCategory category, int page = 0, bool refresh = false}) async {
    if (refresh && page == 0) _pages.clear();
    final first = page * _pagesPerBatch + 1; // RTVE pages start at 1
    final batch = await Future.wait([for (var i = 0; i < _pagesPerBatch; i++) _page(first + i)]);
    return ProgramsPage(
      [
        for (final part in batch)
          ...part.programs.where((p) => ProgramCategory.of(p) == category),
      ],
      isLast: first + _pagesPerBatch > batch.first.totalPages,
    );
  }

  Future<RtveCatalogPage> _page(int number) => _pages[number] ??= _fetch(number)
    // Don't remember failures. The caller gets the error from its own future.
    ..then<void>((_) {}, onError: (_) {
      _pages.remove(number);
    });

  Future<RtveCatalogPage> _fetch(int number) async {
    final uri = Uri.parse(
      '${AppConstants.rtveApiBaseUrl}/medios/${AppConstants.rtveTvMedioId}/programas.json?size=$pageSize&page=$number',
    );
    final response = await client.get(uri, headers: AppConstants.rtveHeaders).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);
    final page = parsePage(utf8.decode(response.bodyBytes));
    LoggerService().debug('[RTVE] Catálogo, página $number de ${page.totalPages}: ${page.programs.length} programas');
    return page;
  }

  static RtveCatalogPage parsePage(String body) {
    final page = (jsonDecode(body) as Map<String, dynamic>)['page'] as Map<String, dynamic>? ?? const {};
    return RtveCatalogPage(
      programs: (page['items'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ProgramModel.fromRtveJson)
          .where((p) => p.id.isNotEmpty)
          .toList(),
      totalPages: page['totalPages'] as int? ?? 1,
    );
  }
}

class RtveCatalogPage {
  final List<ProgramModel> programs;
  final int totalPages;

  const RtveCatalogPage({required this.programs, required this.totalPages});
}
