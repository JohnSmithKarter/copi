import 'dart:io';

import 'package:copi/core/domain/copy_scope.dart';
import 'package:copi/core/domain/sync_mode.dart';
import 'package:copi/core/logging/app_log.dart';
import 'package:copi/features/sync/data/folder_compare.dart';
import 'package:copi/features/sync/domain/folder_difference.dart';
import 'package:copi/features/sync/domain/sync_plan.dart';
import 'package:copi/features/sync/domain/sync_request.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:talker/talker.dart';

void main() {
  test('compare lists new, changed, and removed files', () {
    final older = DateTime.utc(2020);
    final newer = DateTime.utc(2024);
    final source = SyncTree(
      files: {
        'fresh.txt': FileSnapshot(
          relativePath: 'fresh.txt',
          size: 1,
          modified: newer,
        ),
        'same.txt': FileSnapshot(
          relativePath: 'same.txt',
          size: 2,
          modified: older,
        ),
        'edited.txt': FileSnapshot(
          relativePath: 'edited.txt',
          size: 3,
          modified: newer,
        ),
      },
      directories: const {},
      links: const {'alias.txt': 'same.txt'},
    );
    final destination = SyncTree(
      files: {
        'same.txt': FileSnapshot(
          relativePath: 'same.txt',
          size: 2,
          modified: older,
        ),
        'edited.txt': FileSnapshot(
          relativePath: 'edited.txt',
          size: 9,
          modified: older,
        ),
        'gone.txt': FileSnapshot(
          relativePath: 'gone.txt',
          size: 1,
          modified: older,
        ),
      },
      directories: const {},
      links: const {'alias.txt': 'gone.txt', 'old-link': 'gone.txt'},
    );

    expect(
      compareTrees(source: source, destination: destination)
          .map((item) => '${item.kind.name}:${item.relativePath}'),
      [
        'added:fresh.txt',
        'changed:alias.txt',
        'changed:edited.txt',
        'removed:gone.txt',
        'removed:old-link',
      ],
    );
  });

  test('compare reads the two chosen folders and the file bytes', () async {
    final source = await Directory.systemTemp.createTemp('copi_cmp_source_');
    final destination = await Directory.systemTemp.createTemp('copi_cmp_dest_');
    addTearDown(() async {
      await source.delete(recursive: true);
      await destination.delete(recursive: true);
    });
    final stamp = DateTime.utc(2020);
    final later = DateTime.utc(2024, 6);
    final sameSource = File('${source.path}/same.txt');
    await sameSource.writeAsString('same-bytes');
    await sameSource.setLastModified(stamp);
    final sameDestination = File('${destination.path}/same.txt');
    await sameDestination.writeAsString('same-bytes');
    await sameDestination.setLastModified(later);
    final editedSource = File('${source.path}/edited.txt');
    await editedSource.writeAsString('aaaa');
    await editedSource.setLastModified(stamp);
    final editedDestination = File('${destination.path}/edited.txt');
    await editedDestination.writeAsString('bbbb');
    await editedDestination.setLastModified(stamp);
    await File('${source.path}/fresh.txt').writeAsString('new');
    await File('${destination.path}/gone.txt').writeAsString('gone');
    final nested = Directory(p.join(destination.path, 'nested'));
    await nested.create();
    await File('${nested.path}/extra.txt').writeAsString('extra');

    final differences = FolderCompare(_quietLog()).compare([
      SyncRequest(
        sourcePath: source.path,
        destinationPath: destination.path,
        mode: SyncMode.additive,
        scope: CopyScope.folder,
      ),
    ]).single;

    expect(
      differences.map((item) => '${item.kind.name}:${item.relativePath}'),
      [
        'added:fresh.txt',
        'changed:edited.txt',
        'removed:gone.txt',
        'removed:nested/extra.txt',
      ],
    );
    expect(File('${destination.path}/gone.txt').existsSync(), isTrue);
    expect(File('${nested.path}/extra.txt').existsSync(), isTrue);
  });

  test('contents scope compares the chosen folder itself', () async {
    final source = await Directory.systemTemp.createTemp('copi_cmp_in_source_');
    final destination =
        await Directory.systemTemp.createTemp('copi_cmp_in_dest_');
    addTearDown(() async {
      await source.delete(recursive: true);
      await destination.delete(recursive: true);
    });
    await File('${source.path}/note.txt').writeAsString('note');
    await File('${destination.path}/gone.txt').writeAsString('gone');

    final differences = FolderCompare(_quietLog()).compare([
      SyncRequest(
        sourcePath: source.path,
        destinationPath: destination.path,
        mode: SyncMode.mirror,
        scope: CopyScope.contents,
      ),
    ]).single;

    expect(
      differences.map((item) => '${item.kind.name}:${item.relativePath}'),
      ['added:note.txt', 'removed:gone.txt'],
    );
    expect(
      Directory(p.join(destination.path, p.basename(source.path))).existsSync(),
      isFalse,
    );
  });

  test('compare result comes back from another isolate', () async {
    final source =
        await Directory.systemTemp.createTemp('copi_cmp_iso_source_');
    final destination =
        await Directory.systemTemp.createTemp('copi_cmp_iso_dest_');
    addTearDown(() async {
      await source.delete(recursive: true);
      await destination.delete(recursive: true);
    });
    await File('${source.path}/note.txt').writeAsString('note');

    final raw = await compute(comparePayload, <Map<String, String>>[
      {
        'source': source.path,
        'destination': destination.path,
        'scope': CopyScope.contents.name,
      },
    ]);

    expect(raw['error'], isNull);
    final pairs = raw['pairs']! as List<dynamic>;
    expect(pairs.single, ['added:note.txt'.replaceFirst(':', '\t')]);
  });
}

AppLog _quietLog() => AppLog(
      Talker(settings: TalkerSettings(useConsoleLogs: false)),
    );
