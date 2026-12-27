import 'dart:io';

import 'package:copi/core/domain/copy_scope.dart';
import 'package:copi/core/domain/sync_mode.dart';
import 'package:copi/core/logging/app_failure.dart';
import 'package:copi/core/logging/app_log.dart';
import 'package:copi/features/sync/data/file_hasher.dart';
import 'package:copi/features/sync/data/sync_tree_reader.dart';
import 'package:copi/features/sync/domain/conflict_decision.dart';
import 'package:copi/features/sync/domain/deletion_notice.dart';
import 'package:copi/features/sync/domain/sync_plan.dart';
import 'package:copi/features/sync/domain/sync_progress.dart';
import 'package:copi/features/sync/domain/sync_request.dart';
import 'package:path/path.dart' as p;

/// Сравнивает папки и выполняет план. Отмена не начинает следующий файл.
class SyncEngine {
  SyncEngine(this._log, {this._hasher = const NativeFileHasher()});

  final AppLog _log;
  final FileHasher _hasher;

  /// Сколько записанных файлов уже сверено с источником в этом запуске.
  int _verified = 0;

  /// Нужен, чтобы сообщить о проверке крупного файла: она занимает секунды.
  _ProgressThrottle? _throttle;

  /// С какого размера проверка записанного файла показывается на экране.
  static const verifyShownFrom = 16 * 1024 * 1024;
  ConflictResolver? _onConflict;
  ConflictAction? _forAll;

  /// Источник, который занял другое имя из-за конфликта «оставить оба».
  /// Ключ и значение — относительные пути в назначении.
  final Map<String, String> _aliases = {};

  /// Пути источника, которые пользователь пропустил целиком.
  final Set<String> _skipped = {};

  final Stopwatch _watch = Stopwatch();

