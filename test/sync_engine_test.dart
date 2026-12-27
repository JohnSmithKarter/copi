import 'dart:io';
import 'dart:typed_data';

import 'package:copi/core/logging/app_failure.dart';
import 'package:copi/core/logging/app_log.dart';
import 'package:copi/features/sync/data/file_hasher.dart';
import 'package:copi/features/sync/data/filesystem_case.dart';
import 'package:copi/features/sync/data/sync_engine.dart';
import 'package:copi/features/sync/data/sync_tree_reader.dart';
import 'package:copi/core/domain/copy_scope.dart';
import 'package:copi/core/domain/sync_mode.dart';
import 'package:copi/features/sync/domain/conflict_decision.dart';
import 'package:copi/features/sync/domain/deletion_notice.dart';
import 'package:copi/features/sync/domain/sync_plan.dart';
import 'package:copi/features/sync/domain/sync_progress.dart';
import 'package:copi/features/sync/domain/sync_request.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:talker/talker.dart';

void main() {
  _appleDoubleTests();
  _mirrorChangedFileTests();
  _integrityTests();
  _progressTests();

  test(
    'planner copies new and changed files and deletes extras only in mirror',
    () {
      final older = DateTime.utc(2020);
      final newer = DateTime.utc(2024);
      final source = SyncTree(
        files: {
          'a.txt': FileSnapshot(
            relativePath: 'a.txt',
            size: 2,
            modified: newer,
          ),
          'b.txt': FileSnapshot(
            relativePath: 'b.txt',
            size: 1,
            modified: older,
          ),
        },
        directories: {'nested'},
      );
      final destination = SyncTree(
        files: {
          'a.txt': FileSnapshot(
            relativePath: 'a.txt',
            size: 2,
            modified: older,
          ),
          'old.txt': FileSnapshot(
            relativePath: 'old.txt',
            size: 4,
            modified: older,
          ),
        },
        directories: {'gone'},
      );

      final mirror = planOperations(
        source: source,
        destination: destination,
        mode: SyncMode.mirror,
      );
      expect(
        mirror.map(
          (operation) => '${operation.action.name}:${operation.relativePath}',
        ),
        [
          'createDirectory:nested',
          'copy:a.txt',
          'copy:b.txt',
          'deleteFile:old.txt',
          'deleteDirectory:gone',
        ],
      );

      final additive = planOperations(
        source: source,
        destination: destination,
        mode: SyncMode.additive,
      );
      expect(additive.map((operation) => operation.relativePath), [
        'nested',
        'a.txt',
        'b.txt',
      ]);
    },
  );

  test('mirror removes extras and additive keeps them', () async {
    final source = await Directory.systemTemp.createTemp('copi_source_');
    final destination = await Directory.systemTemp.createTemp('copi_dest_');
    addTearDown(() async {
      await source.delete(recursive: true);
      if (destination.existsSync()) {
        await destination.delete(recursive: true);
      }
    });
    final placed = Directory(p.join(destination.path, p.basename(source.path)));
    await placed.create();
    await File('${source.path}/keep.txt').writeAsString('newer');
    final previous = File('${placed.path}/keep.txt');
    await previous.writeAsString('old');
    await previous.setLastModified(DateTime.utc(2020));
    await File('${placed.path}/extra.txt').writeAsString('stay');

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.additive,
    );
    expect(File('${placed.path}/extra.txt').existsSync(), isTrue);
    expect(await File('${placed.path}/keep.txt').readAsString(), 'newer');

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.mirror,
    );
    expect(File('${placed.path}/extra.txt').existsSync(), isFalse);
    expect(await File('${placed.path}/keep.txt').readAsString(), 'newer');
  });

  test('hidden files and folders are copied', () async {
    final source = await Directory.systemTemp.createTemp('copi_hidden_source_');
    final destination = await Directory.systemTemp.createTemp(
      'copi_hidden_dest_',
    );
    addTearDown(() async {
      await source.delete(recursive: true);
      await destination.delete(recursive: true);
    });
    await File('${source.path}/visible.txt').writeAsString('yes');
    await File('${source.path}/.secret').writeAsString('hidden');
    await Directory('${source.path}/.git').create();
    await File('${source.path}/.git/HEAD')
        .writeAsString('ref: refs/heads/main');

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.additive,
    );

    final placed = p.join(destination.path, p.basename(source.path));
    expect(await File('$placed/.secret').readAsString(), 'hidden');
    expect(
      await File('$placed/.git/HEAD').readAsString(),
      'ref: refs/heads/main',
    );
    await File('$placed/.gone').writeAsString('extra');

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.additive,
    );
    expect(File('$placed/.gone').existsSync(), isTrue);

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.mirror,
    );
    expect(File('$placed/.secret').existsSync(), isTrue);
    expect(File('$placed/.git/HEAD').existsSync(), isTrue);
    expect(File('$placed/.gone').existsSync(), isFalse);
    expect(File('${destination.path}/visible.txt').existsSync(), isFalse);
  });

  test('symbolic links are copied as links and not followed', () async {
    final source = await Directory.systemTemp.createTemp('copi_link_source_');
    final destination = await Directory.systemTemp.createTemp(
      'copi_link_dest_',
    );
    final outside = await Directory.systemTemp.createTemp('copi_link_outside_');
    addTearDown(() async {
      await source.delete(recursive: true);
      await destination.delete(recursive: true);
      await outside.delete(recursive: true);
    });
    await File('${source.path}/note.txt').writeAsString('inside');
    Link('${source.path}/alias.txt').createSync('note.txt');
    final outsideFile = File('${outside.path}/secret.txt');
    await outsideFile.writeAsString('outside');
    Link('${source.path}/jump').createSync(outsideFile.path);

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.additive,
    );

    final placed = p.join(destination.path, p.basename(source.path));
    expect(_linkTarget('$placed/alias.txt'), 'note.txt');
    expect(_linkTarget('$placed/jump'), outsideFile.path);
    expect(File('$placed/secret.txt').existsSync(), isFalse);
    expect(await File('$placed/note.txt').readAsString(), 'inside');

    Link('$placed/extra-link').createSync('note.txt');
    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.additive,
    );
    expect(_linkTarget('$placed/extra-link'), 'note.txt');

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.mirror,
    );
    expect(
      FileSystemEntity.typeSync('$placed/extra-link', followLinks: false),
      FileSystemEntityType.notFound,
    );
    expect(_linkTarget('$placed/alias.txt'), 'note.txt');

    Link('${source.path}/alias.txt').deleteSync();
    Link('${source.path}/alias.txt').createSync('missing.txt');
    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.additive,
    );
    expect(_linkTarget('$placed/alias.txt'), 'missing.txt');
  });

  test('same folder does not change files', () async {
    final folder = await Directory.systemTemp.createTemp('copi_same_');
    addTearDown(() async => folder.delete(recursive: true));
    final file = File('${folder.path}/note.txt');
    await file.writeAsString('untouched');

    await expectLater(
      _run(
        source: folder.path,
        destination: folder.path,
        mode: SyncMode.mirror,
      ),
      throwsA(
        isA<AppFailure>().having(
          (error) => error.code,
          'code',
          AppFailureCode.sameLocation,
        ),
      ),
    );
    expect(await file.readAsString(), 'untouched');
  });

  test('missing destination does not delete an existing backup', () async {
    final backup = await Directory.systemTemp.createTemp('copi_backup_');
    addTearDown(() async => backup.delete(recursive: true));
    final kept = File('${backup.path}/kept.txt');
    await kept.writeAsString('safe');

    await expectLater(
      _run(
        source: backup.path,
        destination: '${backup.path}-missing',
        mode: SyncMode.mirror,
      ),
      throwsA(
        isA<AppFailure>().having(
          (error) => error.code,
          'code',
          AppFailureCode.destinationUnavailable,
        ),
      ),
    );
    expect(await kept.readAsString(), 'safe');
  });

  test(
    'an unreadable source is logged as access denied and not copied',
    () async {
      final source = await Directory.systemTemp.createTemp(
        'copi_locked_source_',
      );
      final destination = await Directory.systemTemp.createTemp(
        'copi_locked_dest_',
      );
      addTearDown(() async {
        await Process.run('chmod', ['u+rwx', source.path]);
        if (source.existsSync()) {
          await source.delete(recursive: true);
        }
        if (destination.existsSync()) {
          await destination.delete(recursive: true);
        }
      });
      await File(p.join(source.path, 'photo.jpg')).writeAsString('secret');
      await Process.run('chmod', ['000', source.path]);

      await expectLater(
        _run(
          source: source.path,
          destination: destination.path,
          mode: SyncMode.additive,
        ),
        throwsA(
          isA<AppFailure>().having(
            (error) => error.code,
            'code',
            AppFailureCode.accessDenied,
          ),
        ),
      );
      expect(
        File(p.join(destination.path, p.basename(source.path), 'photo.jpg'))
            .existsSync(),
        isFalse,
      );
    },
  );

  test('a failed copy keeps the previous file', () async {
    final source = await Directory.systemTemp.createTemp('copi_fail_source_');
    final destination = await Directory.systemTemp.createTemp(
      'copi_fail_dest_',
    );
    addTearDown(() async {
      await source.delete(recursive: true);
      if (destination.existsSync()) {
        await destination.delete(recursive: true);
      }
    });
    await File(p.join(source.path, 'photo.jpg')).writeAsString('new');
    final placed = Directory(p.join(destination.path, p.basename(source.path)));
    await placed.create();
    final previous = File(p.join(placed.path, 'photo.jpg'));
    await previous.writeAsString('old');
    await previous.setLastModified(DateTime.utc(2020));
    // Папка только для чтения: новый файл рядом записать нельзя.
    await Process.run('chmod', ['555', placed.path]);
    addTearDown(() => Process.run('chmod', ['755', placed.path]));

    await expectLater(
      _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.additive,
        onConflict: (path) async => const ConflictDecision(
          action: ConflictAction.replace,
          applyToAll: false,
        ),
      ),
      throwsA(
        isA<AppFailure>().having(
          (error) => error.code,
          'code',
          AppFailureCode.fileFailed,
        ),
      ),
    );
    expect(await previous.readAsString(), 'old');
  });

  test('cancel does not start the next file', () async {
    final source = await Directory.systemTemp.createTemp('copi_cancel_source_');
    final destination = await Directory.systemTemp.createTemp(
      'copi_cancel_dest_',
    );
    addTearDown(() async {
      await source.delete(recursive: true);
      await destination.delete(recursive: true);
    });
    await File('${source.path}/a.txt').writeAsString('a');
    await File('${source.path}/b.txt').writeAsString('b');
    final token = CancellationToken();

    await SyncEngine(_quietLog()).run(
      jobs: [
        SyncRequest(
          sourcePath: source.path,
          destinationPath: destination.path,
          mode: SyncMode.additive,
          scope: CopyScope.folder,
        ),
      ],
      cancellation: token,
      onProgress: (progress) {
        if (progress.processedFiles >= 1) {
          token.cancel();
        }
      },
    );

    final placed = Directory(p.join(destination.path, p.basename(source.path)));
    final names = placed
        .listSync()
        .whereType<File>()
        .map((file) => p.basename(file.path))
        .toList();
    expect(names, ['a.txt']);
  });

  test(
    'the chosen folder is copied onto the disk under its own name',
    () async {
      final disk = await Directory.systemTemp.createTemp('copi_disk_');
      final home = await Directory.systemTemp.createTemp('copi_home_');
      addTearDown(() async {
        await disk.delete(recursive: true);
        await home.delete(recursive: true);
      });
      final downloads = Directory(p.join(home.path, 'Downloads'));
      await downloads.create();
      await File(p.join(downloads.path, 'photo.jpg')).writeAsString('one');
      await File(p.join(disk.path, 'other.txt')).writeAsString('keep');

      await _run(
        source: downloads.path,
        destination: disk.path,
        mode: SyncMode.additive,
      );
      expect(
        await File(p.join(disk.path, 'Downloads', 'photo.jpg')).readAsString(),
        'one',
      );
      expect(File(p.join(disk.path, 'photo.jpg')).existsSync(), isFalse);
      expect(await File(p.join(disk.path, 'other.txt')).readAsString(), 'keep');

      await File(p.join(downloads.path, 'photo2.jpg')).writeAsString('two');
      await _run(
        source: downloads.path,
        destination: disk.path,
        mode: SyncMode.additive,
      );
      expect(
        await File(p.join(disk.path, 'Downloads', 'photo2.jpg')).readAsString(),
        'two',
      );
      expect(
        await File(p.join(disk.path, 'Downloads', 'photo.jpg')).readAsString(),
        'one',
      );
    },
  );

  test('same name asks, keep both leaves the old file', () async {
    final source = await Directory.systemTemp.createTemp('copi_ask_source_');
    final destination = await Directory.systemTemp.createTemp('copi_ask_dest_');
    addTearDown(() async {
      await source.delete(recursive: true);
      if (destination.existsSync()) {
        await destination.delete(recursive: true);
      }
    });
    final placed = Directory(p.join(destination.path, p.basename(source.path)));
    await placed.create();
    await File(p.join(source.path, 'photo.jpg')).writeAsString('new');
    final previous = File(p.join(placed.path, 'photo.jpg'));
    await previous.writeAsString('old');
    await previous.setLastModified(DateTime.utc(2020));
    await File(p.join(placed.path, 'photo (1).jpg')).writeAsString('taken');
    await File(p.join(placed.path, 'extra.txt')).writeAsString('stay');
    final asked = <String>[];

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.additive,
      onConflict: (path) async {
        asked.add(path);
        return const ConflictDecision(
          action: ConflictAction.keepBoth,
          applyToAll: false,
        );
      },
    );

    expect(asked, ['photo.jpg']);
    expect(await File(p.join(placed.path, 'photo.jpg')).readAsString(), 'old');
    expect(
      await File(p.join(placed.path, 'photo (1).jpg')).readAsString(),
      'taken',
    );
    expect(
      await File(p.join(placed.path, 'photo (2).jpg')).readAsString(),
      'new',
    );
    expect(await File(p.join(placed.path, 'extra.txt')).readAsString(), 'stay');
  });

  test('apply to all asks once and skip leaves both files', () async {
    final source = await Directory.systemTemp.createTemp('copi_all_source_');
    final destination = await Directory.systemTemp.createTemp('copi_all_dest_');
    addTearDown(() async {
      await source.delete(recursive: true);
      if (destination.existsSync()) {
        await destination.delete(recursive: true);
      }
    });
    final placed = Directory(p.join(destination.path, p.basename(source.path)));
    await placed.create();
    await File(p.join(source.path, 'a.jpg')).writeAsString('a-new');
    await File(p.join(source.path, 'b.jpg')).writeAsString('b-new');
    final older = DateTime.utc(2020);
    final previousA = File(p.join(placed.path, 'a.jpg'));
    final previousB = File(p.join(placed.path, 'b.jpg'));
    await previousA.writeAsString('a-old');
    await previousB.writeAsString('b-old');
    await previousA.setLastModified(older);
    await previousB.setLastModified(older);
    var asked = 0;

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.additive,
      onConflict: (path) async {
        asked += 1;
        return const ConflictDecision(
          action: ConflictAction.skip,
          applyToAll: true,
        );
      },
    );

    expect(asked, 1);
    expect(await File(p.join(placed.path, 'a.jpg')).readAsString(), 'a-old');
    expect(await File(p.join(placed.path, 'b.jpg')).readAsString(), 'b-old');
  });

  test('an unchanged file is not asked about', () async {
    final source = await Directory.systemTemp.createTemp('copi_same_source_');
    final destination = await Directory.systemTemp.createTemp(
      'copi_same_dest_',
    );
    addTearDown(() async {
      await source.delete(recursive: true);
      if (destination.existsSync()) {
        await destination.delete(recursive: true);
      }
    });
    final placed = Directory(p.join(destination.path, p.basename(source.path)));
    await placed.create();
    final stamp = DateTime.utc(2024, 6, 1, 12);
    final sourceFile = File(p.join(source.path, 'photo.jpg'));
    final destinationFile = File(p.join(placed.path, 'photo.jpg'));
    await sourceFile.writeAsString('same');
    await destinationFile.writeAsString('same');
    await sourceFile.setLastModified(stamp);
    await destinationFile.setLastModified(stamp);
    var asked = 0;

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.additive,
      onConflict: (path) async {
        asked += 1;
        return const ConflictDecision(
          action: ConflictAction.replace,
          applyToAll: false,
        );
      },
    );

    expect(asked, 0);
    expect(await destinationFile.readAsString(), 'same');
  });

  test('contents land in the chosen folder without a wrapper', () async {
    final source = await Directory.systemTemp.createTemp(
      'copi_contents_source_',
    );
    final destination = await Directory.systemTemp.createTemp(
      'copi_contents_dest_',
    );
    addTearDown(() async {
      await source.delete(recursive: true);
      await destination.delete(recursive: true);
    });
    await File('${source.path}/note.txt').writeAsString('note');
    await Directory('${source.path}/nested').create();
    await File('${source.path}/nested/inner.txt').writeAsString('inner');
    await File('${destination.path}/keep.txt').writeAsString('keep');

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.additive,
      scope: CopyScope.contents,
    );

    expect(await File('${destination.path}/note.txt').readAsString(), 'note');
    expect(
      await File('${destination.path}/nested/inner.txt').readAsString(),
      'inner',
    );
    expect(File('${destination.path}/keep.txt').existsSync(), isTrue);
    expect(
      Directory(p.join(destination.path, p.basename(source.path))).existsSync(),
      isFalse,
    );

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.mirror,
      scope: CopyScope.contents,
    );
    expect(File('${destination.path}/keep.txt').existsSync(), isFalse);
    expect(await File('${destination.path}/note.txt').readAsString(), 'note');
  });

  for (final mode in SyncMode.values) {
    test(
      'a second run changes nothing and asks nothing (${mode.name})',
      () async {
        final (source, destination) = await _pair('again_${mode.name}');
        await Directory(p.join(source.path, 'sub', 'deep'))
            .create(recursive: true);
        await File(p.join(source.path, 'a.txt')).writeAsString('a');
        await File(p.join(source.path, 'sub', 'deep', 'b.txt'))
            .writeAsString('b');
        await File(p.join(source.path, '.hidden')).writeAsString('h');
        await File(p.join(source.path, 'old.txt'))
          ..writeAsStringSync('old')
          ..setLastModifiedSync(DateTime(2021, 3, 4, 5, 6, 7));
        Link(p.join(source.path, 'alias')).createSync('a.txt');
        final placed = p.join(destination.path, p.basename(source.path));

        await _run(
          source: source.path,
          destination: destination.path,
          mode: mode,
        );
        final first = _listing(placed);
        final asked = <String>[];
        await _run(
          source: source.path,
          destination: destination.path,
          mode: mode,
          onConflict: (path) async {
            asked.add(path);
            return const ConflictDecision(
              action: ConflictAction.keepBoth,
              applyToAll: false,
            );
          },
        );

        expect(asked, isEmpty);
        expect(_listing(placed), first);
        expect(first, contains('sub/deep/b.txt'));
      },
    );
  }

  test(
    'empty folders are copied, and only the mirror drops them again',
    () async {
      final (source, destination) = await _pair('empty');
      await Directory(p.join(source.path, 'empty')).create();
      await Directory(p.join(source.path, 'full')).create();
      await File(p.join(source.path, 'full', 'x.txt')).writeAsString('x');
      final placed = p.join(destination.path, p.basename(source.path));

      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.additive,
      );
      expect(_listing(placed), ['empty/', 'full/', 'full/x.txt']);

      await Directory(p.join(source.path, 'empty')).delete();
      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.additive,
      );
      expect(_listing(placed), contains('empty/'));

      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.mirror,
      );
      expect(_listing(placed), ['full/', 'full/x.txt']);
    },
  );

  test(
    'a name that differs only by letter case is renamed, not lost',
    () async {
      final (source, destination) = await _pair('case');
      if (!isCaseInsensitiveDirectory(destination.path)) {
        markTestSkipped('This disk tells letter case apart.');
        return;
      }
      await File(p.join(source.path, 'a.txt')).writeAsString('data');
      await Directory(p.join(source.path, 'Docs')).create();
      await File(p.join(source.path, 'Docs', 'x.txt')).writeAsString('x');
      final placed = p.join(destination.path, p.basename(source.path));
      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.mirror,
      );

      File(p.join(source.path, 'a.txt'))
          .renameSync(p.join(source.path, 'A.txt'));
      Directory(p.join(source.path, 'Docs'))
          .renameSync(p.join(source.path, 'docs'));
      final asked = <String>[];
      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.mirror,
        onConflict: (path) async {
          asked.add(path);
          return const ConflictDecision(
            action: ConflictAction.replace,
            applyToAll: false,
          );
        },
      );

      expect(asked, isEmpty);
      expect(_listing(placed), ['A.txt', 'docs/', 'docs/x.txt']);
      expect(await File(p.join(placed, 'A.txt')).readAsString(), 'data');
      expect(await File(p.join(placed, 'docs', 'x.txt')).readAsString(), 'x');
    },
  );

  test('the same name in another unicode form is one file', () async {
    final (source, destination) = await _pair('unicode');
    const composed = '\u0439.txt';
    const decomposed = '\u0438\u0306.txt';
    final sourceFile = File(p.join(source.path, composed));
    await sourceFile.writeAsString('data');
    final placed = Directory(p.join(destination.path, p.basename(source.path)));
    await placed.create();
    await File(p.join(placed.path, decomposed))
      ..writeAsStringSync('data')
      ..setLastModifiedSync(sourceFile.lastModifiedSync());
    final asked = <String>[];

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.mirror,
      onConflict: (path) async {
        asked.add(path);
        return const ConflictDecision(
          action: ConflictAction.replace,
          applyToAll: false,
        );
      },
    );

    expect(asked, isEmpty);
    final names = placed.listSync().map((entity) => p.basename(entity.path));
    expect(names, hasLength(1));
    expect(File(p.join(placed.path, names.single)).readAsStringSync(), 'data');
  });

  test(
    'mirror replaces a file by a folder and a folder by a file in one run',
    () async {
      final (source, destination) = await _pair('types');
      await Directory(p.join(source.path, 'a')).create();
      await File(p.join(source.path, 'a', 'x.txt')).writeAsString('x');
      await File(p.join(source.path, 'b')).writeAsString('file');
      final placed = Directory(
        p.join(destination.path, p.basename(source.path)),
      );
      await Directory(p.join(placed.path, 'b')).create(recursive: true);
      await File(p.join(placed.path, 'b', 'old.txt')).writeAsString('old');
      await File(p.join(placed.path, 'a')).writeAsString('i am a file');

      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.mirror,
      );
      expect(_listing(placed.path), ['a/', 'a/x.txt', 'b']);
      expect(await File(p.join(placed.path, 'b')).readAsString(), 'file');

      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.mirror,
      );
      expect(_listing(placed.path), ['a/', 'a/x.txt', 'b']);
    },
  );

  group('additive asks when a file and a folder meet', () {
    Future<(String, String)> arrange() async {
      final (source, destination) = await _pair('additive_types');
      await Directory(p.join(source.path, 'album')).create();
      await File(p.join(source.path, 'album', 'photo.jpg'))
          .writeAsString('photo');
      await File(p.join(source.path, 'note')).writeAsString('note');
      final placed = Directory(
        p.join(destination.path, p.basename(source.path)),
      );
      await placed.create();
      await File(p.join(placed.path, 'album')).writeAsString('blocker');
      await Directory(p.join(placed.path, 'note')).create();
      await File(p.join(placed.path, 'note', 'keep.txt')).writeAsString('keep');
      return (source.path, destination.path);
    }

    Future<List<String>> runWith(
      (String, String) paths,
      ConflictAction action,
    ) async {
      final asked = <String>[];
      await _run(
        source: paths.$1,
        destination: paths.$2,
        mode: SyncMode.additive,
        onConflict: (path) async {
          asked.add(path);
          return ConflictDecision(action: action, applyToAll: true);
        },
      );
      return asked;
    }

    String placedOf((String, String) paths) =>
        p.join(paths.$2, p.basename(paths.$1));

    test('skip leaves both as they were', () async {
      final paths = await arrange();
      final asked = await runWith(paths, ConflictAction.skip);
      expect(asked, hasLength(1));
      expect(_listing(placedOf(paths)), ['album', 'note/', 'note/keep.txt']);
    });

    test('keep both puts the source under a free name', () async {
      final paths = await arrange();
      await runWith(paths, ConflictAction.keepBoth);
      expect(
        _listing(placedOf(paths)),
        [
          'album',
          'album (1)/',
          'album (1)/photo.jpg',
          'note (1)',
          'note/',
          'note/keep.txt',
        ]..sort(),
      );
    });

    test('replace removes what was there', () async {
      final paths = await arrange();
      await runWith(paths, ConflictAction.replace);
      expect(_listing(placedOf(paths)), ['album/', 'album/photo.jpg', 'note']);
    });
  });

  group('mirror with only the contents asks before it removes', () {
    Future<(Directory, Directory)> arrange() async {
      final (source, destination) = await _pair('confirm');
      await File(p.join(source.path, 'new.txt')).writeAsString('new');
      await File(p.join(destination.path, 'mine.txt')).writeAsString('mine');
      return (source, destination);
    }

    test('declining changes nothing', () async {
      final (source, destination) = await arrange();
      final notices = <DeletionNotice>[];
      final phases = <SyncPhase>[];

      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.mirror,
        scope: CopyScope.contents,
        onProgress: (progress) => phases.add(progress.phase),
        onConfirmDeletion: (notice) async {
          notices.add(notice);
          return false;
        },
      );

      expect(notices, hasLength(1));
      expect(notices.single.fileCount, 1);
      expect(
        p.basename(notices.single.destinationPath),
        p.basename(destination.path),
      );
      expect(phases.last, SyncPhase.cancelled);
      expect(_listing(destination.path), ['mine.txt']);
    });

    test('confirming removes the extras and copies', () async {
      final (source, destination) = await arrange();

      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.mirror,
        scope: CopyScope.contents,
        onConfirmDeletion: (_) async => true,
      );

      expect(_listing(destination.path), ['new.txt']);
    });

    test('nothing to remove means no question', () async {
      final (source, destination) = await arrange();
      await File(p.join(destination.path, 'mine.txt')).delete();
      var asked = 0;

      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.mirror,
        scope: CopyScope.contents,
        onConfirmDeletion: (_) async {
          asked += 1;
          return false;
        },
      );

      expect(asked, 0);
      expect(_listing(destination.path), ['new.txt']);
    });

    test('the folder scope and the additive mode never ask', () async {
      final (source, destination) = await arrange();
      final placed = Directory(
        p.join(destination.path, p.basename(source.path)),
      );
      await placed.create();
      await File(p.join(placed.path, 'extra.txt')).writeAsString('extra');
      var asked = 0;
      Future<bool> count(DeletionNotice _) async {
        asked += 1;
        return false;
      }

      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.mirror,
        onConfirmDeletion: count,
      );
      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.additive,
        scope: CopyScope.contents,
        onConfirmDeletion: count,
      );

      expect(asked, 0);
      expect(File(p.join(placed.path, 'extra.txt')).existsSync(), isFalse);
      expect(File(p.join(destination.path, 'mine.txt')).existsSync(), isTrue);
    });
  });

  group('a link in the destination never carries a write outside', () {
    Future<(String, String, Directory)> arrange() async {
      final (source, destination) = await _pair('through_link');
      final outside = await Directory.systemTemp.createTemp('copi_outside_');
      addTearDown(() => outside.delete(recursive: true));
      await Directory(p.join(source.path, 'dir')).create();
      await File(p.join(source.path, 'dir', 'x.txt')).writeAsString('x');
      final placed = Directory(
        p.join(destination.path, p.basename(source.path)),
      );
      await placed.create();
      Link(p.join(placed.path, 'dir')).createSync(outside.path);
      return (source.path, destination.path, outside);
    }

    test('mirror turns the link into a real folder', () async {
      final (source, destination, outside) = await arrange();
      await _run(
        source: source,
        destination: destination,
        mode: SyncMode.mirror,
      );
      final placed = p.join(destination, p.basename(source));
      expect(
        FileSystemEntity.typeSync(p.join(placed, 'dir'), followLinks: false),
        FileSystemEntityType.directory,
      );
      expect(File(p.join(placed, 'dir', 'x.txt')).existsSync(), isTrue);
      expect(outside.listSync(), isEmpty);
    });

    for (final action in ConflictAction.values) {
      test('additive with ${action.name} writes nothing outside', () async {
        final (source, destination, outside) = await arrange();
        await _run(
          source: source,
          destination: destination,
          mode: SyncMode.additive,
          onConflict: (path) async =>
              ConflictDecision(action: action, applyToAll: true),
        );
        expect(outside.listSync(), isEmpty);
      });
    }
  });

  test('a file listed as content-different is copied despite equal stamps', () {
    final stamp = DateTime.utc(2024);
    FileSnapshot snapshot() =>
        FileSnapshot(relativePath: 'a.txt', size: 4, modified: stamp);
    final tree = SyncTree(files: {'a.txt': snapshot()}, directories: const {});

    expect(
      planOperations(source: tree, destination: tree, mode: SyncMode.mirror),
      isEmpty,
    );
    final plan = planOperations(
      source: tree,
      destination: tree,
      mode: SyncMode.mirror,
      contentDiffers: const {'a.txt'},
    );
    expect(plan.map((o) => o.action), [PlannedAction.copy]);
  });

  test('a letter-case rename is planned as a rename, not copy and delete', () {
    final stamp = DateTime.utc(2024);
    FileSnapshot snapshot(String path) =>
        FileSnapshot(relativePath: path, size: 4, modified: stamp);
    final source = SyncTree(
      files: {'A.txt': snapshot('A.txt'), 'docs/X.txt': snapshot('docs/X.txt')},
      directories: {'docs'},
    );
    final destination = SyncTree(
      files: {
        'a.txt': snapshot('a.txt'),
        'Docs/x.txt': snapshot('Docs/x.txt'),
        'Docs/old.txt': snapshot('Docs/old.txt'),
      },
      directories: {'Docs'},
    );

    String describe(PlannedOperation o) =>
        '${o.action.name}:${o.renamedFrom == null ? '' : '${o.renamedFrom}>'}'
        '${o.relativePath}';

    expect(
      planOperations(
        source: source,
        destination: destination,
        mode: SyncMode.mirror,
        caseInsensitive: true,
      ).map(describe),
      [
        'rename:Docs>docs',
        'rename:a.txt>A.txt',
        'rename:docs/x.txt>docs/X.txt',
        'deleteFile:docs/old.txt',
      ],
    );
    expect(
      planOperations(
        source: source,
        destination: destination,
        mode: SyncMode.mirror,
      ).map(describe),
      containsAll(['copy:A.txt', 'deleteFile:a.txt']),
    );
  });

  test('another unicode form of a name is planned as a rename', () {
    final stamp = DateTime.utc(2024);
    FileSnapshot snapshot(String path) =>
        FileSnapshot(relativePath: path, size: 4, modified: stamp);
    const composed = '\u0439.txt';
    const decomposed = '\u0438\u0306.txt';

    final plan = planOperations(
      source: SyncTree(
        files: {composed: snapshot(composed)},
        directories: const {},
      ),
      destination: SyncTree(
        files: {decomposed: snapshot(decomposed)},
        directories: const {},
      ),
      mode: SyncMode.mirror,
    );

    expect(plan.map((o) => o.action), [PlannedAction.rename]);
    expect(plan.single.renamedFrom, decomposed);
  });
}

