import 'dart:io';

import 'package:copi/features/sync/domain/sync_plan.dart';
import 'package:path/path.dart' as p;

/// Обходит папку, не переходя по ссылкам. Пустой относительный путь пропускается.
SyncTree scanSyncTree(String root) {
  final files = <String, FileSnapshot>{};
  final directories = <String>{};
  final links = <String, String>{};
  for (final entity in Directory(root).listSync(
    recursive: true,
    followLinks: false,
  )) {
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
    final stat = entity.statSync();
    files[relative] = FileSnapshot(
      relativePath: relative,
      size: stat.size,
      modified: stat.modified,
    );
  }
  return SyncTree(files: files, directories: directories, links: links);
}

String _relative(String root, String full) {
  final relative = p.relative(p.normalize(full), from: p.normalize(root));
  if (relative == '.' || relative.startsWith('..')) {
    return '';
  }
  return p.split(relative).join('/');
}
