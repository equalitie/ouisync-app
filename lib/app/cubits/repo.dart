import 'dart:async';
import 'dart:io' as io;

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ouisync/ouisync.dart' hide DirectoryEntry;
import 'package:ouisync_app/generated/l10n.dart';
import 'package:stream_transform/stream_transform.dart';

import '../models/models.dart';
import '../utils/repo_path.dart';
import '../utils/utils.dart';
import 'cubits.dart';

class RepoState extends Equatable {
  final bool isLoading;
  final Map<RepoPath, Job> uploads;
  final Map<RepoPath, Job> downloads;
  final bool isDhtEnabled;
  final bool isPexEnabled;
  final bool isCacheServersEnabled;
  final bool requestPassword;
  final RepoLocation location;
  final AuthMode authMode;
  final AccessMode accessMode;
  final String infoHash;
  final FolderState currentFolder;
  final MountState mountState;

  RepoState({
    this.isLoading = false,
    this.uploads = const {},
    this.downloads = const {},
    this.isDhtEnabled = false,
    this.isPexEnabled = false,
    this.isCacheServersEnabled = false,
    this.requestPassword = false,
    required this.location,
    required this.authMode,
    this.infoHash = "",
    this.accessMode = AccessMode.blind,
    this.currentFolder = const FolderState(),
    this.mountState = const MountStateDisabled(),
  });

  RepoState copyWith({
    bool? isLoading,
    Map<RepoPath, Job>? uploads,
    Map<RepoPath, Job>? downloads,
    String? message,
    bool? isDhtEnabled,
    bool? isPexEnabled,
    bool? isCacheServersEnabled,
    bool? requestPassword,
    RepoLocation? location,
    AuthMode? authMode,
    AccessMode? accessMode,
    String? infoHash,
    FolderState? currentFolder,
    MountState? mountState,
  }) => RepoState(
    isLoading: isLoading ?? this.isLoading,
    uploads: uploads ?? this.uploads,
    downloads: downloads ?? this.downloads,
    isDhtEnabled: isDhtEnabled ?? this.isDhtEnabled,
    isPexEnabled: isPexEnabled ?? this.isPexEnabled,
    isCacheServersEnabled: isCacheServersEnabled ?? this.isCacheServersEnabled,
    requestPassword: requestPassword ?? this.requestPassword,
    location: location ?? this.location,
    authMode: authMode ?? this.authMode,
    accessMode: accessMode ?? this.accessMode,
    infoHash: infoHash ?? this.infoHash,
    currentFolder: currentFolder ?? this.currentFolder,
    mountState: mountState ?? this.mountState,
  );

  @override
  List<Object?> get props => [
    isLoading,
    uploads,
    downloads,
    isDhtEnabled,
    isPexEnabled,
    isCacheServersEnabled,
    requestPassword,
    location,
    authMode,
    accessMode,
    infoHash,
    currentFolder,
    mountState,
  ];

  bool get canRead => accessMode != AccessMode.blind;
  bool get canWrite => accessMode == AccessMode.write;
}

class RepoCubit extends Cubit<RepoState> with CubitActions, AppLogger {
  final _currentFolder = Folder();
  final NavigationCubit _navigation;
  final EntrySelectionCubit _entrySelection;
  final EntryBottomSheetCubit _bottomSheet;
  final Repository _repo;
  final CacheServers _cacheServers;
  final MountCubit _mountCubit;
  final void Function(String)? _onNotify;

  // We don't expose `_repo.events` directly, instead we pipe it though this controller and expose
  // only its stream. This allows us to resubscribe to `_repo.events` when the repo gets closed and
  // reopened (e.g., when it gets moved) in a way that's transparent to the callers.
  final _eventController = StreamController<void>.broadcast();
  StreamSubscription<void>? _eventSubscription;

