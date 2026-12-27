import 'package:copi/core/domain/planned_action.dart';
import 'package:copi/core/domain/sync_mode.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

export 'package:copi/core/domain/planned_action.dart';

/// Файл, который участвует в сравнении.
class FileSnapshot {
  const FileSnapshot({
    required this.relativePath,
    required this.size,
    required this.modified,
  });

  final String relativePath;
  final int size;
  final DateTime modified;
}

/// Результат обхода одной папки. Ссылка хранится как цель, без перехода по ней.
class SyncTree {
  const SyncTree({
    required this.files,
    required this.directories,
    this.links = const <String, String>{},
    this.metadataFiles = 0,
  });

  final Map<String, FileSnapshot> files;
  final Set<String> directories;
  final Map<String, String> links;

  /// Сколько служебных двойников AppleDouble (`._имя`) обход пропустил.
  /// Их создаёт сама macOS на exFAT, FAT32 и сетевых дисках, чтобы хранить
  /// расширенные атрибуты файла. Это не данные пользователя.
  final int metadataFiles;
}

/// Одна операция плана. Удаление папки идёт после удаления файлов.
class PlannedOperation {
  const PlannedOperation({
    required this.action,
    required this.relativePath,
    required this.size,
    this.linkTarget,
    this.renamedFrom,
  });

  final PlannedAction action;

  /// Путь в источнике. Для переименования — новое имя в назначении.
  final String relativePath;
  final int size;

  /// Цель символической ссылки. Пусто, если операция про обычный файл.
  final String? linkTarget;

  /// Для [PlannedAction.rename]: как запись называется в назначении сейчас.
  final String? renamedFrom;
}

/// Ключ, по которому имя в источнике находит себя в назначении.
///
/// Диск на macOS не различает «Docs» и «docs», а «й» одной юникод-формы
/// считает тем же именем, что и «й» другой. Если сравнивать имена как
/// обычные строки, переименованный файл выглядит как «новый плюс лишний».
/// Тогда зеркало сначала записывает новое имя, то есть тот же файл,
/// а потом удаляет «лишнее» старое.
String pathKey(String path, {bool caseInsensitive = false}) {
  final composed = unorm.nfc(path);
  return caseInsensitive ? composed.toLowerCase() : composed;
}

