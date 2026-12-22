import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../../../core/entities/content_source.dart';
import '../../../../core/error/exceptions.dart';
import '../../../../core/utils/constants.dart';
import '../../../../core/utils/logger_service.dart';
import '../../domain/entities/program_category.dart';
import '../models/program_model.dart';

/// A page of a catalog section. [isLast] is explicit because a page can be
/// empty with more behind it (RTVE is filtered by section in the app).
class ProgramsPage {
  final List<ProgramModel> programs;
  final bool isLast;

  const ProgramsPage(this.programs, {required this.isLast});
}

/// Catalog of a provider.
abstract class ProgramsRemoteDataSource {
  /// [page] starts at 0. [refresh] skips anything kept in memory.
  Future<ProgramsPage> getPrograms({required ProgramCategory category, int page = 0, bool refresh = false});
}

/// Atresplayer's catalog, most watched first. Browsing needs no account.
class AtresplayerProgramsRemoteDataSource implements ProgramsRemoteDataSource {
  final http.Client client;

  AtresplayerProgramsRemoteDataSource({required this.client});

  static const pageSize = 100;

  @override
  Future<ProgramsPage> getPrograms({required ProgramCategory category, int page = 0, bool refresh = false}) async {
    final categoryId = category.idFor(ContentSource.atresplayer);
    final uri = Uri.parse(
      '${AppConstants.apiBaseUrl}/client/v1/row/search?entityType=ATPFormat&sectionCategory=true'
      '&mainChannelId=${AppConstants.mainChannelId}&categoryId=$categoryId&size=$pageSize&sortType=THE_MOST&page=$page',
    );
    final response = await client.get(uri).timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) throw ServerException(statusCode: response.statusCode);

    final json = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final programs = [
      for (final row in (json['itemRows'] as List? ?? const []).whereType<Map<String, dynamic>>())
        ProgramModel.fromJson(row, categoryId: categoryId),
    ];
    LoggerService().debug('[Atresplayer] ${category.name}, página $page: ${programs.length} programas');
    return ProgramsPage(programs, isLast: json['pageInfo']?['last'] as bool? ?? programs.isEmpty);
  }
}