  RepoCubit._(
    this._navigation,
    this._entrySelection,
    this._bottomSheet,
    this._repo,
    this._cacheServers,
    this._mountCubit,
    this._onNotify,
    super.state,
  ) {
    _currentFolder.repo = this;

    _eventController.onListen = () {
      _eventSubscription = _repo.events.listen(_eventController.add);
    };
    _eventController.onCancel = () => _eventSubscription?.cancel();
  }

  static Future<RepoCubit> create({
    required Repository repo,
    required MountCubit mountCubit,
    required NavigationCubit navigation,
    required EntrySelectionCubit entrySelection,
    required EntryBottomSheetCubit bottomSheet,
    required CacheServers cacheServers,
    void Function(String)? onNotify,
  }) async {
    final path = await repo.getPath();
    final location = RepoLocation.fromDbPath(path);
    final authMode = await repo.getAuthMode();

    var state = RepoState(location: location, authMode: authMode);

    final infoHash = await repo.getInfoHash();
    final accessMode = await repo.getAccessMode();
    state = state.copyWith(infoHash: infoHash, accessMode: accessMode);

    if (await repo.isSyncEnabled()) {
      final isDhtEnabled = await repo.isDhtEnabled();
      final isPexEnabled = await repo.isPexEnabled();

      state = state.copyWith(
        isDhtEnabled: isDhtEnabled,
        isPexEnabled: isPexEnabled,
      );
    }

    final cubit = RepoCubit._(
      navigation,
      entrySelection,
      bottomSheet,
      repo,
      cacheServers,
      mountCubit,
      onNotify,
      state,
    );

    unawaited(cubit._mount());

    // Fetching the cache server state involves network request which might take a long time. Using
    // `unawaited` to avoid blocking this function on it.
    unawaited(cubit._updateCacheServersState());

    return cubit;
  }

  Future<String> get infoHash async => await _repo.getInfoHash();
  RepoLocation get location => state.location;
  String get name => state.location.name;
  AccessMode get accessMode => state.accessMode;
  RepoPath get currentFolder => _currentFolder.state.path;
  EntrySelectionCubit get entrySelectionCubit => _entrySelection;

  Stream<void> get events => _eventController.stream;

  Future<void> delete() => _repo.delete();

  void updateNavigation() {
    _navigation.current(location, currentFolder);
  }

  Future<void> startEntriesSelection([
    bool isSingleSelection = false,
    FileSystemEntry? singleEntry,
  ]) async {
    final currentPath = _currentFolder.state.path;
    await _entrySelection.startSelectionForRepo(
      this,
      currentPath,
      isSingleSelection,
      singleEntry,
    );
  }

  Future<void> endEntriesSelection() async {
    await _entrySelection.endSelection();
  }

  void showMoveEntryBottomSheet({
    required BottomSheetType sheetType,
    required FileSystemEntry entry,
  }) {
    _bottomSheet.showMoveEntry(
      repoCubit: this,
      navigationCubit: _navigation,
      type: sheetType,
      entry: entry,
    );
  }

  void showMoveSelectedEntriesBottomSheet({
    required BottomSheetType sheetType,
    FileSystemEntry? entry,
  }) {
    _bottomSheet.showMoveSelectedEntries(
      repoCubit: this,
      type: sheetType,
      entry: entry,
    );
  }

  Future<void> enableSync() async {
    await _repo.setSyncEnabled(true);

    // DHT and PEX states can only be queried when sync is enabled, so let's do it here.
    final isDhtEnabled = await _repo.isDhtEnabled();
    final isPexEnabled = await _repo.isPexEnabled();

    emitUnlessClosed(
      state.copyWith(isDhtEnabled: isDhtEnabled, isPexEnabled: isPexEnabled),
    );
  }

  Future<void> setDhtEnabled(bool value) async {
    if (state.isDhtEnabled == value) {
      return;
    }

    await _repo.setDhtEnabled(value);

    emitUnlessClosed(state.copyWith(isDhtEnabled: value));
  }

  Future<void> setPexEnabled(bool value) async {
    if (state.isPexEnabled == value) {
      return;
    }

    await _repo.setPexEnabled(value);

    emitUnlessClosed(state.copyWith(isPexEnabled: value));
  }

