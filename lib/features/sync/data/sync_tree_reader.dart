import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:copi/features/sync/data/filesystem_case.dart';
import 'package:copi/features/sync/domain/sync_plan.dart';
import 'package:path/path.dart' as p;

/// Обходит папку, не переходя по ссылкам. Пустой относительный путь пропускается.
/// [onProgress] получает число уже просмотренных записей.
SyncTree scanSyncTree(String root, {void Function(int seen)? onProgress}) {
  final files = <String, FileSnapshot>{};
  final directories = <String>{};
  final links = <String, String>{};
  var metadataFiles = 0;
  var seen = 0;
  for (final entity in Directory(
    root,
  ).listSync(recursive: true, followLinks: false)) {
    seen += 1;
    if (onProgress != null && seen % _progressEvery == 0) {
      onProgress(seen);
    }
    final relative = _relative(root, entity.path);
    if (relative.isEmpty) {
      continue;
    }
    if (entity is Link) {
      links[relative] = entity.targetSync();
      continue;
    }
    if (entity is Directory) {
      directories.add(relative);
      continue;
    }
    if (entity is! File) {
      continue;
    }
    if (_isAppleDouble(entity)) {
      metadataFiles++;
      continue;
    }
    final stat = entity.statSync();
    files[relative] = FileSnapshot(
      relativePath: relative,
      size: stat.size,
      modified: stat.modified,
    );
  }
  return SyncTree(
    files: files,
    directories: directories,
    links: links,
    metadataFiles: metadataFiles,
  );
}

const _progressEvery = 200;

/// То же, что [scanSyncTree], но в отдельном изоляте: на тысячах файлов и
/// медленном диске обход занимает секунды, и окно не должно замирать.
/// [onProgress] получает число просмотренных записей. Когда [isCancelled]
/// становится истиной, обход прерывается и возвращается `null`.
Future<SyncTree?> scanSyncTreeInBackground(
  String root, {
  void Function(int seen)? onProgress,
  bool Function()? isCancelled,
}) => _inBackground<SyncTree>(
  entry: _scanEntry,
  arguments: root,
  onMessage: (message) {
    if (message is int) {
      onProgress?.call(message);
    }
  },
  isCancelled: isCancelled,
);

/// Обе папки и проверка регистра диска назначения.
class FolderScan {
  const FolderScan({
    required this.source,
    required this.destination,
    required this.caseInsensitive,
  });

  final SyncTree source;
  final SyncTree destination;
  final bool caseInsensitive;
}

/// Ошибка чтения одной из двух папок.
class FolderScanException implements Exception {
  const FolderScanException({required this.inSource, required this.cause});

  /// `true`, если не читается источник, `false` — копия.
  final bool inSource;
  final FileSystemException cause;

  @override
  String toString() => 'FolderScanException(inSource: $inSource, $cause)';
}

/// Читает источник и копию подряд в одном изоляте. Запуск изолята в
/// приложении стоит десятки миллисекунд, и три запуска подряд (источник,
/// копия, проверка регистра) были заметны на маленьких папках.
/// [onProgress] получает (`true` для источника, число просмотренных записей).
/// `null`, если запуск отменили. Ошибка чтения приходит как
/// [FolderScanException].
Future<FolderScan?> scanFoldersInBackground({
  required String source,
  required String destination,
  void Function(bool inSource, int seen)? onProgress,
  bool Function()? isCancelled,
}) => _inBackground<FolderScan>(
  entry: _scanPairEntry,
  arguments: (source, destination),
  onMessage: (message) {
    if (message case (final bool inSource, final int seen)) {
      onProgress?.call(inSource, seen);
    }
  },
  isCancelled: isCancelled,
  mapFailure: (failure) => FolderScanException(
    inSource: failure.inSource ?? true,
    cause: failure.toException(),
  ),
);