/// Хешер для тестов: подменяет ответ для записанной копии (`uncached`).
class _FakeHasher implements FileHasher {
  _FakeHasher({this.badCopies = 0, this.onHash});

  /// Сколько первых проверок копии вернут чужой хеш.
  int badCopies;
  final void Function()? onHash;
  final FileHasher _real = const NativeFileHasher();

  @override
  Future<String> hash(String path, {bool uncached = false}) async {
    onHash?.call();
    final real = await _real.hash(path, uncached: uncached);
    if (uncached && badCopies > 0 && path.contains('copi_integrity_dst_')) {
      badCopies -= 1;
      return 'bad-$real';
    }
    return real;
  }
}

void _integrityTests() => group('integrity by hash', () {
  Future<(Talker, Directory, Directory, Directory)> arrange({
    String? existing,
  }) async {
    final source = await Directory.systemTemp.createTemp('copi_integrity_src_');
    final destination = await Directory.systemTemp.createTemp(
      'copi_integrity_dst_',
    );
    addTearDown(() async {
      await source.delete(recursive: true);
      await destination.delete(recursive: true);
    });
    File(p.join(source.path, 'a.txt')).writeAsStringSync('AAAA');
    final placed = Directory(p.join(destination.path, p.basename(source.path)))
      ..createSync();
    if (existing != null) {
      File(p.join(placed.path, 'a.txt')).writeAsStringSync(existing);
    }
    return (
      Talker(settings: TalkerSettings(useConsoleLogs: false)),
      source,
      destination,
      placed,
    );
  }

  Future<void> go(
    Talker talker,
    Directory source,
    Directory destination, {
    bool deepCheck = false,
    FileHasher? hasher,
    CancellationToken? cancellation,
    SyncMode mode = SyncMode.mirror,
  }) => SyncEngine(AppLog(talker), hasher: hasher ?? const NativeFileHasher())
      .run(
        jobs: [
          SyncRequest(
            sourcePath: source.path,
            destinationPath: destination.path,
            mode: mode,
            scope: CopyScope.folder,
            deepCheck: deepCheck,
          ),
        ],
        cancellation: cancellation ?? CancellationToken(),
        onProgress: (_) {},
      );

  String log(Talker talker) =>
      talker.history.map((e) => e.generateTextMessage()).join('\n');

  test('every written file is verified and the summary says so', () async {
    final (talker, source, destination, placed) = await arrange();

    await go(talker, source, destination);

    expect(File(p.join(placed.path, 'a.txt')).readAsStringSync(), 'AAAA');
    expect(log(talker), contains('verified 1 file(s) against the source'));
  });

  test('a bad copy is tried once more and then accepted if right', () async {
    final (talker, source, destination, placed) = await arrange();

    await go(talker, source, destination, hasher: _FakeHasher(badCopies: 1));

    expect(File(p.join(placed.path, 'a.txt')).readAsStringSync(), 'AAAA');
    expect(log(talker), contains('does not match the source, trying once'));
  });

  test('a copy that stays bad stops the run and is removed', () async {
    final (talker, source, destination, placed) = await arrange();

    await expectLater(
      go(talker, source, destination, hasher: _FakeHasher(badCopies: 2)),
      throwsA(
        isA<AppFailure>().having(
          (e) => e.code,
          'code',
          AppFailureCode.verificationFailed,
        ),
      ),
    );

    expect(File(p.join(placed.path, 'a.txt')).existsSync(), isFalse);
  });

  test('a bad replacement never touches the good old file', () async {
    final (talker, source, destination, placed) = await arrange(
      existing: 'old!',
    );
    File(p.join(placed.path, 'a.txt')).setLastModifiedSync(DateTime.utc(2020));

    await expectLater(
      go(talker, source, destination, hasher: _FakeHasher(badCopies: 2)),
      throwsA(isA<AppFailure>()),
    );

    expect(File(p.join(placed.path, 'a.txt')).readAsStringSync(), 'old!');
    expect(_listing(placed.path), ['a.txt']);
  });

  group('deep check', () {
    Future<(Talker, Directory, Directory, File)>
    sameStampDifferentBytes() async {
      final (talker, source, destination, placed) = await arrange(
        existing: 'BBBB',
      );
      final stamp = DateTime.utc(2024, 6, 1, 12);
      File(p.join(source.path, 'a.txt')).setLastModifiedSync(stamp);
      final target = File(p.join(placed.path, 'a.txt'))
        ..setLastModifiedSync(stamp);
      return (talker, source, destination, target);
    }

    test('without it a same-size same-date change is not noticed', () async {
      final (talker, source, destination, target) =
          await sameStampDifferentBytes();

      await go(talker, source, destination);

      expect(target.readAsStringSync(), 'BBBB');
    });

    test('with it the changed content is replaced', () async {
      final (talker, source, destination, target) =
          await sameStampDifferentBytes();

      await go(talker, source, destination, deepCheck: true);

      expect(target.readAsStringSync(), 'AAAA');
      expect(log(talker), contains('compared 1 file(s)'));
      expect(log(talker), contains('1 differ'));
    });

    test('identical files are left alone', () async {
      final (talker, source, destination, target) =
          await sameStampDifferentBytes();
      target.writeAsStringSync('AAAA');
      target.setLastModifiedSync(DateTime.utc(2024, 6, 1, 12));

      await go(talker, source, destination, deepCheck: true);

      expect(log(talker), contains('0 differ'));
      expect(log(talker), contains('copied 0 file(s)'));
    });

    test('cancelling during the check changes nothing', () async {
      final (talker, source, destination, target) =
          await sameStampDifferentBytes();
      final token = CancellationToken();
      // Первый хеш уже запущен: следующий файл не начнётся.
      File(p.join(source.path, 'b.txt')).writeAsStringSync('B');
      File(p.join(target.parent.path, 'b.txt')).writeAsStringSync('B');
      final stamp = DateTime.utc(2024, 6, 1, 12);
      File(p.join(source.path, 'b.txt')).setLastModifiedSync(stamp);
      File(p.join(target.parent.path, 'b.txt')).setLastModifiedSync(stamp);

      await go(
        talker,
        source,
        destination,
        deepCheck: true,
        cancellation: token,
        hasher: _FakeHasher(onHash: token.cancel),
      );

      expect(target.readAsStringSync(), 'BBBB');
    });
  });
});

