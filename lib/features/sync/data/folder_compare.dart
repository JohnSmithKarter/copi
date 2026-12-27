import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:copi/core/domain/copy_scope.dart';
import 'package:copi/core/domain/sync_mode.dart';
import 'package:copi/core/logging/app_failure.dart';
import 'package:copi/core/logging/app_log.dart';
import 'package:copi/features/sync/data/filesystem_case.dart';
import 'package:copi/features/sync/data/sync_tree_reader.dart';
import 'package:copi/features/sync/domain/compare_progress.dart';
import 'package:copi/features/sync/domain/folder_difference.dart';
import 'package:copi/features/sync/domain/sync_plan.dart';
import 'package:copi/features/sync/domain/sync_request.dart';
import 'package:path/path.dart' as p;
import 'package:talker/talker.dart';

/// Результат сравнения одной пары.
class PairComparison {
  const PairComparison({
    required this.sourceRoot,
    required this.destinationRoot,
    required this.destinationExists,
    required this.differences,
  });

  /// Откуда сравнивали.
  final String sourceRoot;

  /// С чем сравнивали: туда же, куда запуск положил бы копию.
  final String destinationRoot;

  /// `false`, если копии на диске ещё нет: тогда всё в источнике «новое».
  final bool destinationExists;

  final List<FolderDifference> differences;
}

/// Сравнение в другом изоляте. На вход только строки, на выход тоже.
///
/// Ключ `error` — код [AppFailureCode]. Ключ `pairs` — списки строк
/// `вид<TAB>путь`. Ключ `roots` — по паре `источник`, `копия`, `есть ли копия`
/// (`1` или `0`), в том же порядке, что и `pairs`.
Map<String, Object?> comparePayload(
  List<Map<String, String>> jobs, {
  void Function(CompareProgress progress)? onProgress,
}) {
  final log = AppLog(Talker(settings: TalkerSettings(useConsoleLogs: false)));
  try {
    final requests = [
      for (final job in jobs)
        SyncRequest(
          sourcePath: job['source'] ?? '',
          destinationPath: job['destination'] ?? '',
          mode: SyncMode.mirror,
          scope: CopyScope.values.byName(job['scope'] ?? ''),
        ),
    ];
    final results = FolderCompare(
      log,
      onProgress: onProgress,
    ).compareDetailed(requests);
    return {
      'pairs': [
        for (final result in results)
          [
            for (final item in result.differences)
              '${item.kind.name}\t${item.relativePath}',
          ],
      ],
      'roots': [
        for (final result in results)
          [
            result.sourceRoot,
            result.destinationRoot,
            if (result.destinationExists) '1' else '0',
          ],
      ],
    };
  } on AppFailure catch (error) {
    return {'error': error.code.name};
  } on Object {
    return {'error': AppFailureCode.unexpected.name};
  }
}

/// Сравнивает источник с тем местом, куда его кладёт запуск, и ничего не
/// создаёт на диске.
///
/// Для «Переносить папку» это папка с именем источника внутри выбранного
/// места, для «Только содержимое» само выбранное место. Остальное, что лежит
/// на диске рядом, в сравнение не попадает. Файл тот же, если совпали байты.
/// Дата не учитывается.
class FolderCompare {
  const FolderCompare(this._log, {this.onProgress});

  final AppLog _log;

  /// Получает ход сравнения не чаще десяти раз в секунду.
  final void Function(CompareProgress progress)? onProgress;

  List<List<FolderDifference>> compare(List<SyncRequest> jobs) => [
    for (final result in compareDetailed(jobs)) result.differences,
  ];

  List<PairComparison> compareDetailed(List<SyncRequest> jobs) {
    _log.info('Compare started: ${jobs.length} pair(s)');
    final results = <PairComparison>[];
    for (var index = 0; index < jobs.length; index++) {
      results.add(_compareJob(jobs[index], index, jobs.length));
    }
    _log.info('Compare finished');
    return results;
  }