  Future<void> run({
    required List<SyncRequest> jobs,
    required CancellationToken cancellation,
    required void Function(SyncProgress progress) onProgress,
    ConflictResolver? onConflict,
    DeletionConfirmer? onConfirmDeletion,
  }) async {
    _onConflict = onConflict;
    _forAll = null;
    _verified = 0;
    _watch
      ..reset()
      ..start();
    _log.info('Sync started: ${jobs.length} pair(s)');
    final placed = <SyncRequest>[];
    for (final job in jobs) {
      _validate(job);
      placed.add(_place(job));
    }

    final throttle = _throttle = _ProgressThrottle(onProgress)
      ..emit(
        const SyncProgress(
          phase: SyncPhase.scanning,
          processedFiles: 0,
          totalFiles: 0,
          processedBytes: 0,
          totalBytes: 0,
          activity: SyncActivity.readingSource,
          count: 0,
        ),
        force: true,
      );
    await Future<void>.delayed(Duration.zero);

    final plans = <_JobPlan>[];
    for (final job in placed) {
      if (cancellation.isCancelled) {
        _finishCancelled(throttle, 0, 0);
        return;
      }
      final scanned = await _scan(
        job,
        throttle: throttle,
        cancellation: cancellation,
      );
      if (scanned == null) {
        _finishCancelled(throttle, 0, 0);
        return;
      }
      final source = scanned.source;
      final destination = scanned.destination;
      final caseInsensitive = scanned.caseInsensitive;
      _log.info(
        'Scanned ${source.files.length} source files and ${destination.files.length} destination files'
        '${caseInsensitive ? ' (destination ignores letter case)' : ''}'
        '${_ignoredNote(source, destination)}',
      );
      var differs = const <String>{};
      if (job.deepCheck) {
        final checked = await _deepCheck(
          job,
          source,
          destination,
          throttle,
          cancellation,
        );
        if (checked == null) {
          _finishCancelled(throttle, 0, 0);
          return;
        }
        differs = checked;
      }
      throttle.emit(
        const SyncProgress(
          phase: SyncPhase.scanning,
          processedFiles: 0,
          totalFiles: 0,
          processedBytes: 0,
          totalBytes: 0,
          activity: SyncActivity.planning,
        ),
        force: true,
      );
      await Future<void>.delayed(Duration.zero);
      final operations = planOperations(
        source: source,
        destination: destination,
        mode: job.mode,
        caseInsensitive: caseInsensitive,
        contentDiffers: differs,
      );
      _logPlan(job, operations);
      plans.add(_JobPlan(job: job, operations: operations));
    }

    // Зеркало «Только содержимое» стирает в выбранной папке всё чужое,
    // поэтому до первой записи просим подтверждение.
    if (onConfirmDeletion != null) {
      for (final plan in plans) {
        if (plan.job.mode != SyncMode.mirror ||
            plan.job.scope != CopyScope.contents) {
          continue;
        }
        final doomed = plan.operations
            .where((operation) => operation.action == PlannedAction.deleteFile)
            .length;
        if (doomed == 0) {
          continue;
        }
        final confirmed = await onConfirmDeletion(
          DeletionNotice(
            destinationPath: plan.job.destinationPath,
            fileCount: doomed,
          ),
        );
        if (!confirmed) {
          _log.info(
            'Deletion of $doomed file(s) was declined, nothing changed',
          );
          _finishCancelled(throttle, 0, 0);
          return;
        }
      }
    }

    final operations = [
      for (final plan in plans) ...plan.operations.where(_countsInProgress),
    ];
    final totalFiles = operations.length;
    final totalBytes = operations.fold<int>(
      0,
      (sum, operation) =>
          operation.action == PlannedAction.copy ? sum + operation.size : sum,
    );
    var processedFiles = 0;
    var processedBytes = 0;
    var copied = 0;
    var skipped = 0;
    var removed = 0;
    SyncPhase? phase;

    for (final plan in plans) {
      _aliases.clear();
      _skipped.clear();
      for (final operation in plan.operations) {
        if (cancellation.isCancelled) {
          _finishCancelled(
            throttle,
            processedFiles,
            totalFiles,
            processedBytes: processedBytes,
            totalBytes: totalBytes,
          );
          return;
        }
        if (!_countsInProgress(operation)) {
          // Переименования и папки не файлы: прогресс их не считает.
          final outcome = await _perform(plan.job, operation, cancellation);
          _logOutcome(outcome, operation);
          continue;
        }
        final nextPhase = switch (operation.action) {
          PlannedAction.copy ||
          PlannedAction.rename ||
          PlannedAction.createDirectory => SyncPhase.copying,
          PlannedAction.deleteFile ||
          PlannedAction.deleteDirectory => SyncPhase.deleting,
        };
        final phaseChanged = phase != nextPhase;
        phase = nextPhase;
        throttle.emit(
          SyncProgress(
            phase: nextPhase,
            processedFiles: processedFiles,
            totalFiles: totalFiles,
            processedBytes: processedBytes,
            totalBytes: totalBytes,
            currentFile: operation.relativePath,
          ),
          force: phaseChanged,
        );
        final outcome = await _perform(plan.job, operation, cancellation);
        processedFiles += 1;
        if (outcome.wrote) {
          processedBytes += operation.size;
        }
        if (operation.action == PlannedAction.copy) {
          outcome.wrote ? copied += 1 : skipped += 1;
        } else {
          removed += 1;
        }
        _logOutcome(outcome, operation);
        throttle.emit(
          SyncProgress(
            phase: nextPhase,
            processedFiles: processedFiles,
            totalFiles: totalFiles,
            processedBytes: processedBytes,
            totalBytes: totalBytes,
            currentFile: operation.relativePath,
          ),
          force: true,
        );
        await Future<void>.delayed(Duration.zero);
      }
    }

    throttle.emit(
      SyncProgress(
        phase: SyncPhase.done,
        processedFiles: totalFiles,
        totalFiles: totalFiles,
        processedBytes: totalBytes,
        totalBytes: totalBytes,
      ),
      force: true,
    );
    _log.info(
      'Sync finished in ${_seconds()}: copied $copied file(s) '
      '($processedBytes bytes), skipped $skipped, removed $removed, '
      'verified $_verified file(s) against the source',
    );
  }