void _mirrorChangedFileTests() => group('a changed file in the mirror', () {
  Future<(Directory, Directory, File)> arrange(String name) async {
    final (source, destination) = await _pair(name);
    final placed = Directory(p.join(destination.path, p.basename(source.path)))
      ..createSync();
    File(p.join(source.path, 'photo.jpg')).writeAsStringSync('new');
    File(p.join(placed.path, 'photo.jpg'))
      ..writeAsStringSync('old')
      ..setLastModifiedSync(DateTime.utc(2020));
    return (source, destination, File(p.join(placed.path, 'photo.jpg')));
  }

  test('is replaced without asking and leaves no extra copy', () async {
    final (source, destination, target) = await arrange('mirror_changed');
    final asked = <String>[];

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.mirror,
      onConflict: (path) async {
        asked.add(path);
        return const ConflictDecision(
          action: ConflictAction.keepBoth,
          applyToAll: false,
        );
      },
    );

    expect(asked, isEmpty);
    expect(target.readAsStringSync(), 'new');
    expect(_listing(target.parent.path), ['photo.jpg']);
  });

  test('still asks in the additive mode', () async {
    final (source, destination, target) = await arrange('additive_changed');
    final asked = <String>[];

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.additive,
      onConflict: (path) async {
        asked.add(path);
        return const ConflictDecision(
          action: ConflictAction.skip,
          applyToAll: false,
        );
      },
    );

    expect(asked, ['photo.jpg']);
    expect(target.readAsStringSync(), 'old');
  });
});