  PairComparison _compareJob(SyncRequest job, int index, int count) {
    final sourceDir = Directory(job.sourcePath);
    final parentDir = Directory(job.destinationPath);
    try {
      if (!sourceDir.existsSync()) {
        _log.abort(
          AppFailureCode.accessDenied,
          message: 'Source is unavailable. Nothing was compared.',
        );
      }
      if (!parentDir.existsSync()) {
        _log.abort(
          AppFailureCode.destinationUnavailable,
          message: 'Destination unavailable. Nothing was compared.',
        );
      }
      final sourcePath = sourceDir.resolveSymbolicLinksSync();
      final parentPath = parentDir.resolveSymbolicLinksSync();
      final copyRoot = copyDestination(
        sourcePath: sourcePath,
        destinationPath: parentPath,
        scope: job.scope,
      );
      if (p.equals(sourcePath, copyRoot) ||
          p.isWithin(sourcePath, copyRoot) ||
          p.isWithin(copyRoot, sourcePath)) {
        _log.abort(
          AppFailureCode.sameLocation,
          message: 'Source and destination are the same folder.',
        );
      }
      final exists = Directory(copyRoot).existsSync();
      final report = _Report(onProgress, index, count)
        ..reading(CompareStage.readingSource, 0, force: true);
      final sourceTree = _read(
        sourcePath,
        source: true,
        onSeen: (seen) => report.reading(CompareStage.readingSource, seen),
      );
      report.reading(CompareStage.readingCopy, 0, force: true);
      final destinationTree = exists
          ? _read(
              copyRoot,
              source: false,
              onSeen: (seen) => report.reading(CompareStage.readingCopy, seen),
            )
          : const SyncTree(files: {}, directories: {});
      final differences = compareTrees(
        source: sourceTree,
        destination: destinationTree,
        caseInsensitive: exists && isCaseInsensitiveByLookup(copyRoot),
        onCandidates: report.comparing,
        sameFile: (sourceFile, destinationFile) => _sameBytes(
          sourceRoot: sourcePath,
          destinationRoot: copyRoot,
          sourceFile: sourceFile,
          destinationFile: destinationFile,
          report: report,
        ),
      );
      report.finish();
      _log.info(
        'Compared ${sourceTree.files.length} source and '
        '${destinationTree.files.length} copy files: '
        '${differences.where((d) => d.kind == DifferenceKind.added).length} new, '
        '${differences.where((d) => d.kind == DifferenceKind.changed).length} changed, '
        '${differences.where((d) => d.kind == DifferenceKind.removed).length} removed'
        '${exists ? '' : ' (no copy on the disk yet)'}',
      );
      return PairComparison(
        sourceRoot: sourcePath,
        destinationRoot: copyRoot,
        destinationExists: exists,
        differences: differences,
      );
    } on FileSystemException catch (error, stackTrace) {
      _log.abort(
        AppFailureCode.destinationUnavailable,
        message: 'Could not open the folders. Nothing was compared.',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }

  SyncTree _read(
    String root, {
    required bool source,
    void Function(int seen)? onSeen,
  }) {
    try {
      return scanSyncTree(root, onProgress: onSeen);
    } on FileSystemException catch (error, stackTrace) {
      _log.abort(
        source
            ? AppFailureCode.accessDenied
            : AppFailureCode.destinationUnavailable,
        message: 'Could not read ${_log.path(root)}. Nothing was compared.',
        cause: error,
        stackTrace: stackTrace,
      );
    }
  }
}

/// Одинаковые байты. Дата не читается. Разный размер сразу означает разницу.
bool _sameBytes({
  required String sourceRoot,
  required String destinationRoot,
  required FileSnapshot sourceFile,
  required FileSnapshot destinationFile,
  _Report? report,
}) {
  if (sourceFile.size != destinationFile.size) {
    return false;
  }
  if (sourceFile.size == 0) {
    return true;
  }
  final source = File(p.join(sourceRoot, sourceFile.relativePath)).openSync();
  RandomAccessFile? destination;
  try {
    destination = File(p.join(destinationRoot, destinationFile.relativePath))
        .openSync();
    var read = 0;
    final same = _readsMatch(source, destination, (bytes) {
      read += bytes;
      report?.bytesRead(bytes);
    });
    // Файл, который не совпал, дочитан не до конца: остаток засчитывается.
    report?.fileDone(sourceFile.size - read);
    return same;
  } finally {
    source.closeSync();
    destination?.closeSync();
  }
}

bool _readsMatch(
  RandomAccessFile source,
  RandomAccessFile destination,
  void Function(int bytes)? onBytes,
) {
  const chunk = 65536;
  while (true) {
    final left = source.readSync(chunk);
    final right = destination.readSync(chunk);
    onBytes?.call(left.length);
    if (!_bytesEqual(left, right)) {
      return false;
    }
    if (left.isEmpty) {
      return true;
    }
  }
}

bool _bytesEqual(List<int> left, List<int> right) {
  if (left.length != right.length) {
    return false;
  }
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) {
      return false;
    }
  }
  return true;
}

