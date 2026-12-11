import 'dart:convert';
import 'dart:io' as io;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ouisync_app/app/cubits/cubits.dart';
import 'package:ouisync_app/app/utils/cache_servers.dart';
import 'package:ouisync_app/app/utils/repo_path.dart';
import 'package:ouisync/ouisync.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestDependencies deps;
  late Repository originRepo;
  late Repository otherRepo;

  late MountCubit mountCubit;
  late RepoCubit originRepoCubit;
  late RepoCubit otherRepoCubit;

  late NavigationCubit navigationCubit;
  late EntrySelectionCubit entrySelectionCubit;
  late EntryBottomSheetCubit bottomSheetCubit;

  setUp(() async {
    deps = await TestDependencies.create();

    originRepo = await deps.session.createRepository(
      path: 'origin',
      readSecret: null,
      writeSecret: null,
    );

    otherRepo = await deps.session.createRepository(
      path: 'other',
      readSecret: null,
      writeSecret: null,
    );

    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    navigationCubit = NavigationCubit();
    entrySelectionCubit = EntrySelectionCubit();
    bottomSheetCubit = EntryBottomSheetCubit();

    final cacheServers = CacheServers(deps.session);

    mountCubit = MountCubit(deps.session, deps.dirs)..init();

    originRepoCubit = await RepoCubit.create(
      repo: originRepo,
      navigation: navigationCubit,
      entrySelection: entrySelectionCubit,
      bottomSheet: bottomSheetCubit,
      cacheServers: cacheServers,
      mountCubit: mountCubit,
    );

    otherRepoCubit = await RepoCubit.create(
      repo: otherRepo,
      navigation: navigationCubit,
      entrySelection: entrySelectionCubit,
      bottomSheet: bottomSheetCubit,
      cacheServers: cacheServers,
      mountCubit: mountCubit,
    );
  });

  tearDown(() async {
    await deps.dispose();
  });

  test('Move file to other repo', () async {
    final expectedFile1 = <(String, EntryType)>[('file1.txt', EntryType.file)];

    // Create file to move
    {
      final file = await originRepo.createFile('file1.txt');
      await file.write(0, utf8.encode("123"));
      await file.close();

      final originContents = await originRepo.readDirectory('/');
      expect(originContents, hasLength(1));
      expect(originContents, dirEntryComparator(expectedFile1));
    }

    // Move file to other repo
    {
      final result = await originRepoCubit.moveEntryToRepo(
        destinationRepoCubit: otherRepoCubit,
        type: EntryType.file,
        source: RepoPath('/file1.txt'),
        destination: RepoPath('file1.txt'),
        recursive: true,
      );

      expect(result, equals(true));

      final originContentsPost = await originRepo.readDirectory('/');
      final otherContents = await otherRepo.readDirectory('/');
      expect(originContentsPost, hasLength(0));

      expect(otherContents, hasLength(1));
      expect(otherContents, dirEntryComparator(expectedFile1));
    }
  });

  test('Cancel moving file to other repo preserves the source', () async {
    // Large enough to be read in many chunks, so the move doesn't complete
    // before the cancel takes effect.
    final content = List.generate(64 * 1024, (i) => i % 256);

    {
      final file = await originRepo.createFile('file1.txt');
      await file.write(0, content);
      await file.close();
    }

    // Cancel the upload as soon as it starts.
    final subscription = otherRepoCubit.stream
        .where((state) => state.uploads.isNotEmpty)
        .listen((state) => state.uploads.values.first.cancel());

    final result = await originRepoCubit.moveEntryToRepo(
      destinationRepoCubit: otherRepoCubit,
      type: EntryType.file,
      source: RepoPath('/file1.txt'),
      destination: RepoPath('file1.txt'),
      recursive: true,
    );

    await subscription.cancel();

    expect(result, equals(false));

    final originContentsPost = await originRepo.readDirectory('/');
    expect(
      originContentsPost,
      dirEntryComparator([('file1.txt', EntryType.file)]),
    );

    final file = await originRepo.openFile('/file1.txt');
    expect(await file.read(0, content.length), equals(content));
    await file.close();
  });

  test('Move empty folder to other repo', () async {
    final expectedFolder1 = <(String, EntryType)>[
      ('folder1', EntryType.directory),
    ];

    // Create empty folder to move
    {
      await originRepo.createDirectory('/folder1');

      final originContents = await originRepo.readDirectory('/');
      expect(originContents, hasLength(1));
      expect(originContents, dirEntryComparator(expectedFolder1));
    }

    // Move empty folder to other repo
    {
      final result = await originRepoCubit.moveEntryToRepo(
        destinationRepoCubit: otherRepoCubit,
        type: EntryType.directory,
        source: RepoPath('/folder1'),
        destination: RepoPath('/folder1'),
        recursive: true,
      );

      expect(result, equals(true));

      final originContentsPost = await originRepo.readDirectory('/');
      final otherContents = await otherRepo.readDirectory('/');
      expect(originContentsPost, hasLength(0));

      expect(otherContents, hasLength(1));
      expect(otherContents, dirEntryComparator(expectedFolder1));
    }
  });

  test('Move folder with one file to other repo', () async {
    final expectedFile1 = [('file1.txt', EntryType.file)];
    // Create folder with one file to move
    {
      await originRepo.createDirectory('/folder1');

      final file = await originRepo.createFile('/folder1/file1.txt');
      await file.write(0, utf8.encode("123"));
      await file.close();

      final originContents = await originRepo.readDirectory('/');
      expect(originContents, hasLength(1));

      final folder1Contents = await originRepo.readDirectory('/folder1');
      expect(folder1Contents, hasLength(1));
      expect(folder1Contents, dirEntryComparator(expectedFile1));
    }

    // Move folder worth one file to other repo
    {
      final result = await originRepoCubit.moveEntryToRepo(
        destinationRepoCubit: otherRepoCubit,
        type: EntryType.directory,
        source: RepoPath('/folder1'),
        destination: RepoPath('/folder1'),
        recursive: true,
      );

      expect(result, equals(true));

      final originContentsPost = await originRepo.readDirectory('/');
      final otherContents = await otherRepo.readDirectory('/');
      expect(originContentsPost, hasLength(0));

      final expectedFolder1 = [('folder1', EntryType.directory)];
      expect(otherContents, hasLength(1));
      expect(otherContents, dirEntryComparator(expectedFolder1));

      final otherFolder1Contents = await otherRepo.readDirectory('/folder1');
      expect(otherFolder1Contents, hasLength(1));
      expect(otherFolder1Contents, dirEntryComparator(expectedFile1));
    }
  });

  // test('Move multiple folders with files to different repo', () async {
  //   late final originContents;
  //   // Create origin entries
  //   {
  //     await Directory.create(originRepo, 'folder1');
  //     await Directory.create(originRepo, 'folder1/folder2');
  //     await Directory.create(originRepo, 'folder1/folder3');
  //     await Directory.create(originRepo, 'folder1/folder3/folder4');

  //     await File.create(originRepo, 'folder1/file1.txt');
  //     await File.create(originRepo, 'folder1/file2.txt');
  //     await File.create(originRepo, 'folder1/folder2/folder4/file3.txt');

  //     originContents = await Directory.open(originRepo, '/');
  //   }

  //   // Move folder to other repo
  //   {
  //     final folder3ContentsPre = await Directory.open(
  //       originRepo,
  //       '/folder1/folder3',
  //     );

  //     final result = await originRepoCubit.moveEntryToRepo(
  //         destinationRepoCubit: otherRepoCubit,
  //         type: EntryType.directory,
  //         source: 'folder1/folder3',
  //         destination: 'folder3');

  //     expect(result, equals(true));
  //   }
  // });
}

// Compares only the names and types of the entries, given as `(name, type)`.
Matcher dirEntryComparator(Iterable<(String, EntryType)> expected) =>
    pairwiseCompare(
      expected,
      ((String, EntryType) e0, DirectoryEntry? e1) =>
          e0.$2 == e1?.entryType && e0.$1 == e1?.name,
      'Check for same DirEntry',
    );

class FakePathProviderPlatform extends PathProviderPlatform {
  final io.Directory root;

  FakePathProviderPlatform(this.root);

  @override
  Future<String?> getApplicationSupportPath() async =>
      p.join(root.path, 'application-support');

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      p.join(root.path, 'application-documents');
}