  /// Что собирается сделать запуск. По этой строке видно причину любого
  /// удаления ещё до первой записи.
  void _logPlan(SyncRequest job, List<PlannedOperation> operations) {
    int count(PlannedAction action) =>
        operations.where((operation) => operation.action == action).length;
    final bytes = operations
        .where((operation) => operation.action == PlannedAction.copy)
        .fold<int>(0, (sum, operation) => sum + operation.size);
    _log.info(
      'Plan ${_log.path(job.sourcePath)} -> ${_log.path(job.destinationPath)} '
      '(${job.mode.name}, ${job.scope.name}): '
      'copy ${count(PlannedAction.copy)} ($bytes bytes), '
      'rename ${count(PlannedAction.rename)}, '
      'new folders ${count(PlannedAction.createDirectory)}, '
      'remove files ${count(PlannedAction.deleteFile)}, '
      'remove folders ${count(PlannedAction.deleteDirectory)}',
    );
  }

  void _logOutcome(_Outcome outcome, PlannedOperation operation) {
    final line = _line(outcome.log, operation);
    outcome.routine ? _log.routine(line) : _log.info(line);
  }

  /// Строка журнала про одну операцию. Пути в ней скрываются настройкой.
  String _line(String log, PlannedOperation operation) {
    var line = log;
    final from = operation.renamedFrom;
    if (from != null) {
      line = line.replaceAll(from, _log.path(from));
    }
    return line.replaceAll(
      operation.relativePath,
      _log.path(operation.relativePath),
    );
  }

  String _ignoredNote(SyncTree source, SyncTree destination) {
    final count = source.metadataFiles + destination.metadataFiles;
    return count == 0
        ? ''
        : ', ignored $count system companion file(s) "._*" '
              '(source ${source.metadataFiles}, destination '
              '${destination.metadataFiles})';
  }

  String _seconds() =>
      '${(_watch.elapsedMilliseconds / 1000).toStringAsFixed(1)} s';