/// Собирает ход сравнения одной пары и отдаёт его не чаще десяти раз в секунду.
class _Report {
  _Report(this._sink, this._pair, this._pairs);

  final void Function(CompareProgress progress)? _sink;
  final int _pair;
  final int _pairs;
  final Stopwatch _clock = Stopwatch()..start();
  int _lastMs = -1000;
  int _totalFiles = 0;
  int _totalBytes = 0;
  int _doneFiles = 0;
  int _doneBytes = 0;

  void reading(CompareStage stage, int seen, {bool force = false}) {
    _send(
      CompareProgress(pair: _pair, pairs: _pairs, stage: stage, seen: seen),
      force: force,
    );
  }

  /// Известно, сколько файлов и байт придётся сверить.
  void comparing(int files, int bytes) {
    _totalFiles = files;
    _totalBytes = bytes;
    _sendComparing(force: true);
  }

  /// Прочитан кусок файла.
  void bytesRead(int bytes) {
    _doneBytes += bytes;
    _sendComparing();
  }

  /// Файл сверен. [unread] — сколько байт не пришлось читать, потому что
  /// файлы разошлись раньше конца.
  void fileDone(int unread) {
    _doneFiles++;
    _doneBytes += unread;
    _sendComparing();
  }

  void finish() {
    if (_totalFiles > 0) {
      _doneFiles = _totalFiles;
      _doneBytes = _totalBytes;
      _sendComparing(force: true);
    }
  }

  void _sendComparing({bool force = false}) => _send(
    CompareProgress(
      pair: _pair,
      pairs: _pairs,
      stage: CompareStage.comparing,
      doneFiles: _doneFiles,
      totalFiles: _totalFiles,
      doneBytes: _doneBytes,
      totalBytes: _totalBytes,
    ),
    force: force,
  );

  void _send(CompareProgress progress, {required bool force}) {
    final sink = _sink;
    if (sink == null) {
      return;
    }
    final now = _clock.elapsedMilliseconds;
    if (!force && now - _lastMs < 100) {
      return;
    }
    _lastMs = now;
    sink(progress);
  }
}

/// Запускает [comparePayload] в отдельном изоляте и отдаёт ход сравнения.
/// Если [isCancelled] становится истиной (экран закрыли), изолят убивается, и
/// возвращается `null`.
Future<Map<String, Object?>?> compareInBackground(
  List<Map<String, String>> jobs, {
  void Function(CompareProgress progress)? onProgress,
  bool Function()? isCancelled,
}) async {
  if (isCancelled?.call() ?? false) {
    return null;
  }
  final messages = ReceivePort();
  final done = Completer<Map<String, Object?>?>();
  messages.listen((Object? message) {
    if (done.isCompleted) {
      return;
    }
    switch (message) {
      case final CompareProgress progress:
        onProgress?.call(progress);
      case final Map<Object?, Object?> result:
        done.complete(Map<String, Object?>.from(result));
      case final List<Object?> crash:
        done.completeError(StateError('Compare crashed: $crash'));
    }
  });
  final isolate = await Isolate.spawn(_compareEntry, (
    jobs,
    messages.sendPort,
  ), onError: messages.sendPort);
  final watcher = Timer.periodic(const Duration(milliseconds: 100), (_) {
    if (isCancelled?.call() ?? false) {
      isolate.kill(priority: Isolate.immediate);
      if (!done.isCompleted) {
        done.complete(null);
      }
    }
  });
  try {
    return await done.future;
  } finally {
    watcher.cancel();
    messages.close();
    isolate.kill();
  }
}

void _compareEntry((List<Map<String, String>>, SendPort) message) {
  final (jobs, port) = message;
  port.send(comparePayload(jobs, onProgress: port.send));
}
