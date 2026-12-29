import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tvflix/core/database/database_helper.dart';
import 'package:tvflix/core/entities/content_source.dart';
import 'package:tvflix/core/error/failures.dart';
import 'package:tvflix/features/favorites/presentation/providers/favorites_provider.dart';
import 'package:tvflix/features/programs/domain/entities/program.dart';
import 'package:tvflix/features/programs/domain/entities/program_category.dart';
import 'package:tvflix/features/programs/domain/repositories/programs_repository.dart';
import 'package:tvflix/features/programs/domain/usecases/get_programs.dart';
import 'package:tvflix/features/programs/presentation/providers/catalog_provider.dart';
import 'package:tvflix/features/settings/presentation/providers/settings_provider.dart';

const atres = ContentSource.atresplayer;
const rtve = ContentSource.rtve;
const mediaset = ContentSource.mediaset;

Program program(ContentSource source, String title) => Program(
      id: title,
      title: title,
      description: '',
      channel: source.label,
      source: source,
      categoryId: ProgramCategory.programs.idFor(source),
    );

class FakeRepository implements ProgramsRepository {
  final Map<ContentSource, List<List<Program>>> pages;
  final otherSections = <ProgramCategory, List<Program>>{};
  final broken = <ContentSource>{};
  final calls = <(ContentSource, int)>[];

  FakeRepository(this.pages);

  @override
  Future<Either<Failure, ProgramsResult>> getPrograms({
    required ContentSource source,
    required ProgramCategory category,
    int page = 0,
    bool refresh = false,
  }) async {
    if (category != ProgramCategory.programs) {
      final found = [for (final p in otherSections[category] ?? const <Program>[]) if (p.source == source) p];
      return Right(ProgramsResult(found, isLast: true));
    }
    calls.add((source, page));
    if (broken.contains(source)) return Left(NetworkFailure('Sin ${source.label}'));
    final all = pages[source]!;
    return Right(ProgramsResult(all[page], isLast: page == all.length - 1));
  }
}

class FakeFavorites extends FavoritesProvider {
  final List<Program> saved;
  FakeFavorites(this.saved) : super(dbHelper: DatabaseHelper.instance);

  @override
  List<Program> get favorites => saved;
}

void main() {
  late FakeRepository repository;
  late SettingsProvider settings;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'download_path': '/tmp'});
    settings = SettingsProvider(sharedPreferences: await SharedPreferences.getInstance());
    await settings.loadSettings();
    repository = FakeRepository({
      atres: [
        [for (final t in ['A1', 'A2', 'A3', 'A4']) program(atres, t)],
        [program(atres, 'A5')],
      ],
      rtve: [
        [for (final t in ['R1', 'R2']) program(rtve, t)],
      ],
      // This fixture gives Mediaset an empty catalog: its pages change nothing.
      mediaset: [[]],
    });
  });

  CatalogProvider catalog({List<Program> favorites = const []}) => CatalogProvider(
        category: ProgramCategory.programs,
        getPrograms: GetPrograms(repository),
        favoritesProvider: FakeFavorites(favorites),
        settingsProvider: settings,
        pageDelay: Duration.zero,
      );

  List<String> titles(CatalogProvider c) => [for (final p in c.programs) p.title];

  test('mixes the providers instead of putting one after the other', () async {
    final c = catalog();
    await c.load();
    expect(titles(c), ['A1', 'R1', 'A2', 'A3', 'R2', 'A4', 'A5']);
    expect(repository.calls, [(atres, 0), (rtve, 0), (mediaset, 0), (atres, 1)]);
  });

  test('a disabled provider disappears and comes back when enabled', () async {
    final c = catalog(favorites: [program(rtve, 'R2')]);
    await c.load();
    expect(titles(c).first, 'R2');

    await settings.setSourceEnabled(rtve, false);
    await pumpEventQueue();
    expect(titles(c), ['A1', 'A2', 'A3', 'A4', 'A5'], reason: 'its favorites go too');

    await settings.setSourceEnabled(rtve, true);
    await pumpEventQueue();
    expect(titles(c), containsAll(['R1', 'R2']));
  });

  test('the last provider cannot be disabled, and the choice is remembered', () async {
    expect(await settings.setSourceEnabled(atres, false), isTrue);
    expect(await settings.setSourceEnabled(mediaset, false), isTrue);
    expect(await settings.setSourceEnabled(rtve, false), isFalse);
    final reopened = SettingsProvider(sharedPreferences: await SharedPreferences.getInstance());
    await reopened.loadSettings();
    expect(reopened.enabledSources, {rtve});
  });

  test('when a provider fails the other is shown, without asking forever', () async {
    repository.broken.add(atres);
    final c = catalog();
    await c.load();
    expect(titles(c), ['R1', 'R2']);
    expect(c.failures.keys, [atres]);
    expect(c.isLoading, isFalse);
    expect(repository.calls, hasLength(3));

    repository.broken.clear();
    await c.load();
    expect(c.failures, isEmpty);
    expect(titles(c), hasLength(7));
  });

  test('a failed refresh keeps what was on screen', () async {
    final c = catalog();
    await c.load();
    repository.broken.addAll(ContentSource.values);
    await c.load(refresh: true);
    expect(titles(c), hasLength(7));
    expect(c.failures, hasLength(3));
  });

  test('the search covers every page and ignores accents', () async {
    repository.pages[rtve]![0].add(program(rtve, 'Aquí la Tierra'));
    final c = catalog();
    await c.load();
    c.search('tierra aqui');
    expect(titles(c), ['Aquí la Tierra']);
    c.search('a5');
    expect(titles(c), ['A5']);
  });

  test('the search finds programs of other sections, after the ones of this', () async {
    repository.otherSections[ProgramCategory.news] = [program(rtve, 'Cosas nuestras')];
    repository.otherSections[ProgramCategory.series] = [program(atres, 'A nuestras anchas')];
    repository.pages[atres]![1].add(program(atres, 'Las nuestras'));
    final c = catalog();
    await c.load();
    expect(titles(c), isNot(contains('Cosas nuestras')));

    c.search('nuestras ');
    expect(c.isSearching, isTrue);
    await pumpEventQueue();
    expect(c.isSearching, isFalse);
    expect(titles(c).first, 'Las nuestras');
    expect(titles(c), unorderedEquals(['Las nuestras', 'Cosas nuestras', 'A nuestras anchas']));

    c.search('cosas Nuestras');
    repository.pages[atres]![1].add(program(atres, 'Todas las cosas nuestras'));
    await c.load();
    await pumpEventQueue();
    expect(titles(c).first, 'Cosas nuestras', reason: 'the exact title goes first');

    c.search('');
    expect(titles(c), isNot(contains('Cosas nuestras')));
  });

  test('disabling a provider also removes it from the search', () async {
    repository.otherSections[ProgramCategory.news] = [program(rtve, 'Cosas nuestras')];
    final c = catalog();
    await c.load();
    c.search('cosas');
    await pumpEventQueue();
    expect(titles(c), ['Cosas nuestras']);
    await settings.setSourceEnabled(rtve, false);
    await pumpEventQueue();
    expect(titles(c), isEmpty);
  });
}
