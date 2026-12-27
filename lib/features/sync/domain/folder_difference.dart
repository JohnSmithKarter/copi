import 'package:copi/features/sync/domain/sync_plan.dart';

/// Чем путь в источнике отличается от того же пути в назначении.
enum DifferenceKind {
  /// Есть только в источнике.
  added,

  /// Есть в обеих папках, но байты или цель ссылки различаются.
  changed,

  /// Есть только в назначении.
  removed,
}

/// Один отличившийся файл или ссылка. Папки сами по себе сюда не входят.
class FolderDifference {
  const FolderDifference({required this.kind, required this.relativePath});

  final DifferenceKind kind;
  final String relativePath;
}

/// Сравнивает уже собранные деревья и ничего не пишет на диск.
///
/// [sameFile] решает, один ли это файл. Сравнение папок передаёт сверку
/// байтов. Режим копии не учитывается: файл, которого нет в источнике,
/// всегда попадает в удалённые, даже если запуск его не тронет.
///
/// [onCandidates] получает число пар с одинаковым размером и сколько байт
/// придётся прочитать с одной стороны, до первого вызова [sameFile].
///
/// Имена сопоставляются как при копировании: «й» в разной юникод-форме это
/// одно имя, а на диске без различия регистра («Docs» и «docs») тоже
/// ([caseInsensitive]). Иначе такой файл попал бы сразу в новые и в удалённые.
List<FolderDifference> compareTrees({
  required SyncTree source,
  required SyncTree destination,
  bool Function(FileSnapshot sourceFile, FileSnapshot destinationFile)
      sameFile =
      sameFileSnapshot,
  bool caseInsensitive = false,
  void Function(int files, int bytes)? onCandidates,
}) {
  String key(String path) => pathKey(path, caseInsensitive: caseInsensitive);

  // Путь в копии по ключу: так находится парный файл с другой записью имени.
  final destinationByKey = <String, String>{
    for (final path in {...destination.files.keys, ...destination.links.keys})
      key(path): path,
  };
  if (onCandidates != null) {
    // Пары, о которых решает только содержимое: сколько их и сколько читать.
    var files = 0;
    var bytes = 0;
    for (final entry in source.files.entries) {
      final other = destination.files[destinationByKey[key(entry.key)]];
      if (other != null && other.size == entry.value.size && other.size > 0) {
        files++;
        bytes += other.size;
      }
    }
    onCandidates(files, bytes);
  }
  final sourceKeys = <String>{};
  final added = <FolderDifference>[];
  final changed = <FolderDifference>[];
  final sourcePaths = <String>{
    ...source.files.keys,
    ...source.links.keys,
  }.toList()..sort();
  for (final path in sourcePaths) {
    final pairKey = key(path);
    sourceKeys.add(pairKey);
    final kind = _sourceKind(
      source,
      destination,
      path,
      destinationByKey[pairKey],
      sameFile,
    );
    if (kind == null) {
      continue;
    }
    final difference = FolderDifference(kind: kind, relativePath: path);
    switch (kind) {
      case DifferenceKind.added:
        added.add(difference);
      case DifferenceKind.changed:
        changed.add(difference);
      case DifferenceKind.removed:
        break;
    }
  }

  final removed = <FolderDifference>[];
  final destinationPaths =
      destinationByKey.entries
          .where((entry) => !sourceKeys.contains(entry.key))
          .map((entry) => entry.value)
          .toList()
        ..sort();
  for (final path in destinationPaths) {
    removed.add(
      FolderDifference(kind: DifferenceKind.removed, relativePath: path),
    );
  }
  return [...added, ...changed, ...removed];
}

DifferenceKind? _sourceKind(
  SyncTree source,
  SyncTree destination,
  String path,
  String? destinationPath,
  bool Function(FileSnapshot sourceFile, FileSnapshot destinationFile) sameFile,
) {
  if (destinationPath == null) {
    return DifferenceKind.added;
  }
  final sourceFile = source.files[path];
  final destinationFile = destination.files[destinationPath];
  final sourceLink = source.links[path];
  final destinationLink = destination.links[destinationPath];
  if (sourceFile != null && destinationFile != null) {
    return sameFile(sourceFile, destinationFile)
        ? null
        : DifferenceKind.changed;
  }
  if (sourceLink != null &&
      destinationLink != null &&
      sourceLink == destinationLink) {
    return null;
  }
  return DifferenceKind.changed;
}
