import 'dart:io';

import 'package:copi/core/domain/copy_scope.dart';
import 'package:copi/core/domain/sync_mode.dart';
import 'package:copi/core/logging/app_failure.dart';
import 'package:copi/core/logging/app_log.dart';
import 'package:copi/features/sync/data/sync_tree_reader.dart';
import 'package:copi/features/sync/domain/folder_difference.dart';
import 'package:copi/features/sync/domain/sync_plan.dart';
import 'package:copi/features/sync/domain/sync_request.dart';
import 'package:path/path.dart' as p;
import 'package:talker/talker.dart';

/// Сравнение в другом изоляте. На вход только строки, на выход тоже.
///
/// Ключ `error` — код [AppFailureCode]. Ключ `pairs` — списки строк
/// `вид<TAB>путь`.
Map<String, Object?> comparePayload(List<Map<String, String>> jobs) {
  final log = AppLog(
    Talker(settings: TalkerSettings(useConsoleLogs: false)),
  );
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
    return {
      'pairs': [
        for (final pair in FolderCompare(log).compare(requests))
          [
            for (final item in pair) '${item.kind.name}\t${item.relativePath}',
          ],
      ],
    };
  } on AppFailure catch (error) {
    return {'error': error.code.name};
  } on Object {
    return {'error': AppFailureCode.unexpected.name};
  }
}

/// Сравнивает сами выбранные папки и ничего не создаёт на диске.
///
/// «Переносить папку» и «Только содержимое» здесь не участвуют: корень
/// сравнения — те две папки, которые выбраны в копии. Файл тот же, если
/// совпали байты. Дата не учитывается.
class FolderCompare {
  const FolderCompare(this._log);

  final AppLog _log;

  List<List<FolderDifference>> compare(List<SyncRequest> jobs) {
    _log.info('Compare started: ${jobs.length} pair(s)');
    final results = <List<FolderDifference>>[];
    for (final job in jobs) {
      results.add(_compareJob(job));
    }
    _log.info('Compare finished');
    return results;
  }

  List<FolderDifference> _compareJob(SyncRequest job) {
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
      final destinationPath = parentDir.resolveSymbolicLinksSync();
      if (p.equals(sourcePath, destinationPath) ||
          p.isWithin(sourcePath, destinationPath) ||
          p.isWithin(destinationPath, sourcePath)) {
        _log.abort(
          AppFailureCode.sameLocation,
          message: 'Source and destination are the same folder.',
        );
      }
      final sourceTree = _read(sourcePath, source: true);
      final destinationTree = _read(destinationPath, source: false);
      return compareTrees(
        source: sourceTree,
        destination: destinationTree,
        sameFile: (sourceFile, destinationFile) => _sameBytes(
          sourceRoot: sourcePath,
          destinationRoot: destinationPath,
          sourceFile: sourceFile,
          destinationFile: destinationFile,
        ),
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

  SyncTree _read(String root, {required bool source}) {
    try {
      return scanSyncTree(root);
    } on FileSystemException catch (error, stackTrace) {
      _log.abort(
        source
            ? AppFailureCode.accessDenied
            : AppFailureCode.destinationUnavailable,
        message: 'Could not read $root. Nothing was compared.',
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
    destination = File(
      p.join(destinationRoot, destinationFile.relativePath),
    ).openSync();
    return _readsMatch(source, destination);
  } finally {
    source.closeSync();
    destination?.closeSync();
  }
}

bool _readsMatch(RandomAccessFile source, RandomAccessFile destination) {
  const chunk = 65536;
  while (true) {
    final left = source.readSync(chunk);
    final right = destination.readSync(chunk);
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