void _appleDoubleTests() => group('AppleDouble companions made by macOS', () {
  // Сигнатура AppleDouble: 00 05 16 07, дальше версия и служебные поля.
  const appleDouble = [0x00, 0x05, 0x16, 0x07, 0x00, 0x02, 0x00, 0x00];

  test('mirror does not try to remove them and finishes', () async {
    final (source, destination) = await _pair('apple_double_mirror');
    File(p.join(source.path, 'a.txt')).writeAsStringSync('a');
    final placed = Directory(p.join(destination.path, p.basename(source.path)))
      ..createSync();
    File(p.join(placed.path, 'a.txt')).writeAsStringSync('a');
    File(p.join(placed.path, '._a.txt')).writeAsBytesSync(appleDouble);

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.mirror,
    );

    expect(File(p.join(placed.path, '._a.txt')).existsSync(), isTrue);
    expect(File(p.join(placed.path, 'a.txt')).readAsStringSync(), 'a');
  });

  test('they are not copied from the source either', () async {
    final (source, destination) = await _pair('apple_double_source');
    File(p.join(source.path, 'a.txt')).writeAsStringSync('a');
    File(p.join(source.path, '._a.txt')).writeAsBytesSync(appleDouble);

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.additive,
    );

    final placed = p.join(destination.path, p.basename(source.path));
    expect(_listing(placed), ['a.txt']);
  });

  test('a real file that only has such a name is still a real file', () async {
    final (source, destination) = await _pair('apple_double_real');
    File(p.join(source.path, '._notes')).writeAsStringSync('my own notes');
    final placed = Directory(p.join(destination.path, p.basename(source.path)))
      ..createSync();
    File(p.join(placed.path, '._old')).writeAsStringSync('mine too');

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.mirror,
    );

    expect(_listing(placed.path), ['._notes']);
    expect(
      File(p.join(placed.path, '._notes')).readAsStringSync(),
      'my own notes',
    );
  });

  test('the scan counts them so the log can say so', () async {
    final (source, _) = await _pair('apple_double_count');
    File(p.join(source.path, 'a.txt')).writeAsStringSync('a');
    File(p.join(source.path, '._a.txt')).writeAsBytesSync(appleDouble);
    File(p.join(source.path, '._empty')).writeAsBytesSync(const []);

    final tree = scanSyncTree(source.path);

    expect(tree.files.keys, containsAll(['a.txt', '._empty']));
    expect(tree.files.containsKey('._a.txt'), isFalse);
    expect(tree.metadataFiles, 1);
  });
});