  void _validate(SyncRequest job) {
    final source = Directory(job.sourcePath);
    final parent = Directory(job.destinationPath);
    try {
      if (!source.existsSync()) {
        _log.abort(
          AppFailureCode.accessDenied,
          message: 'Source is unavailable. Nothing was copied.',
        );
      }
      if (!parent.existsSync()) {
        _log.abort(
          AppFailureCode.destinationUnavailable,
          message: 'Destination unavailable. Nothing was deleted.',
        );
      }
      final copyRoot = _copyRoot(job);
      final sourcePath = source.resolveSymbolicLinksSync();
      if (p.equals(sourcePath, copyRoot) ||
          p.isWithin(sourcePath, copyRoot) ||
          p.isWithin(copyRoot, sourcePath)) {
        _log.abort(
          AppFailureCode.sameLocation,
          message: 'Source and destination are the same folder.',
        );
      }
    } on FileSystemException catch (error, stackTrace) {
      _log.abort(
        AppFailureCode.destinationUnavailable,
        message: 'Could not open the folders. Nothing was copied.',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Источник ложится в выбранное место: папкой или только содержимым.
  SyncRequest _place(SyncRequest job) {
    try {
      final copyRoot = _copyRoot(job);
      Directory(copyRoot).createSync();
      return SyncRequest(
        sourcePath: Directory(job.sourcePath).resolveSymbolicLinksSync(),
        destinationPath: copyRoot,
        mode: job.mode,
        scope: job.scope,
        deepCheck: job.deepCheck,
      );
    } on FileSystemException catch (error, stackTrace) {
      _log.abort(
        AppFailureCode.destinationUnavailable,
        message: 'Destination unavailable. Nothing was deleted.',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  String _copyRoot(SyncRequest job) {
    final source = Directory(job.sourcePath).resolveSymbolicLinksSync();
    final parent = Directory(job.destinationPath).resolveSymbolicLinksSync();
    return copyDestination(
      sourcePath: source,
      destinationPath: parent,
      scope: job.scope,
    );
  }

  /// Читает источник и копию в отдельном изоляте и показывает, сколько уже
  /// найдено. `null`, если запуск отменили посреди обхода.
  Future<FolderScan?> _scan(
    SyncRequest job, {
    required _ProgressThrottle throttle,
    required CancellationToken cancellation,
  }) async {
    SyncProgress reading(bool inSource, int seen) => SyncProgress(
      phase: SyncPhase.scanning,
      processedFiles: 0,
      totalFiles: 0,
      processedBytes: 0,
      totalBytes: 0,
      activity: inSource
          ? SyncActivity.readingSource
          : SyncActivity.readingDestination,
      count: seen,
    );
    throttle.emit(reading(true, 0), force: true);
    try {
      return await scanFoldersInBackground(
        source: job.sourcePath,
        destination: job.destinationPath,
        onProgress: (inSource, seen) {
          // Переход к копии показываем сразу, не ждём паузы между событиями.
          throttle.emit(reading(inSource, seen), force: seen == 0);
        },
        isCancelled: () => cancellation.isCancelled,
      );
    } on FolderScanException catch (error, stackTrace) {
      final root = error.inSource ? job.sourcePath : job.destinationPath;
      _log.abort(
        error.inSource
            ? AppFailureCode.accessDenied
            : AppFailureCode.destinationUnavailable,
        message: error.inSource
            ? 'Could not read ${_log.path(root)}. Nothing was copied.'
            : 'Could not read ${_log.path(root)}. Nothing was deleted.',
        cause: error.cause,
        stackTrace: stackTrace,
      );
    }
  }

  Future<_Outcome> _perform(
    SyncRequest job,
    PlannedOperation operation,
    CancellationToken cancellation,
  ) async {
    final label = '${operation.action.name} ${operation.relativePath}';
    switch (operation.action) {
      case PlannedAction.rename:
        return _rename(job, operation);
      case PlannedAction.createDirectory:
        return _createDirectory(job, operation, cancellation);
      case PlannedAction.copy:
        if (_isSkipped(operation.relativePath)) {
          return _Outcome(log: 'skip ${operation.relativePath}');
        }
        return _copy(
          job,
          operation,
          _join(job.destinationPath, _mapped(operation.relativePath)),
          cancellation,
        );
      case PlannedAction.deleteFile:
        _deleteFile(
          _join(job.destinationPath, operation.relativePath),
          operation.relativePath,
        );
        return _Outcome(log: label);
      case PlannedAction.deleteDirectory:
        _deleteDirectory(
          _join(job.destinationPath, operation.relativePath),
          operation.relativePath,
        );
        return _Outcome(log: label);
    }
  }

  /// Тот же объект, но с другим регистром или юникод-формой имени.
  /// Идёт через временное имя: так работает и на дисках без учёта регистра.
  Future<_Outcome> _rename(SyncRequest job, PlannedOperation operation) async {
    final from = _join(job.destinationPath, operation.renamedFrom ?? '');
    final to = _join(job.destinationPath, operation.relativePath);
    try {
      final kind = _kind(from);
      if (kind == FileSystemEntityType.notFound) {
        return _Outcome(log: 'rename skipped ${operation.relativePath}');
      }
      final temporary = p.join(
        p.dirname(to),
        '.copi-rename-${DateTime.now().microsecondsSinceEpoch}',
      );
      _renameEntity(kind, from, temporary);
      if (_kind(to) != FileSystemEntityType.notFound) {
        // На это имя уже лежит другая запись. Её не затираем.
        _renameEntity(kind, temporary, from);
        _log.abort(
          AppFailureCode.fileFailed,
          message:
              'Could not rename ${_log.path(operation.renamedFrom ?? '')}: '
              '${_log.path(operation.relativePath)} is taken',
        );
      }
      _renameEntity(kind, temporary, to);
      return _Outcome(
        log: 'rename ${operation.renamedFrom} -> ${operation.relativePath}',
      );
    } on FileSystemException catch (error, stackTrace) {
      _log.abort(
        AppFailureCode.fileFailed,
        message: 'Could not rename ${_log.path(operation.relativePath)}',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  void _renameEntity(FileSystemEntityType kind, String from, String to) {
    switch (kind) {
      case FileSystemEntityType.directory:
        Directory(from).renameSync(to);
      case FileSystemEntityType.link:
        Link(from).renameSync(to);
      default:
        File(from).renameSync(to);
    }
  }

  /// Создаёт папку, в том числе пустую. Если на её месте лежит файл или
  /// ссылка, то в зеркале их заменяют, а в «Новом и изменённом» спрашивают.
  Future<_Outcome> _createDirectory(
    SyncRequest job,
    PlannedOperation operation,
    CancellationToken cancellation,
  ) async {
    final relative = operation.relativePath;
    if (_isSkipped(relative)) {
      return _Outcome(log: 'skip $relative');
    }
    var mapped = _mapped(relative);
    var target = _join(job.destinationPath, mapped);
    try {
      _guardParents(job, target);
      final kind = _kind(target);
      if (kind == FileSystemEntityType.directory) {
        return _Outcome(routine: true, log: 'folder $mapped');
      }
      if (kind != FileSystemEntityType.notFound) {
        final action = await _resolveType(job, relative);
        if (cancellation.isCancelled || action == ConflictAction.skip) {
          _skipped.add(relative);
          return _Outcome(log: 'skip $relative');
        }
        if (action == ConflictAction.keepBoth) {
          target = _duplicate(target);
          mapped = _relativeTo(job, target);
          _aliases[relative] = mapped;
        } else {
          _removeEntry(target, kind);
        }
      }
      Directory(target).createSync(recursive: true);
      return _Outcome(routine: true, log: 'folder $mapped');
    } on FileSystemException catch (error, stackTrace) {
      _log.abort(
        AppFailureCode.fileFailed,
        message: 'Could not create ${_log.path(relative)}',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Зеркало должно стать точной копией источника, поэтому заменяет любую
  /// отличающуюся запись само. «Новое и изменённое» спрашивает.
  Future<ConflictAction> _resolveType(SyncRequest job, String relativePath) =>
      job.mode == SyncMode.mirror
      ? Future.value(ConflictAction.replace)
      : _resolve(relativePath);

  void _removeEntry(String target, FileSystemEntityType kind) {
    switch (kind) {
      case FileSystemEntityType.directory:
        Directory(target).deleteSync(recursive: true);
      case FileSystemEntityType.link:
        Link(target).deleteSync();
      default:
        File(target).deleteSync();
    }
  }

  /// Путь в назначении с учётом «оставить оба» для целой папки.
  String _mapped(String relative) {
    for (final alias in _aliases.entries) {
      if (relative == alias.key) {
        return alias.value;
      }
      if (relative.startsWith('${alias.key}/')) {
        return '${alias.value}${relative.substring(alias.key.length)}';
      }
    }
    return relative;
  }

  bool _isSkipped(String relative) => _skipped.any(
    (skipped) => relative == skipped || relative.startsWith('$skipped/'),
  );

  String _relativeTo(SyncRequest job, String absolute) =>
      p.split(p.relative(absolute, from: job.destinationPath)).join('/');

  /// Запись не идёт через символическую ссылку внутри назначения: она
  /// может вести за пределы выбранного места.
  void _guardParents(SyncRequest job, String target) {
    final root = job.destinationPath;
    var current = p.dirname(target);
    while (current != root && p.isWithin(root, current)) {
      if (_kind(current) == FileSystemEntityType.link) {
        _log.abort(
          AppFailureCode.fileFailed,
          message: 'Refusing to write through the link ${_log.path(current)}',
        );
      }
      current = p.dirname(current);
    }
  }

  Future<_Outcome> _copy(
    SyncRequest job,
    PlannedOperation operation,
    String target,
    CancellationToken cancellation,
  ) async {
    try {
      return await _copyUnlocked(job, operation, target, cancellation);
    } on FileSystemException catch (error, stackTrace) {
      _log.abort(
        AppFailureCode.fileFailed,
        message: 'Could not copy ${_log.path(operation.relativePath)}',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<_Outcome> _copyUnlocked(
    SyncRequest job,
    PlannedOperation operation,
    String target,
    CancellationToken cancellation,
  ) async {
    _guardParents(job, target);
    final linkTarget = operation.linkTarget;
    if (linkTarget != null) {
      return _copyLink(job, operation, target, linkTarget, cancellation);
    }
    final source = File(_join(job.sourcePath, operation.relativePath));
    final kind = _kind(target);
    if (kind == FileSystemEntityType.directory) {
      // Папка на месте файла: зеркало заменяет её, иначе вопрос.
      final action = await _resolveType(job, operation.relativePath);
      if (cancellation.isCancelled || action == ConflictAction.skip) {
        return _Outcome(log: 'skip ${operation.relativePath}');
      }
      if (action == ConflictAction.keepBoth) {
        final copyPath = _duplicate(target);
        await _write(source, copyPath);
        return _Outcome(
          wrote: true,
          log: 'keepBoth ${operation.relativePath} -> ${p.basename(copyPath)}',
        );
      }
      Directory(target).deleteSync(recursive: true);
      await _write(source, target);
      return _Outcome(
        wrote: true,
        log: 'replace folder ${operation.relativePath}',
      );
    }
    if (kind == FileSystemEntityType.link) {
      Link(target).deleteSync();
      await _write(source, target);
      return _Outcome(
        wrote: true,
        routine: true,
        log: 'copy ${operation.relativePath}',
      );
    }
    if (kind == FileSystemEntityType.notFound) {
      await _write(source, target);
      return _Outcome(
        wrote: true,
        routine: true,
        log: 'copy ${operation.relativePath}',
      );
    }
    if (kind != FileSystemEntityType.file) {
      final copyPath = _duplicate(target);
      await _write(source, copyPath);
      return _Outcome(
        wrote: true,
        log: 'keepBoth ${operation.relativePath} -> ${p.basename(copyPath)}',
      );
    }
    final action = await _resolveType(job, operation.relativePath);
    if (cancellation.isCancelled) {
      return _Outcome(log: 'skip ${operation.relativePath}');
    }
    switch (action) {
      case ConflictAction.skip:
        return _Outcome(log: 'skip ${operation.relativePath}');
      case ConflictAction.replace:
        await _replace(source, target);
        return _Outcome(wrote: true, log: 'replace ${operation.relativePath}');
      case ConflictAction.keepBoth:
        final copyPath = _duplicate(target);
        await _write(source, copyPath);
        return _Outcome(
          wrote: true,
          log: 'keepBoth ${operation.relativePath} -> ${p.basename(copyPath)}',
        );
    }
  }

  Future<_Outcome> _copyLink(
    SyncRequest job,
    PlannedOperation operation,
    String target,
    String linkTarget,
    CancellationToken cancellation,
  ) async {
    final kind = _kind(target);
    if (kind == FileSystemEntityType.notFound) {
      _createLink(target, linkTarget);
      return _Outcome(
        wrote: true,
        routine: true,
        log: 'link ${operation.relativePath}',
      );
    }
    if (kind == FileSystemEntityType.link) {
      final existing = Link(target);
      if (existing.targetSync() == linkTarget) {
        return _Outcome(
          routine: true,
          log: 'link unchanged ${operation.relativePath}',
        );
      }
      existing.deleteSync();
      _createLink(target, linkTarget);
      return _Outcome(
        wrote: true,
        routine: true,
        log: 'link ${operation.relativePath}',
      );
    }
    if (kind == FileSystemEntityType.directory) {
      final action = await _resolveType(job, operation.relativePath);
      if (cancellation.isCancelled || action == ConflictAction.skip) {
        return _Outcome(log: 'skip ${operation.relativePath}');
      }
      if (action == ConflictAction.keepBoth) {
        final copyPath = _duplicate(target);
        _createLink(copyPath, linkTarget);
        return _Outcome(
          wrote: true,
          log: 'keepBoth ${operation.relativePath} -> ${p.basename(copyPath)}',
        );
      }
      Directory(target).deleteSync(recursive: true);
      _createLink(target, linkTarget);
      return _Outcome(
        wrote: true,
        routine: true,
        log: 'link ${operation.relativePath}',
      );
    }
    final action = await _resolveType(job, operation.relativePath);
    if (cancellation.isCancelled || action == ConflictAction.skip) {
      return _Outcome(log: 'skip ${operation.relativePath}');
    }
    if (action == ConflictAction.keepBoth) {
      final copyPath = _duplicate(target);
      _createLink(copyPath, linkTarget);
      return _Outcome(
        wrote: true,
        log: 'keepBoth ${operation.relativePath} -> ${p.basename(copyPath)}',
      );
    }
    File(target).deleteSync();
    _createLink(target, linkTarget);
    return _Outcome(
      wrote: true,
      routine: true,
      log: 'link ${operation.relativePath}',
    );
  }

  void _createLink(String path, String linkTarget) {
    Directory(p.dirname(path)).createSync(recursive: true);
    Link(path).createSync(linkTarget);
  }

  void _deleteFile(String target, String relativePath) {
    try {
      final kind = _kind(target);
      if (kind == FileSystemEntityType.link) {
        Link(target).deleteSync();
        return;
      }
      if (kind == FileSystemEntityType.file) {
        File(target).deleteSync();
      }
    } on FileSystemException catch (error, stackTrace) {
      _log.abort(
        AppFailureCode.fileFailed,
        message: 'Could not delete ${_log.path(relativePath)}',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  void _deleteDirectory(String target, String relativePath) {
    try {
      if (_kind(target) != FileSystemEntityType.directory) {
        return;
      }
      final directory = Directory(target);
      if (directory.listSync(followLinks: false).isEmpty) {
        directory.deleteSync();
      }
    } on FileSystemException catch (error, stackTrace) {
      _log.abort(
        AppFailureCode.fileFailed,
        message: 'Could not delete ${_log.path(relativePath)}',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  Future<ConflictAction> _resolve(String relativePath) async {
    final remembered = _forAll;
    if (remembered != null) {
      return remembered;
    }
    final resolver = _onConflict;
    if (resolver == null) {
      return ConflictAction.replace;
    }
    final decision = await resolver(relativePath);
    if (decision.applyToAll) {
      _forAll = decision.action;
    }
    return decision.action;
  }

  /// Пишет копию и сразу сверяет её с источником по хешу. При расхождении
  /// пробует ещё раз (источник мог измениться посреди копирования), а если
  /// и тогда не совпало, убирает плохую копию и останавливает запуск. Так
  /// битая запись не заменит хороший файл: при замене это временный файл.
  Future<void> _write(File source, String target) async {
    Directory(p.dirname(target)).createSync(recursive: true);
    for (var attempt = 1; ; attempt++) {
      await source.copy(target);
      _announceVerification(source);
      final hashes = await Future.wait([
        _hasher.hash(source.path),
        _hasher.hash(target, uncached: true),
      ]);
      if (hashes[0] == hashes[1]) {
        _verified += 1;
        return;
      }
      if (attempt >= 2) {
        try {
          File(target).deleteSync();
        } on FileSystemException {
          // Плохую копию не удалось убрать: ошибка ниже всё равно скажет о ней.
        }
        _log.abort(
          AppFailureCode.verificationFailed,
          message:
              'Copy of ${_log.path(source.path)} does not match the '
              'source after $attempt attempts. The bad copy was removed.',
        );
      }
      _log.warning(
        'Copy of ${_log.path(source.path)} does not match the source, '
        'trying once more',
      );
    }
  }

  void _announceVerification(File source) {
    final throttle = _throttle;
    final latest = throttle?.latest;
    if (throttle == null ||
        latest == null ||
        source.lengthSync() < verifyShownFrom) {
      return;
    }
    throttle.emit(latest.withActivity(SyncActivity.verifying), force: true);
  }

  /// Сверяет по хешу файлы, у которых совпали размер и дата. Возвращает пути
  /// источника с разным содержимым или `null`, если запуск отменили.
  Future<Set<String>?> _deepCheck(
    SyncRequest job,
    SyncTree source,
    SyncTree destination,
    _ProgressThrottle throttle,
    CancellationToken cancellation,
  ) async {
    final candidates = <FileSnapshot>[
      for (final file in source.files.values)
        if (destination.files[file.relativePath] case final other?
            when sameFileSnapshot(file, other))
          file,
    ];
    final totalBytes = candidates.fold<int>(0, (sum, f) => sum + f.size);
    final clock = Stopwatch()..start();
    final differs = <String>{};
    var doneBytes = 0;
    var doneFiles = 0;
    for (final file in candidates) {
      if (cancellation.isCancelled) {
        return null;
      }
      throttle.emit(
        SyncProgress(
          phase: SyncPhase.checking,
          processedFiles: doneFiles,
          totalFiles: candidates.length,
          processedBytes: doneBytes,
          totalBytes: totalBytes,
          currentFile: file.relativePath,
        ),
        force: doneFiles == 0,
      );
      final hashes = await Future.wait([
        _hasher.hash(_join(job.sourcePath, file.relativePath), uncached: true),
        _hasher.hash(
          _join(job.destinationPath, file.relativePath),
          uncached: true,
        ),
      ]);
      if (hashes[0] != hashes[1]) {
        differs.add(file.relativePath);
        _log.info(
          'Content differs although size and date match: '
          '${_log.path(file.relativePath)}',
        );
      }
      doneFiles += 1;
      doneBytes += file.size;
    }
    _log.info(
      'Deep check: compared ${candidates.length} file(s) ($totalBytes bytes) '
      'in ${(clock.elapsedMilliseconds / 1000).toStringAsFixed(1)} s, '
      '${differs.length} differ',
    );
    return differs;
  }

  /// Сначала пишет копию рядом. Старый файл удаляется только после этого.
  Future<void> _replace(File source, String target) async {
    final partial = p.join(
      p.dirname(target),
      '.${p.basename(target)}.copi-partial',
    );
    try {
      await _write(source, partial);
      final existing = File(target);
      if (existing.existsSync()) {
        existing.deleteSync();
      }
      File(partial).renameSync(target);
    } on FileSystemException {
      await _restorePartial(partial, target);
      rethrow;
    }
  }

  Future<void> _restorePartial(String partial, String target) async {
    final copied = File(partial);
    if (!copied.existsSync()) {
      return;
    }
    try {
      if (File(target).existsSync()) {
        copied.deleteSync();
        return;
      }
      copied.renameSync(target);
    } on FileSystemException catch (error, stackTrace) {
      _log.error(
        'Could not remove partial copy $partial',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Свободное имя рядом: `photo.jpg` становится `photo (1).jpg`.
  String _duplicate(String target) {
    final directory = p.dirname(target);
    final name = p.basenameWithoutExtension(target);
    final extension = p.extension(target);
    var index = 1;
    while (_kind(p.join(directory, '$name ($index)$extension')) !=
        FileSystemEntityType.notFound) {
      index += 1;
    }
    return p.join(directory, '$name ($index)$extension');
  }

  FileSystemEntityType _kind(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false);

  void _finishCancelled(
    _ProgressThrottle throttle,
    int processedFiles,
    int totalFiles, {
    int processedBytes = 0,
    int totalBytes = 0,
  }) {
    _log.info(
      'Sync cancelled after ${_seconds()}: $processedFiles of $totalFiles '
      'done ($processedBytes of $totalBytes bytes)',
    );
    throttle.emit(
      SyncProgress(
        phase: SyncPhase.cancelled,
        processedFiles: processedFiles,
        totalFiles: totalFiles,
        processedBytes: processedBytes,
        totalBytes: totalBytes,
      ),
      force: true,
    );
  }

  String _join(String root, String relative) =>
      p.joinAll([root, ...relative.split('/')]);
}

/// Файлы и удаления видны в прогрессе. Переименования и папки — нет.
bool _countsInProgress(PlannedOperation operation) =>
    operation.action != PlannedAction.rename &&
    operation.action != PlannedAction.createDirectory;

class _Outcome {
  const _Outcome({required this.log, this.wrote = false, this.routine = false});

  final bool wrote;
  final String log;

  /// Обычное копирование файла или создание папки. На экране логов такая
  /// строка есть, в файл логов она не попадает: итог и план уже считают их.
  final bool routine;
}

class _JobPlan {
  const _JobPlan({required this.job, required this.operations});

  final SyncRequest job;
  final List<PlannedOperation> operations;
}

class _ProgressThrottle {
  _ProgressThrottle(this._emit);

  final void Function(SyncProgress progress) _emit;
  DateTime? _last;

  /// Последний показанный снимок.
  SyncProgress? latest;

  void emit(SyncProgress progress, {bool force = false}) {
    final now = DateTime.now();
    final last = _last;
    final due =
        last == null ||
        now.difference(last) >= const Duration(milliseconds: 100);
    if (!force && !due) {
      return;
    }
    _last = now;
    latest = progress;
    _emit(progress);
  }
}
