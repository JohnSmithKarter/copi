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
  const FolderDifference({
    required this.kind,
    required this.relativePath,
  });

  final DifferenceKind kind;
  final String relativePath;
}

/// Сравнивает уже собранные деревья и ничего не пишет на диск.
///
/// [sameFile] решает, один ли это файл. Сравнение папок передаёт сверку
/// байтов. Режим копии не учитывается: файл, которого нет в источнике,
/// всегда попадает в удалённые, даже если запуск его не тронет.
List<FolderDifference> compareTrees({
  required SyncTree source,
  required SyncTree destination,
  bool Function(FileSnapshot sourceFile, FileSnapshot destinationFile)
      sameFile = sameFileSnapshot,
}) {
  final added = <FolderDifference>[];
  final changed = <FolderDifference>[];
  final sourcePaths = <String>{
    ...source.files.keys,
    ...source.links.keys,
  }.toList()
    ..sort();
  for (final path in sourcePaths) {
    final kind = _sourceKind(source, destination, path, sameFile);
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
  final destinationPaths = <String>{
    ...destination.files.keys,
    ...destination.links.keys,
  }.toList()
    ..sort();
  for (final path in destinationPaths) {
    if (source.files.containsKey(path) || source.links.containsKey(path)) {
      continue;
    }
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
  bool Function(FileSnapshot sourceFile, FileSnapshot destinationFile) sameFile,
) {
  final sourceFile = source.files[path];
  final destinationFile = destination.files[path];
  final sourceLink = source.links[path];
  final destinationLink = destination.links[path];
  final inDestination = destinationFile != null || destinationLink != null;
  if (!inDestination) {
    return DifferenceKind.added;
  }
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