/// Сравнивает уже собранные деревья и ничего не пишет на диск.
///
/// Порядок операций важен для исполнителя: переименования (сначала
/// папки), создание папок, копирование, и только потом удаление лишнего.
/// [caseInsensitive] включают, когда диск назначения не различает регистр.
/// [contentDiffers] — пути источника, у которых размер и дата те же, но
/// хеш другой: их тоже нужно скопировать заново.
List<PlannedOperation> planOperations({
  required SyncTree source,
  required SyncTree destination,
  required SyncMode mode,
  bool caseInsensitive = false,
  Set<String> contentDiffers = const <String>{},
}) {
  final byKey = <String, _Entry>{};
  void index(Iterable<String> paths, _Kind kind) {
    for (final path in paths.toList()..sort()) {
      byKey.putIfAbsent(
        pathKey(path, caseInsensitive: caseInsensitive),
        () => _Entry(path, kind),
      );
    }
  }

  index(destination.directories, _Kind.directory);
  index(destination.files.keys, _Kind.file);
  index(destination.links.keys, _Kind.link);

  final claimed = <String>{};
  _Entry? claim(String sourcePath) {
    final entry = byKey[pathKey(sourcePath, caseInsensitive: caseInsensitive)];
    if (entry == null || !claimed.add(entry.path)) {
      return null;
    }
    return entry;
  }

  // Старый путь переименованной папки в её новый путь.
  final renamedDirectories = <String, String>{};
  String current(String destinationPath) {
    var oldPrefix = '';
    var newPrefix = '';
    for (final part in destinationPath.split('/')) {
      oldPrefix = oldPrefix.isEmpty ? part : '$oldPrefix/$part';
      newPrefix =
          renamedDirectories[oldPrefix] ??
          (newPrefix.isEmpty ? part : '$newPrefix/$part');
    }
    return newPrefix;
  }

  final renames = <PlannedOperation>[];
  final createDirectories = <PlannedOperation>[];
  final copies = <PlannedOperation>[];

  void renameIfNeeded(_Entry match, String sourcePath) {
    if (match.path == sourcePath) {
      return;
    }
    renames.add(
      PlannedOperation(
        action: PlannedAction.rename,
        relativePath: sourcePath,
        size: 0,
        renamedFrom: current(match.path),
      ),
    );
    if (match.kind == _Kind.directory) {
      renamedDirectories[match.path] = sourcePath;
    }
  }

  final directories = source.directories.toList()..sort(_byDepthThenName);
  for (final path in directories) {
    final match = claim(path);
    if (match == null || match.kind != _Kind.directory) {
      // Другой тип на этом месте исполнитель разрешит сам.
      createDirectories.add(
        PlannedOperation(
          action: PlannedAction.createDirectory,
          relativePath: path,
          size: 0,
        ),
      );
      continue;
    }
    renameIfNeeded(match, path);
  }

  final filePaths = source.files.keys.toList()..sort();
  for (final path in filePaths) {
    final sourceFile = source.files[path];
    if (sourceFile == null) {
      continue;
    }
    final match = claim(path);
    var changed = true;
    if (match != null && match.kind == _Kind.file) {
      renameIfNeeded(match, path);
      final destinationFile = destination.files[match.path];
      changed =
          destinationFile == null ||
          !sameFileSnapshot(sourceFile, destinationFile) ||
          contentDiffers.contains(path);
    }
    if (changed) {
      copies.add(
        PlannedOperation(
          action: PlannedAction.copy,
          relativePath: path,
          size: sourceFile.size,
        ),
      );
    }
  }

  final linkPaths = source.links.keys.toList()..sort();
  for (final path in linkPaths) {
    final linkTarget = source.links[path];
    if (linkTarget == null) {
      continue;
    }
    final match = claim(path);
    var changed = true;
    if (match != null && match.kind == _Kind.link) {
      renameIfNeeded(match, path);
      changed = destination.links[match.path] != linkTarget;
    }
    if (changed) {
      copies.add(
        PlannedOperation(
          action: PlannedAction.copy,
          relativePath: path,
          size: 0,
          linkTarget: linkTarget,
        ),
      );
    }
  }

  final deletions = <PlannedOperation>[];
  if (mode == SyncMode.mirror) {
    final extraFiles = [
      for (final path in destination.files.keys)
        if (!claimed.contains(path)) path,
      for (final path in destination.links.keys)
        if (!claimed.contains(path)) path,
    ]..sort();
    for (final path in extraFiles) {
      deletions.add(
        PlannedOperation(
          action: PlannedAction.deleteFile,
          relativePath: current(path),
          size: 0,
        ),
      );
    }
    final extraDirectories = [
      for (final path in destination.directories)
        if (!claimed.contains(path)) path,
    ]..sort((a, b) => _byDepthThenName(b, a));
    for (final path in extraDirectories) {
      deletions.add(
        PlannedOperation(
          action: PlannedAction.deleteDirectory,
          relativePath: current(path),
          size: 0,
        ),
      );
    }
  }

  return [...renames, ...createDirectories, ...copies, ...deletions];
}

enum _Kind { directory, file, link }

class _Entry {
  const _Entry(this.path, this.kind);

  final String path;
  final _Kind kind;
}

int _byDepthThenName(String a, String b) {
  final depth = a.split('/').length.compareTo(b.split('/').length);
  return depth != 0 ? depth : a.compareTo(b);
}

/// Тот же файл: совпали размер и дата с точностью до секунды.
bool sameFileSnapshot(FileSnapshot source, FileSnapshot destination) =>
    source.size == destination.size &&
    _seconds(source.modified) == _seconds(destination.modified);

int _seconds(DateTime value) => value.millisecondsSinceEpoch ~/ 1000;