  Future<void> setCacheServersEnabled(bool value) async {
    // Update the state to the desired value for immediate feedback...
    emitUnlessClosed(state.copyWith(isCacheServersEnabled: value));
    await _cacheServers.setEnabled(_repo, value);
    // ...then fetch the actual value and update the state again. This is needed because some of
    // the cache server requests might fail.
    await _updateCacheServersState();
  }

  Future<void> _updateCacheServersState() async {
    final value = await _cacheServers.isEnabledForRepo(_repo);
    emitUnlessClosed(state.copyWith(isCacheServersEnabled: value));
  }

  // This operator is required for the DropdownMenuButton to show entries properly.
  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RepoCubit && state.infoHash == other.state.infoHash;
  }

  @override
  int get hashCode => state.infoHash.hashCode;

  Future<ShareToken> createShareToken(
    AccessMode accessMode, {
    String? password,
  }) async {
    return await _repo.share(
      accessMode: accessMode,
      localSecret: password != null
          ? LocalSecretPassword(Password(password))
          : null,
    );
  }

  Future<void> _mount() async {
    await _mountCubit.initialized();

    if (_mountCubit.state is! MountStateSuccess) {
      emitUnlessClosed(state.copyWith(mountState: _mountCubit.state));
      return;
    }

    try {
      await _repo.mount();
      emitUnlessClosed(state.copyWith(mountState: const MountStateSuccess()));
    } on Unsupported {
      emitUnlessClosed(state.copyWith(mountState: const MountStateDisabled()));
    } catch (error, stack) {
      emitUnlessClosed(
        state.copyWith(mountState: MountStateFailure(error, stack)),
      );
    }
  }

  Future<void> unmount() async {
    try {
      await _repo.unmount();
      emitUnlessClosed(state.copyWith(mountState: const MountStateDisabled()));
    } catch (_) {}
  }

  Future<String?> get mountPoint => _repo.getMountPoint();

  Future<bool> entryExists(RepoPath path) =>
      _repo.getEntryType(path.asString()).then((t) => t != null);

  Future<EntryType?> entryType(RepoPath path) =>
      _repo.getEntryType(path.asString());

  Future<Progress> get syncProgress => _repo.getSyncProgress();

  Future<Stats> get networkStats => _repo.getStats();

  // Get the state monitor of this particular repository. That is 'root >
  // Repositories > this repository ID'.
  Future<StateMonitor> get stateMonitor => _repo.stateMonitor;

  Future<void> navigateTo(RepoPath destination) async {
    emitUnlessClosed(state.copyWith(isLoading: true));

    _currentFolder.goTo(destination);
    await refresh();

    emitUnlessClosed(state.copyWith(isLoading: false));
  }

  Future<List<FileSystemEntry>> getFolderContents(RepoPath path) async {
    String? error;

    final content = <FileSystemEntry>[];

    // If the directory does not exist, the following command will throw.
    final directory = await _repo.readDirectory(path.asString());

    try {
      for (final dirEntry in directory) {
        final entryPath = path.join(dirEntry.name);

        final entry = switch (dirEntry.entryType) {
          EntryType.file => FileEntry(
            path: entryPath,
            size: await _getFileSize(entryPath),
          ),
          EntryType.directory => DirectoryEntry(path: entryPath),
        };

        content.add(entry);
      }
    } catch (e, st) {
      loggy.debug('Traversing directory $path exception', e, st);
      error = e.toString();
    }

    if (error != null) {
      throw error;
    }

    return content;
  }

  Future<bool> isFolderEmpty(RepoPath path) async {
    final directory = await _repo.readDirectory(path.asString());
    return directory.isEmpty;
  }

  Future<bool> createFolder(RepoPath folderPath) async {
    emitUnlessClosed(state.copyWith(isLoading: true));

    try {
      await _repo.createDirectory(folderPath.asString());
      _currentFolder.goTo(folderPath);
      return true;
    } catch (e, st) {
      loggy.debug('Directory $folderPath creation failed', e, st);
      return false;
    } finally {
      await refresh();
    }
  }

  Future<bool> deleteFolder(RepoPath path, bool recursive) async {
    emitUnlessClosed(state.copyWith(isLoading: true));

    try {
      await _repo.removeDirectory(path.asString(), recursive);
      return true;
    } catch (e, st) {
      loggy.debug('Directory $path deletion failed', e, st);
      return false;
    } finally {
      await refresh();
    }
  }

  /// Returns `true` if the whole file was written, `false` if it failed or
  /// was canceled.
  Future<bool> saveFile({
    required RepoPath filePath,
    required int length,
    required Stream<List<int>> fileByteStream,
  }) async {
    if (state.uploads.containsKey(filePath)) {
      _onNotify?.call(S.current.messageFileIsDownloading);
      return false;
    }

    final file = await _createFile(filePath);

    if (file == null) {
      _onNotify?.call(S.current.messageNewFileError(filePath));
      return false;
    }

    loggy.debug('Saving file $filePath');

    final job = Job(0, length);
    emitUnlessClosed(
      state.copyWith(uploads: state.uploads.withAdded(filePath, job)),
    );

    await refresh();

    // TODO: We should try to remove the file in case of exception or user cancellation.

    try {
      int offset = 0;
      final stream = fileByteStream.takeWhile((_) => job.state.cancel == false);

      await for (final buffer in stream) {
        await file.write(offset, buffer);
        offset += buffer.length;
        job.update(offset);
      }

      loggy.debug('File saved: $filePath (${formatSize(offset)})');
    } catch (e, st) {
      loggy.debug('Save file to $filePath failed: ${e.toString()}', e, st);
      _onNotify?.call(S.current.messageWritingFileError(filePath));
      return false;
    } finally {
      await file.close();
      await refresh();

      emitUnlessClosed(
        state.copyWith(uploads: state.uploads.withRemoved(filePath)),
      );
    }

    if (job.state.cancel) {
      _onNotify?.call(S.current.messageWritingFileCanceled(filePath));
      return false;
    }

    return true;
  }

  Future<bool> replaceFile({
    required RepoPath filePath,
    required int length,
    required Stream<List<int>> fileByteStream,
  }) async {
    try {
      await deleteFile(filePath);
    } catch (e, st) {
      loggy.error('Failed deleting file $filePath:', e, st);
    }

    return await saveFile(
      filePath: filePath,
      length: length,
      fileByteStream: fileByteStream,
    );
  }

  /// Returns which access mode does the given secret provide.
  /// TODO: It should be possible to add API which does not temporarily unlock
  /// the repository.
  Future<AccessMode> getSecretAccessMode(LocalSecret secret) async {
    final credentials = await _repo.getCredentials();

    try {
      await _repo.setAccessMode(AccessMode.blind, null);
      await _repo.setAccessMode(AccessMode.write, secret);
      return await _repo.getAccessMode();
    } finally {
      await _repo.setCredentials(credentials);
    }
  }

  Future<Access> getAccessOf(LocalSecret secret) async {
    final accessMode = await getSecretAccessMode(secret);

    return switch (accessMode) {
      AccessMode.blind => BlindAccess(),
      AccessMode.read => ReadAccess(secret),
      AccessMode.write => WriteAccess(secret),
    };
  }

  Future<void> setAuthMode(AuthMode authMode) async {
    emitUnlessClosed(state.copyWith(isLoading: true));
    await _repo.setAuthMode(authMode);
    emitUnlessClosed(state.copyWith(authMode: authMode, isLoading: false));
  }

  Future<bool> setLocalSecret({
    required LocalSecret oldSecret,
    required SetLocalSecret newSecret,
  }) async {
    emitUnlessClosed(state.copyWith(isLoading: true));

    // Grab the current credentials so we can restore the access mode when we are done.
    final credentials = await _repo.getCredentials();

    try {
      // First try to switch the repo to the write mode using `oldSecret`. If the secret is
      // the correct write secret we end up in write mode. If it's the correct read secret we
      // end up in read mode. Otherwise we end up in blind mode. Depending on the mode we end up
      // in, we change the corresponding secret to `newSecret`.
      await _repo.setAccessMode(AccessMode.write, oldSecret);

      switch (await _repo.getAccessMode()) {
        case AccessMode.write:
          await _repo.setAccess(
            read: AccessChangeEnable(newSecret),
            write: AccessChangeEnable(newSecret),
          );
          break;
        case AccessMode.read:
          await _repo.setAccess(read: AccessChangeEnable(newSecret));
          break;
        case AccessMode.blind:
          loggy.warning('Incorrect local secret');
          return false;
      }

      // TODO: should we update state.accessMode here ?
      return true;
    } catch (e, st) {
      loggy.error(
        'Setting local secret for repository ${location.name} failed',
        e,
        st,
      );
      return false;
    } finally {
      await _repo.setCredentials(credentials);
      emitUnlessClosed(state.copyWith(isLoading: false));
    }
  }

  Future<void> setAccess({AccessChange? read, AccessChange? write}) async {
    await _repo.setAccess(read: read, write: write);

    // Operation succeeded (did not throw), so we can set `state.accessMode`
    // based on `read` and `write`.
    AccessMode newAccessMode;

    if (read is AccessChangeDisable && write is AccessChangeDisable) {
      newAccessMode = AccessMode.blind;
    } else if (write is AccessChangeDisable) {
      newAccessMode = AccessMode.read;
    } else /* `write` or both (`read` and `write`) are `AccessChangeEnable` */ {
      newAccessMode = AccessMode.write;
    }

    emitUnlessClosed(state.copyWith(accessMode: newAccessMode));
  }

  Future<void> resetAccess(ShareToken token) async {
    await _repo.resetAccess(token);
    final accessMode = await _repo.getAccessMode();
    emitUnlessClosed(state.copyWith(accessMode: accessMode));
  }

  /// Unlocks the repository using the secret. The access mode the repository ends up in depends on
  /// what access mode the secret unlock (read or write).
  Future<void> unlock(LocalSecret? secret) async {
    await _repo.setAccessMode(AccessMode.write, secret);
    final accessMode = await _repo.getAccessMode();
    emitUnlessClosed(state.copyWith(accessMode: accessMode));

    if (state.accessMode != AccessMode.blind) {
      await refresh();
    }
  }

  /// Locks the repository (switches it to blind mode)
  Future<void> lock() async {
    await _repo.setAccessMode(AccessMode.blind, null);
    final accessMode = await _repo.getAccessMode();
    emitUnlessClosed(state.copyWith(accessMode: accessMode));
  }

  /// Move this repo to another location on the filesystem.
  Future<void> move(String dstPath) async {
    await _repo.move(dstPath);

    final path = await _repo.getPath();
    final location = RepoLocation.fromDbPath(path);

    // Resubscribe to the event stream
    await _eventSubscription?.cancel();

    if (_eventController.hasListener) {
      _eventSubscription = _repo.events.listen(_eventController.add);
    }

    emitUnlessClosed(state.copyWith(location: location));
  }

  Future<int?> _getFileSize(RepoPath path) async {
    File file;

    try {
      file = await openFile(path);
    } catch (_) {
      // Most common case of an error here is that the file hasn't been synced yet. No need to spam
      // the logs with it.
      return null;
    }

    try {
      return await file.getLength();
    } catch (e, st) {
      loggy.error('Failed to get size of file $path:', e, st);
      return null;
    } finally {
      await file.close();
    }
  }

  /// Copies the file at [sourcePath] (a path inside this repo) to [destinationPath] on local
  /// disk. Unlike [downloadFile], this does not track progress or show user-facing
  /// notifications - it's meant for producing a throwaway local copy (e.g. so a native OS app
  /// can open or share it), not for a user-initiated download.
  Future<void> exportFile({
    required RepoPath sourcePath,
    required String destinationPath,
  }) async {
    final src = await openFile(sourcePath);
    try {
      final dst = io.File(destinationPath);
      await dst.parent.create(recursive: true);

      final sink = dst.openWrite();
      try {
        // Read in bounded chunks: a single read of the whole file would exceed the service's
        // maximum message size for large files.
        int offset = 0;
        while (true) {
          final chunk = await src.read(offset, Constants.exportChunkSize);
          if (chunk.isEmpty) break;

          offset += chunk.length;
          sink.add(chunk);

          if (chunk.length < Constants.exportChunkSize) break;
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
    } finally {
      await src.close();
    }
  }

  Future<void> downloadFile({
    required RepoPath sourcePath,
    required String parentPath,
    required String destinationPath,
  }) async {
    if (state.downloads.containsKey(sourcePath)) {
      _onNotify?.call(S.current.messageFileIsDownloading);
      return;
    }

    try {
      final src = await openFile(sourcePath);

      try {
        final length = await src.getLength();

        final dst = io.File(destinationPath);
        await dst.parent.create(recursive: true);

        // TODO: This fails if the file exists, we should ask the user to confirm if they want to overwrite
        // the existing file.
        final sink = dst.openWrite();

        try {
          int offset = 0;

          final job = Job(0, length);
          emitUnlessClosed(
            state.copyWith(
              downloads: state.downloads.withAdded(sourcePath, job),
            ),
          );

          try {
            while (!job.state.cancel) {
              final chunk = await src.read(offset, Constants.bufferSize);

              offset += chunk.length;

              sink.add(chunk);

              if (chunk.length < Constants.bufferSize) {
                break;
              }

              job.update(offset);
            }
          } finally {
            emitUnlessClosed(
              state.copyWith(
                downloads: state.downloads.withRemoved(sourcePath),
              ),
            );
          }

          _onNotify?.call(S.current.messageDownloadFileLocation(parentPath));
        } finally {
          await sink.flush();
          await sink.close();
        }
      } finally {
        await src.close();
      }
    } catch (e, st) {
      loggy.error('Download file $sourcePath exception: ', e, st);
      _onNotify?.call(S.current.messageDownloadingFileError(sourcePath));
    }
  }

  Future<bool> copyEntry({
    required RepoPath source,
    required RepoPath destination,
    required EntryType type,
    RepoCubit? destinationRepoCubit,
    required bool recursive,
  }) async {
    emitUnlessClosed(state.copyWith(isLoading: true));
    try {
      final result = type == EntryType.file
          ? await _copyFile(source, destination, destinationRepoCubit)
          : await _copyFolder(
              source,
              destination,
              destinationRepoCubit,
              recursive,
            );

      return result;
    } catch (e, st) {
      loggy.error('Move entry from $source to $destination failed', e, st);
      return false;
    } finally {
      await refresh();
    }
  }

  Future<bool> _copyFile(
    RepoPath source,
    RepoPath destination,
    RepoCubit? destinationRepoCubit,
  ) async {
    final originFile = await openFile(source);
    final originFileLength = await originFile.getLength();

    try {
      return await (destinationRepoCubit ?? this).saveFile(
        filePath: destination,
        length: originFileLength,
        fileByteStream: originFile.readStream(),
      );
    } finally {
      await originFile.close();
    }
  }

  Future<bool> _copyFolder(
    RepoPath source,
    RepoPath destination,
    RepoCubit? destinationRepoCubit,
    bool recursive,
  ) async {
    final createFolderOk = await (destinationRepoCubit ?? this).createFolder(
      destination,
    );

    if (createFolderOk && recursive) {
      final contents = await _repo.readDirectory(source.asString());

      for (var entry in contents) {
        final from = source.join(entry.name);
        final to = destination.join(entry.name);
        final copyOk = entry.entryType == EntryType.file
            ? await _copyFile(from, to, destinationRepoCubit)
            : await _copyFolder(from, to, destinationRepoCubit, recursive);

        if (!copyOk) return false;
      }
    }

    return createFolderOk;
  }

  Future<bool> moveEntry({
    required RepoPath source,
    required RepoPath destination,
  }) async {
    emitUnlessClosed(state.copyWith(isLoading: true));

    try {
      await _repo.moveEntry(source.asString(), destination.asString());
      return true;
    } catch (e, st) {
      loggy.debug('Move entry from $source to $destination failed', e, st);
      return false;
    } finally {
      await refresh();
    }
  }

  Future<bool> moveEntryToRepo({
    required RepoCubit destinationRepoCubit,
    required EntryType type,
    required RepoPath source,
    required RepoPath destination,
    required bool recursive,
  }) async {
    emitUnlessClosed(state.copyWith(isLoading: true));
    try {
      if (type == EntryType.file) {
        final moveFileResult = await _moveFileToRepo(
          destinationRepoCubit,
          source,
          destination,
        );

        return moveFileResult;
      }

      final moveFolderResult = await _moveFolderToRepo(
        destinationRepoCubit,
        source,
        destination,
        recursive,
      );

      return moveFolderResult;
    } catch (e, st) {
      loggy.debug('Move entry from $source to $destination failed', e, st);
      return false;
    } finally {
      await destinationRepoCubit.refresh();
      await refresh();
    }
  }

  Future<bool> _moveFileToRepo(
    RepoCubit destinationRepoCubit,
    RepoPath source,
    RepoPath destination,
  ) async {
    final copied = await _copyFile(source, destination, destinationRepoCubit);
    if (copied) {
      await _repo.removeFile(source.asString());
      return true;
    }
    return false;
  }

  Future<bool> _moveFolderToRepo(
    RepoCubit destinationRepoCubit,
    RepoPath source,
    RepoPath destination,
    bool recursive,
  ) async {
    final copied = await _copyFolder(
      source,
      destination,
      destinationRepoCubit,
      recursive,
    );
    if (copied) {
      if (recursive) {
        await _repo.removeDirectory(source.asString(), true);
      }
      return true;
    }
    return false;
  }

  Future<bool> deleteFile(RepoPath filePath) async {
    emitUnlessClosed(state.copyWith(isLoading: true));

    try {
      await _repo.removeFile(filePath.asString());
      return true;
    } catch (e, st) {
      loggy.debug('Delete file $filePath failed', e, st);
      return false;
    } finally {
      await refresh();
    }
  }

  Future<void> refresh({
    SortBy? sortBy = SortBy.name,
    SortDirection? sortDirection = SortDirection.asc,
  }) async {
    final path = state.currentFolder.path;
    bool errorShown = false;

    emitUnlessClosed(state.copyWith(isLoading: true));

    try {
      while (state.canRead) {
        bool success = await _currentFolder.refresh(
          sortBy: sortBy,
          sortDirection: sortDirection,
        );

        if (success) break;
        if (_currentFolder.state.isRoot) break;

        _currentFolder.goUp();

        if (!errorShown) {
          errorShown = true;
          _onNotify?.call(S.current.messageErrorCurrentPathMissing(path));
        }
      }
    } catch (e, st) {
      loggy.error("failed to refresh folder '$path' in repo '$name': ", e, st);
      rethrow;
    } finally {
      emitUnlessClosed(
        state.copyWith(currentFolder: _currentFolder.state, isLoading: false),
      );
    }
  }

  StreamSubscription<void> autoRefresh() =>
      _repo.events.asyncMapSample((_) => refresh()).listen(null);

  Future<File?> _createFile(RepoPath newFilePath) async {
    File? newFile;

    try {
      newFile = await _repo.createFile(newFilePath.asString());
    } catch (e, st) {
      loggy.debug('File creation $newFilePath failed', e, st);
    }

    return newFile;
  }

  Future<File> openFile(RepoPath path) => _repo.openFile(path.asString());
}