Future<T?> _inBackground<T extends Object>({
  required void Function((Object, SendPort)) entry,
  required Object arguments,
  required void Function(Object message) onMessage,
  bool Function()? isCancelled,
  Object Function(_ScanFailure failure)? mapFailure,
}) async {
  if (isCancelled?.call() ?? false) {
    return null;
  }
  final messages = ReceivePort();
  final done = Completer<T?>();
  messages.listen((Object? message) {
    if (done.isCompleted || message == null) {
      return;
    }
    switch (message) {
      case final T result:
        done.complete(result);
      case final _ScanFailure failure:
        done.completeError(mapFailure?.call(failure) ?? failure.toException());
      case final List<Object?> crash:
        done.completeError(StateError('Folder scan crashed: $crash'));
      default:
        onMessage(message);
    }
  });
  final isolate = await Isolate.spawn(entry, (
    arguments,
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

void _scanEntry((Object, SendPort) message) {
  final (root, port) = message;
  try {
    port.send(scanSyncTree(root as String, onProgress: port.send));
  } on FileSystemException catch (error) {
    port.send(_ScanFailure.of(error));
  } on Object catch (error, stackTrace) {
    port.send(<Object?>[error.toString(), stackTrace.toString()]);
  }
}

void _scanPairEntry((Object, SendPort) message) {
  final (paths, port) = message;
  final (source, destination) = paths as (String, String);
  var inSource = true;
  try {
    final sourceTree = scanSyncTree(
      source,
      onProgress: (seen) => port.send((true, seen)),
    );
    inSource = false;
    port.send((false, 0));
    final destinationTree = scanSyncTree(
      destination,
      onProgress: (seen) => port.send((false, seen)),
    );
    port.send(
      FolderScan(
        source: sourceTree,
        destination: destinationTree,
        caseInsensitive: isCaseInsensitiveDirectory(destination),
      ),
    );
  } on FileSystemException catch (error) {
    port.send(_ScanFailure.of(error, inSource: inSource));
  } on Object catch (error, stackTrace) {
    port.send(<Object?>[error.toString(), stackTrace.toString()]);
  }
}

/// Ошибка файловой системы из изолята: сама [FileSystemException] с
/// системной ошибкой через порт не пройдёт.
class _ScanFailure {
  const _ScanFailure(
    this.message,
    this.path,
    this.osMessage,
    this.osCode, {
    this.inSource,
  });

  factory _ScanFailure.of(FileSystemException error, {bool? inSource}) =>
      _ScanFailure(
        error.message,
        error.path,
        error.osError?.message,
        error.osError?.errorCode,
        inSource: inSource,
      );

  /// Только для обхода пары папок: на какой из них упало.
  final bool? inSource;
  final String message;
  final String? path;
  final String? osMessage;
  final int? osCode;

  FileSystemException toException() => FileSystemException(
    message,
    path,
    osMessage == null ? null : OSError(osMessage!, osCode ?? 0),
  );
}

const _appleDoublePrefix = '._';
const _appleDoubleMagic = [0x00, 0x05, 0x16, 0x07];

/// Файл `._имя` с сигнатурой AppleDouble. macOS сама заводит такие рядом с
/// файлами на томах без расширенных атрибутов (exFAT, FAT32, SMB) и сама
/// стирает вместе с основным файлом. Удалять их вручную система не даёт
/// (`Operation not permitted`), поэтому «Как в источнике» не должен считать
/// их лишними. Настоящий файл с таким именем, но другим содержимым остаётся
/// обычным файлом.
bool _isAppleDouble(File file) {
  if (!p.basename(file.path).startsWith(_appleDoublePrefix)) {
    return false;
  }
  RandomAccessFile? handle;
  try {
    handle = file.openSync();
    final head = handle.readSync(_appleDoubleMagic.length);
    if (head.length != _appleDoubleMagic.length) {
      return false;
    }
    for (var i = 0; i < head.length; i++) {
      if (head[i] != _appleDoubleMagic[i]) {
        return false;
      }
    }
    return true;
  } on FileSystemException {
    return false;
  } finally {
    handle?.closeSync();
  }
}

String _relative(String root, String full) {
  final relative = p.relative(p.normalize(full), from: p.normalize(root));
  if (relative == '.' || relative.startsWith('..')) {
    return '';
  }
  return p.split(relative).join('/');
}