/// Две пустые временные папки. Обе убираются после теста.
void _progressTests() => group('what the progress screen can show', () {
  test('background scan gives the same tree as the plain one', () async {
    final (source, _) = await _pair('bg_scan');
    Directory(p.join(source.path, 'sub', 'deep')).createSync(recursive: true);
    File(p.join(source.path, 'a.txt')).writeAsStringSync('a');
    File(p.join(source.path, 'sub', 'b.txt')).writeAsStringSync('bb');
    File(p.join(source.path, 'sub', 'deep', 'c.txt')).writeAsStringSync('c');
    Link(p.join(source.path, 'link')).createSync('a.txt');

    final plain = scanSyncTree(source.path);
    final background = await scanSyncTreeInBackground(
      source.path,
      isCancelled: () => false,
    );

    expect(background, isNotNull);
    expect(background!.files.keys.toSet(), plain.files.keys.toSet());
    expect(
      background.files.map((key, value) => MapEntry(key, value.size)),
      plain.files.map((key, value) => MapEntry(key, value.size)),
    );
    expect(background.directories, plain.directories);
    expect(background.links, plain.links);
  });

  test('background scan reports how many entries it has seen', () async {
    final (source, _) = await _pair('bg_count');
    for (var i = 0; i < 450; i++) {
      File(p.join(source.path, 'f$i.txt')).writeAsStringSync('x');
    }
    final seen = <int>[];

    final tree = await scanSyncTreeInBackground(
      source.path,
      onProgress: seen.add,
      isCancelled: () => false,
    );

    expect(tree!.files, hasLength(450));
    expect(seen, isNotEmpty);
    expect(seen, orderedEquals([...seen]..sort()));
    expect(seen.last, lessThanOrEqualTo(450));
  });

  test('background scan of a missing folder throws the same error', () async {
    final (source, _) = await _pair('bg_missing');
    final missing = p.join(source.path, 'nope');

    await expectLater(
      scanSyncTreeInBackground(missing, isCancelled: () => false),
      throwsA(
        isA<FileSystemException>().having(
          (error) => error.path,
          'path',
          startsWith(missing),
        ),
      ),
    );
  });

  test('background scan stops when cancelled', () async {
    final (source, _) = await _pair('bg_cancel');
    File(p.join(source.path, 'a.txt')).writeAsStringSync('a');

    final tree = await scanSyncTreeInBackground(
      source.path,
      isCancelled: () => true,
    );

    expect(tree, isNull);
  });

  test(
    'the first event is already about reading and steps come in order',
    () async {
      final (source, destination) = await _pair('steps');
      File(p.join(source.path, 'a.txt')).writeAsStringSync('a');
      final events = <SyncProgress>[];

      await _run(
        source: source.path,
        destination: destination.path,
        mode: SyncMode.mirror,
        onProgress: events.add,
      );

      expect(events.first.phase, SyncPhase.scanning);
      expect(events.first.activity, SyncActivity.readingSource);
      final steps = <SyncActivity>[];
      for (final event in events) {
        final activity = event.activity;
        if (activity != null && (steps.isEmpty || steps.last != activity)) {
          steps.add(activity);
        }
      }
      expect(steps, [
        SyncActivity.readingSource,
        SyncActivity.readingDestination,
        SyncActivity.planning,
      ]);
      expect(events.last.phase, SyncPhase.done);
      expect(events.last.activity, isNull);
    },
  );

  test('verifying shows up only for big files', () async {
    final (source, destination) = await _pair('verify_shown');
    File(p.join(source.path, 'small.txt')).writeAsStringSync('a');
    File(p.join(source.path, 'big.bin'))
        .writeAsBytesSync(Uint8List(SyncEngine.verifyShownFrom + 1));
    final events = <SyncProgress>[];

    await _run(
      source: source.path,
      destination: destination.path,
      mode: SyncMode.mirror,
      onProgress: events.add,
    );

    final verifying = events
        .where((event) => event.activity == SyncActivity.verifying)
        .toList();
    expect(verifying, isNotEmpty);
    expect(
      verifying.every((event) => event.phase == SyncPhase.copying),
      isTrue,
    );
    expect(verifying.map((event) => event.currentFile).toSet(), {
      anyOf(contains('big.bin'), isNull),
    });
  });

  test(
    'both folders are read in one go with the disk letter-case check',
    () async {
      final (source, destination) = await _pair('pair_scan');
      File(p.join(source.path, 'a.txt')).writeAsStringSync('a');
      Directory(p.join(source.path, 'sub')).createSync();
      File(p.join(destination.path, 'old.txt')).writeAsStringSync('old');
      final seen = <(bool, int)>[];

      final scan = await scanFoldersInBackground(
        source: source.path,
        destination: destination.path,
        onProgress: (inSource, count) => seen.add((inSource, count)),
      );

      expect(scan, isNotNull);
      expect(scan!.source.files.keys, ['a.txt']);
      expect(scan.source.directories, {'sub'});
      expect(scan.destination.files.keys, ['old.txt']);
      expect(
        scan.caseInsensitive,
        isCaseInsensitiveDirectory(destination.path),
      );
      // Чтение копии объявляется, даже если в ней мало файлов.
      expect(seen.contains((false, 0)), isTrue);
      // Пробный файл проверки регистра за собой не остаётся.
      expect(destination.listSync().map((e) => p.basename(e.path)), [
        'old.txt',
      ]);
    },
  );

  test('a failure says which of the two folders could not be read', () async {
    final (source, destination) = await _pair('pair_fail');
    final missing = p.join(source.path, 'nope');

    await expectLater(
      scanFoldersInBackground(source: missing, destination: destination.path),
      throwsA(
        isA<FolderScanException>().having(
          (error) => error.inSource,
          'inSource',
          isTrue,
        ),
      ),
    );
    await expectLater(
      scanFoldersInBackground(source: source.path, destination: missing),
      throwsA(
        isA<FolderScanException>().having(
          (error) => error.inSource,
          'inSource',
          isFalse,
        ),
      ),
    );
  });

  test('an unreadable source stops the run with accessDenied', () async {
    final (source, destination) = await _pair('engine_fail');
    final missing = p.join(source.path, 'nope');

    await expectLater(
      _run(
        source: missing,
        destination: destination.path,
        mode: SyncMode.mirror,
      ),
      throwsA(
        isA<AppFailure>().having(
          (failure) => failure.code,
          'code',
          AppFailureCode.accessDenied,
        ),
      ),
    );
  });

  test('cancelling while the folder is read ends as cancelled', () async {
    final (source, destination) = await _pair('cancel_reading');
    for (var i = 0; i < 300; i++) {
      File(p.join(source.path, 'f$i.txt')).writeAsStringSync('x');
    }
    final token = CancellationToken();
    final events = <SyncProgress>[];

    await SyncEngine(_quietLog()).run(
      jobs: [
        SyncRequest(
          sourcePath: source.path,
          destinationPath: destination.path,
          mode: SyncMode.mirror,
          scope: CopyScope.folder,
        ),
      ],
      cancellation: token..cancel(),
      onProgress: events.add,
    );

    expect(events.last.phase, SyncPhase.cancelled);
    expect(destination.listSync(recursive: true).whereType<File>(), isEmpty);
  });
});

