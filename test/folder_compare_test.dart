import 'dart:io';

import 'package:copi/core/domain/copy_scope.dart';
import 'package:copi/core/domain/sync_mode.dart';
import 'package:copi/core/logging/app_log.dart';
import 'package:copi/features/sync/data/filesystem_case.dart';
import 'package:copi/features/sync/data/folder_compare.dart';
import 'package:copi/features/sync/domain/compare_progress.dart';
import 'package:copi/features/sync/domain/folder_difference.dart';
import 'package:copi/features/sync/domain/sync_plan.dart';
import 'package:copi/features/sync/domain/sync_request.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:talker/talker.dart';

void main() {
  _progressTests();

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
      compareTrees(
        source: source,
        destination: destination,
      ).map((item) => '${item.kind.name}:${item.relativePath}'),
      [
        'added:fresh.txt',
        'changed:alias.txt',
        'changed:edited.txt',
        'removed:gone.txt',
        'removed:old-link',
      ],
    );
  });

  test(
    'a folder copy is compared with its own folder on the disk, by bytes',
    () async {
      final source = await Directory.systemTemp.createTemp('copi_cmp_source_');
      final disk = await Directory.systemTemp.createTemp('copi_cmp_disk_');
      addTearDown(() async {
        await source.delete(recursive: true);
        await disk.delete(recursive: true);
      });
      // Копия лежит внутри выбранного места под именем источника.
      final destination = Directory(p.join(disk.path, p.basename(source.path)))
        ..createSync();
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
      // Чужие данные на том же диске к копии не относятся.
      await File('${disk.path}/other-project.txt').writeAsString('mine');
      await Directory('${disk.path}/Photos').create();
      await File('${disk.path}/Photos/1.jpg').writeAsString('jpg');

      final differences = FolderCompare(_quietLog()).compare([
        SyncRequest(
          sourcePath: source.path,
          destinationPath: disk.path,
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
    },
  );

  test(
    'a folder that was never copied is all new and nothing is created',
    () async {
      final source = await Directory.systemTemp.createTemp(
        'copi_cmp_none_src_',
      );
      final disk = await Directory.systemTemp.createTemp('copi_cmp_none_disk_');
      addTearDown(() async {
        await source.delete(recursive: true);
        await disk.delete(recursive: true);
      });
      await File('${source.path}/a.txt').writeAsString('a');
      await File('${disk.path}/other.txt').writeAsString('other');

      final result = FolderCompare(_quietLog()).compareDetailed([
        SyncRequest(
          sourcePath: source.path,
          destinationPath: disk.path,
          mode: SyncMode.mirror,
          scope: CopyScope.folder,
        ),
      ]).single;

      expect(result.destinationExists, isFalse);
      expect(
        result.differences.map(
          (item) => '${item.kind.name}:${item.relativePath}',
        ),
        ['added:a.txt'],
      );
      expect(
        result.destinationRoot,
        p.join(
          Directory(disk.path).resolveSymbolicLinksSync(),
          p.basename(source.path),
        ),
      );
      expect(Directory(result.destinationRoot).existsSync(), isFalse);
      expect(disk.listSync().map((e) => p.basename(e.path)), ['other.txt']);
    },
  );

  test(
    'names that differ only in letter case or unicode form are one file',
    () async {
      final source = await Directory.systemTemp.createTemp(
        'copi_cmp_names_src_',
      );
      final disk = await Directory.systemTemp.createTemp(
        'copi_cmp_names_disk_',
      );
      addTearDown(() async {
        await source.delete(recursive: true);
        await disk.delete(recursive: true);
      });
      final destination = Directory(p.join(disk.path, p.basename(source.path)))
        ..createSync();
      // «й» одной буквой в источнике и «и» с краткой в копии.
      await File('${source.path}/\u0439.txt').writeAsString('x');
      await File('${destination.path}/\u0438\u0306.txt').writeAsString('x');
      await File('${source.path}/Docs.txt').writeAsString('d');
      await File('${destination.path}/docs.txt').writeAsString('d');
      final folderIsCaseBlind = isCaseInsensitiveByLookup(destination.path);

      final differences = FolderCompare(_quietLog()).compare([
        SyncRequest(
          sourcePath: source.path,
          destinationPath: disk.path,
          mode: SyncMode.mirror,
          scope: CopyScope.folder,
        ),
      ]).single;

      final lines = differences.map(
        (item) => '${item.kind.name}:${item.relativePath}',
      );
      expect(lines, isNot(contains('added:\u0439.txt')));
      expect(lines, isNot(contains('removed:\u0438\u0306.txt')));
      if (folderIsCaseBlind) {
        expect(lines, isEmpty);
      }
    },
  );

  test('matching names is the same for the planner and the comparison', () {
    final stamp = DateTime.utc(2024);
    SyncTree tree(List<String> names) => SyncTree(
      files: {
        for (final name in names)
          name: FileSnapshot(relativePath: name, size: 1, modified: stamp),
      },
      directories: const {},
    );

    final blind = compareTrees(
      source: tree(['Docs/A.txt']),
      destination: tree(['docs/a.txt']),
      caseInsensitive: true,
    );
    final strict = compareTrees(
      source: tree(['Docs/A.txt']),
      destination: tree(['docs/a.txt']),
    );

    expect(blind, isEmpty);
    expect(strict.map((item) => '${item.kind.name}:${item.relativePath}'), [
      'added:Docs/A.txt',
      'removed:docs/a.txt',
    ]);
  });

  test('the lookup check agrees with the probe and writes nothing', () async {
    final directory = await Directory.systemTemp.createTemp('copi_case_look_');
    addTearDown(() => directory.delete(recursive: true));
    await File('${directory.path}/Readme.txt').writeAsString('x');

    final byLookup = isCaseInsensitiveByLookup(directory.path);

    expect(byLookup, isCaseInsensitiveDirectory(directory.path));
    expect(directory.listSync().map((e) => p.basename(e.path)), ['Readme.txt']);
  });

  test('contents scope compares the chosen folder itself', () async {
    final source = await Directory.systemTemp.createTemp('copi_cmp_in_source_');
    final destination = await Directory.systemTemp.createTemp(
      'copi_cmp_in_dest_',
    );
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
    final source = await Directory.systemTemp.createTemp(
      'copi_cmp_iso_source_',
    );
    final destination = await Directory.systemTemp.createTemp(
      'copi_cmp_iso_dest_',
    );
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
    final roots = raw['roots']! as List<dynamic>;
    expect((roots.single as List<dynamic>).last, '1');
  });
}

AppLog _quietLog() =>
    AppLog(Talker(settings: TalkerSettings(useConsoleLogs: false)));

void _progressTests() {
  group('compare progress', () {
    Future<(Directory, Directory)> arrange() async {
      final source = await Directory.systemTemp.createTemp('copi_cmp_pr_src_');
      final disk = await Directory.systemTemp.createTemp('copi_cmp_pr_disk_');
      addTearDown(() async {
        await source.delete(recursive: true);
        await disk.delete(recursive: true);
      });
      final copy = Directory(p.join(disk.path, p.basename(source.path)))
        ..createSync();
      // Три пары с одним размером: одинаковая, разная в начале, разная в конце.
      File('${source.path}/same.bin').writeAsBytesSync(List.filled(200000, 1));
      File('${copy.path}/same.bin').writeAsBytesSync(List.filled(200000, 1));
      File('${source.path}/early.bin').writeAsBytesSync(List.filled(200000, 2));
      File('${copy.path}/early.bin').writeAsBytesSync(List.filled(200000, 3));
      File('${source.path}/late.bin').writeAsBytesSync(List.filled(200000, 4));
      File('${copy.path}/late.bin')
          .writeAsBytesSync([...List.filled(199999, 4), 5]);
      // Эти решаются без чтения содержимого.
      File('${source.path}/size.bin').writeAsBytesSync([1, 2, 3]);
      File('${copy.path}/size.bin').writeAsBytesSync([1, 2]);
      File('${source.path}/empty.bin').writeAsBytesSync([]);
      File('${copy.path}/empty.bin').writeAsBytesSync([]);
      File('${source.path}/fresh.bin').writeAsBytesSync([9]);
      return (source, disk);
    }

    test(
      'counts only files whose content decides, and reaches 100 %',
      () async {
        final (source, disk) = await arrange();
        final events = <CompareProgress>[];

        FolderCompare(_quietLog(), onProgress: events.add).compare([
          SyncRequest(
            sourcePath: source.path,
            destinationPath: disk.path,
            mode: SyncMode.mirror,
            scope: CopyScope.folder,
          ),
        ]);

        expect(events.first.stage, CompareStage.readingSource);
        final stages = <CompareStage>[];
        for (final event in events) {
          if (stages.isEmpty || stages.last != event.stage) {
            stages.add(event.stage);
          }
        }
        expect(stages, [
          CompareStage.readingSource,
          CompareStage.readingCopy,
          CompareStage.comparing,
        ]);
        final comparing = events
            .where((e) => e.stage == CompareStage.comparing)
            .toList();
        expect(comparing.first.totalFiles, 3);
        expect(comparing.first.totalBytes, 600000);
        expect(comparing.last.fraction, 1);
        expect(comparing.last.doneFiles, 3);
        final fractions = [for (final e in comparing) e.fraction!];
        expect(fractions, orderedEquals([...fractions]..sort()));
      },
    );

    test('nothing to read means the check ends at once', () async {
      final source = await Directory.systemTemp.createTemp('copi_cmp_pr0_');
      final disk = await Directory.systemTemp.createTemp('copi_cmp_pr0_d_');
      addTearDown(() async {
        await source.delete(recursive: true);
        await disk.delete(recursive: true);
      });
      File('${source.path}/a.txt').writeAsStringSync('a');
      final events = <CompareProgress>[];

      FolderCompare(_quietLog(), onProgress: events.add).compare([
        SyncRequest(
          sourcePath: source.path,
          destinationPath: disk.path,
          mode: SyncMode.mirror,
          scope: CopyScope.folder,
        ),
      ]);

      final last = events.last;
      expect(last.stage, CompareStage.comparing);
      expect(last.totalFiles, 0);
      expect(last.fraction, 1);
    });

    test(
      'the isolate runner gives the same result and the same events',
      () async {
        final (source, disk) = await arrange();
        final jobs = [
          {
            'source': source.path,
            'destination': disk.path,
            'scope': CopyScope.folder.name,
          },
        ];
        final events = <CompareProgress>[];

        final raw = await compareInBackground(jobs, onProgress: events.add);

        expect(raw, isNotNull);
        expect(raw, comparePayload(jobs));
        expect(events.last.fraction, 1);
      },
    );

    test('closing the screen stops the isolate runner', () async {
      final (source, disk) = await arrange();

      final raw = await compareInBackground([
        {
          'source': source.path,
          'destination': disk.path,
          'scope': CopyScope.folder.name,
        },
      ], isCancelled: () => true);

      expect(raw, isNull);
    });

    test('the fraction exists only while contents are compared', () {
      const early = CompareProgress(
        pair: 0,
        pairs: 1,
        stage: CompareStage.comparing,
        doneBytes: 10,
        totalBytes: 100,
      );
      const reading = CompareProgress(
        pair: 0,
        pairs: 1,
        stage: CompareStage.readingSource,
        seen: 5,
      );

      expect(early.fraction, 0.1);
      expect(reading.fraction, isNull);
    });
  });
}
