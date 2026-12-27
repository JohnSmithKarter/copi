import 'dart:io';

import 'package:copi/core/logging/app_log.dart';
import 'package:copi/core/logging/file_log_observer.dart';
import 'package:copi/core/logging/log_file.dart';
import 'package:copi/core/logging/log_redactor.dart';
import 'package:copi/core/domain/copy_scope.dart';
import 'package:copi/core/domain/sync_mode.dart';
import 'package:copi/features/sync/data/sync_engine.dart';
import 'package:copi/features/sync/domain/sync_request.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:talker/talker.dart';

Talker _quiet({TalkerObserver? observer}) =>
    Talker(observer: observer, settings: TalkerSettings(useConsoleLogs: false));

class _Keyed extends TalkerLog {
  _Keyed(super.message, this._key);

  final String _key;

  @override
  String get key => _key;
}

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('copi_logs_');
    addTearDown(() => directory.delete(recursive: true));
  });

  group('LogFile', () {
    test('creates a file per run and keeps only the latest few', () {
      for (var minute = 0; minute < 7; minute++) {
        LogFile.open(
          directory,
          now: DateTime(2026, 12, 1, 10, minute),
          keep: 3,
        )?.close();
      }

      final names =
          directory.listSync().map((entity) => p.basename(entity.path)).toList()
            ..sort();
      expect(names, [
        'copi-20261201-100400.log',
        'copi-20261201-100500.log',
        'copi-20261201-100600.log',
      ]);
    });

    test('writes what it is given and ignores unrelated files', () {
      File(p.join(directory.path, 'notes.txt')).writeAsStringSync('mine');
      final log = LogFile.open(directory, keep: 1);
      expect(log, isNotNull);
      log!
        ..write('first\n')
        ..write('second\n')
        ..close();

      expect(log.file.readAsStringSync(), 'first\nsecond\n');
      expect(File(p.join(directory.path, 'notes.txt')).existsSync(), isTrue);
    });

    test('an unusable folder gives no file instead of a crash', () {
      final blocker = File(p.join(directory.path, 'blocker'))
        ..writeAsStringSync('file');

      expect(LogFile.open(Directory(p.join(blocker.path, 'logs'))), isNull);
    });
  });

  group('redactPaths', () {
    test('hides the user and the disk but keeps the rest', () {
      expect(
        redactPaths('Could not read /Users/ivan/Documents/a.txt'),
        'Could not read /Users/<user>/Documents/a.txt',
      );
      expect(
        redactPaths('Folder selected: /Volumes/My Backup Disk/Photos'),
        'Folder selected: /Volumes/<disk>/Photos',
      );
      expect(redactPaths('Open home'), 'Open home');
    });
  });

  group('the file observer', () {
    test('writes every kind of record and redacts when asked', () {
      final log = LogFile.open(directory)!;
      var hide = true;
      final talker =
          _quiet(observer: FileLogObserver(log, hidePaths: () => hide))
            ..info('Opened /Users/ivan/Secret')
            ..warning('careful')
            ..error('boom', Exception('at /Volumes/Private SSD/x'));
      hide = false;
      talker.info('Opened /Users/ivan/Secret');
      log.close();

      final text = log.file.readAsStringSync();
      expect(text, contains('Opened /Users/<user>/Secret'));
      expect(text, contains('careful'));
      expect(text, contains('boom'));
      expect(text, contains('/Volumes/<disk>/x'));
      expect(text, isNot(contains('Private SSD')));
      // Последняя запись сделана с выключенным скрытием.
      expect(text.trim().split('\n').last, contains('/Users/ivan/Secret'));
    });
  });

  group('the file observer skips only provider chatter', () {
    test('lifecycle records stay out, app records and failures go in', () {
      final log = LogFile.open(directory)!;
      final talker =
          _quiet(observer: FileLogObserver(log, hidePaths: () => false))
            ..logCustom(_Keyed('provider initialized', TalkerKey.riverpodAdd))
            ..logCustom(_Keyed('provider updated', TalkerKey.riverpodUpdate))
            ..logCustom(_Keyed('provider disposed', TalkerKey.riverpodDispose))
            ..logCustom(_Keyed('provider failed', TalkerKey.riverpodFail))
            ..info('Sync finished');
      expect(talker.history.length, 5); // экран логов видит всё
      log.close();

      final text = log.file.readAsStringSync();
      expect(text, isNot(contains('initialized')));
      expect(text, isNot(contains('updated')));
      expect(text, isNot(contains('disposed')));
      expect(text, contains('provider failed'));
      expect(text, contains('Sync finished'));
    });
  });

  group('a run in the file keeps the story, not every copied file', () {
    test(
      'plan, replace, delete and summary stay, plain copies do not',
      () async {
        final source = await Directory.systemTemp.createTemp('copi_story_src_');
        final destination = await Directory.systemTemp.createTemp(
          'copi_story_dst_',
        );
        addTearDown(() async {
          await source.delete(recursive: true);
          await destination.delete(recursive: true);
        });
        File(p.join(source.path, 'fresh.txt')).writeAsStringSync('fresh');
        File(p.join(source.path, 'changed.txt')).writeAsStringSync('new');
        Directory(p.join(source.path, 'sub')).createSync();
        File(p.join(source.path, 'sub', 'inner.txt')).writeAsStringSync('in');
        final placed = Directory(
          p.join(destination.path, p.basename(source.path)),
        )..createSync();
        File(p.join(placed.path, 'changed.txt'))
          ..writeAsStringSync('old')
          ..setLastModifiedSync(DateTime.utc(2020));
        File(p.join(placed.path, 'extra.txt')).writeAsStringSync('extra');

        final log = LogFile.open(directory)!;
        final talker = _quiet(
          observer: FileLogObserver(log, hidePaths: () => false),
        );
        await SyncEngine(AppLog(talker)).run(
          jobs: [
            SyncRequest(
              sourcePath: source.path,
              destinationPath: destination.path,
              mode: SyncMode.mirror,
              scope: CopyScope.folder,
            ),
          ],
          cancellation: CancellationToken(),
          onProgress: (_) {},
        );
        log.close();

        final text = log.file.readAsStringSync();
        expect(text, contains('Plan '));
        expect(text, contains('replace changed.txt'));
        expect(text, contains('deleteFile extra.txt'));
        expect(text, contains('Sync finished'));
        expect(text, isNot(contains('copy fresh.txt')));
        expect(text, isNot(contains('copy sub/inner.txt')));
        expect(text, isNot(contains('folder sub')));
        // Экран логов по-прежнему видит каждую строку.
        final screen = talker.history
            .map((entry) => entry.generateTextMessage())
            .join('\n');
        expect(screen, contains('copy fresh.txt'));
        expect(screen, contains('folder sub'));
      },
    );
  });

  group('AppLog paths', () {
    test('keeps full paths until hiding is on', () {
      var hide = false;
      final log = AppLog(_quiet(), hidePaths: () => hide);

      expect(log.path('/Users/ivan/Docs/a.txt'), '/Users/ivan/Docs/a.txt');
      hide = true;
      expect(log.path('/Users/ivan/Docs/a.txt'), 'a.txt');
    });

    test('a system file error loses its path in the log when hidden', () {
      final talker = _quiet();
      AppLog(talker, hidePaths: () => true).error(
        'Could not copy',
        error: const FileSystemException(
          'Cannot open file',
          '/Users/ivan/Docs/a.txt',
        ),
      );

      final text = talker.history
          .map((entry) => entry.generateTextMessage())
          .join('\n');
      expect(text, contains('a.txt'));
      expect(text, isNot(contains('/Users/ivan')));
    });
  });

  group('the engine tells what it is going to do and what it did', () {
    Future<(Talker, Directory, Directory)> run({
      required bool hidePaths,
      SyncMode mode = SyncMode.mirror,
    }) async {
      final source = await Directory.systemTemp.createTemp('copi_log_src_');
      final destination = await Directory.systemTemp.createTemp(
        'copi_log_dst_',
      );
      addTearDown(() async {
        await source.delete(recursive: true);
        await destination.delete(recursive: true);
      });
      await Directory(p.join(source.path, 'photos')).create();
      await File(p.join(source.path, 'photos', 'cat.jpg'))
          .writeAsString('meow');
      await File(p.join(source.path, 'note.txt')).writeAsString('note');
      final placed = Directory(
        p.join(destination.path, p.basename(source.path)),
      );
      await Directory(placed.path).create();
      await File(p.join(placed.path, 'old.txt')).writeAsString('old');
      final talker = _quiet();
      await SyncEngine(AppLog(talker, hidePaths: () => hidePaths)).run(
        jobs: [
          SyncRequest(
            sourcePath: source.path,
            destinationPath: destination.path,
            mode: mode,
            scope: CopyScope.folder,
          ),
        ],
        cancellation: CancellationToken(),
        onProgress: (_) {},
      );
      return (talker, source, destination);
    }

    String all(Talker talker) =>
        talker.history.map((entry) => entry.generateTextMessage()).join('\n');

    test('a plan line and a summary line frame every run', () async {
      final (talker, _, _) = await run(hidePaths: false);

      final text = all(talker);
      expect(
        text,
        contains(
          'copy 2 (8 bytes), rename 0, new folders 1, '
          'remove files 1, remove folders 0',
        ),
      );
      expect(text, contains('(mirror, folder)'));
      expect(
        text,
        matches(
          RegExp(
            r'Sync finished in \d+\.\d s: copied 2 file\(s\) '
            r'\(8 bytes\), skipped 0, removed 1',
          ),
        ),
      );
    });

    test('with paths hidden only names reach the journal', () async {
      final (talker, source, destination) = await run(hidePaths: true);

      final text = all(talker);
      expect(text, isNot(contains(source.path)));
      expect(text, isNot(contains(destination.path)));
      expect(text, contains('cat.jpg'));
      expect(text, contains('Plan ${p.basename(source.path)} -> '));
    });
  });
}