Future<(Directory, Directory)> _pair(String name) async {
  final source = await Directory.systemTemp.createTemp('copi_${name}_src_');
  final destination = await Directory.systemTemp.createTemp(
    'copi_${name}_dst_',
  );
  addTearDown(() async {
    for (final directory in [source, destination]) {
      if (directory.existsSync()) {
        await directory.delete(recursive: true);
      }
    }
  });
  return (source, destination);
}

/// Всё внутри папки: «имя/» для папок, ссылка как имя. Для сравнения.
List<String> _listing(String root) {
  final entries = Directory(root).listSync(recursive: true, followLinks: false);
  return [
    for (final entity in entries)
      p.relative(entity.path, from: root) + (entity is Directory ? '/' : ''),
  ]..sort();
}

String _linkTarget(String path) {
  expect(
    FileSystemEntity.typeSync(path, followLinks: false),
    FileSystemEntityType.link,
  );
  return Link(path).targetSync();
}

Future<void> _run({
  required String source,
  required String destination,
  required SyncMode mode,
  CopyScope scope = CopyScope.folder,
  ConflictResolver? onConflict,
  DeletionConfirmer? onConfirmDeletion,
  void Function(SyncProgress progress)? onProgress,
}) => SyncEngine(_quietLog()).run(
  jobs: [
    SyncRequest(
      sourcePath: source,
      destinationPath: destination,
      mode: mode,
      scope: scope,
    ),
  ],
  cancellation: CancellationToken(),
  onProgress: onProgress ?? (_) {},
  onConflict: onConflict,
  onConfirmDeletion: onConfirmDeletion,
);

AppLog _quietLog() =>
    AppLog(Talker(settings: TalkerSettings(useConsoleLogs: false)));
