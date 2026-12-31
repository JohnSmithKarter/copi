import 'dart:io';
import 'dart:math';

import 'package:copi/core/domain/copy_scope.dart';
import 'package:copi/core/domain/sync_mode.dart';
import 'package:copi/core/logging/app_log.dart';
import 'package:copi/features/sync/data/folder_compare.dart';
import 'package:copi/features/sync/data/sync_engine.dart';
import 'package:copi/features/sync/domain/conflict_decision.dart';
import 'package:copi/features/sync/domain/sync_request.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:talker/talker.dart';

/// Сквозная проверка на настоящем диске: копия во всех режимах и областях,
/// затем изменения в источнике, повторный запуск и сравнение. Главный вопрос:
/// после запуска «Сравнить» не показывает различий там, где копия должна
/// совпасть с источником.
void main() {
  for (final mode in SyncMode.values) {
    for (final scope in CopyScope.values) {
      group('${mode.name} / ${scope.name}', () {
        _scenario(mode, scope);
      });
    }
  }
}

void _scenario(SyncMode mode, CopyScope scope) {
  late Directory source;
  late Directory disk;

  setUp(() async {
    source = await Directory.systemTemp.createTemp('copi_matrix_src_');
    disk = await Directory.systemTemp.createTemp('copi_matrix_disk_');
    await _seed(source);
  });
  tearDown(() async {
    await source.delete(recursive: true);
    await disk.delete(recursive: true);
  });

  String copyRoot() => scope == CopyScope.folder
      ? p.join(disk.path, p.basename(source.path))
      : disk.path;

  Future<void> run({bool deep = false}) => SyncEngine(_quietLog()).run(
    jobs: [
      SyncRequest(
        sourcePath: source.path,
        destinationPath: disk.path,
        mode: mode,
        scope: scope,
        deepCheck: deep,
      ),
    ],
    cancellation: CancellationToken(),
    onProgress: (_) {},
    onConflict: (_) async => const ConflictDecision(
      action: ConflictAction.replace,
      applyToAll: true,
    ),
    onConfirmDeletion: (_) async => true,
  );

  List<String> compare() => FolderCompare(_quietLog())
      .compare([
        SyncRequest(
          sourcePath: source.path,
          destinationPath: disk.path,
          mode: mode,
          scope: scope,
        ),
      ])
      .single
      .map((item) => '${item.kind.name}:${item.relativePath}')
      .toList();

  test('first copy matches the source and the comparison is empty', () async {
    await run();
    expect(_snapshot(Directory(copyRoot())), _snapshot(source));
    expect(compare(), isEmpty);
  });

  test('a second run without changes changes nothing', () async {
    await run();
    final before = _snapshot(Directory(copyRoot()));
    await run();
    expect(_snapshot(Directory(copyRoot())), before);
    expect(compare(), isEmpty);
  });

  test('changes in the source are shown, then copied', () async {
    await run();
    final stamp = DateTime.now().add(const Duration(hours: 1));
    await File('${source.path}/new.txt').writeAsString('new');
    await File('${source.path}/a.txt').writeAsString('ALPHA'); // тот же размер
    await File('${source.path}/a.txt').setLastModified(stamp);
    await File('${source.path}/sub/b.txt').writeAsString('longer bravo');
    await File('${source.path}/sub/b.txt').setLastModified(stamp);
    await File('${source.path}/sub/deep/c.bin').delete();
    await Directory('${source.path}/sub/deep').delete();
    await Directory('${source.path}/fresh_empty').create();

    final before = compare();
    expect(before, contains('added:new.txt'));
    expect(before, contains('changed:a.txt'));
    expect(before, contains('changed:sub/b.txt'));
    expect(before, contains('removed:sub/deep/c.bin'));

    await run();
    expect(File('${copyRoot()}/new.txt').readAsStringSync(), 'new');
    expect(File('${copyRoot()}/a.txt').readAsStringSync(), 'ALPHA');
    expect(File('${copyRoot()}/sub/b.txt').readAsStringSync(), 'longer bravo');
    expect(Directory('${copyRoot()}/fresh_empty').existsSync(), isTrue);

    final after = compare();
    if (mode == SyncMode.mirror) {
      expect(after, isEmpty);
      expect(_snapshot(Directory(copyRoot())), _snapshot(source));
    } else {
      // Новое и изменённое ничего не удаляет: остаётся только удалённое.
      expect(after.every((line) => line.startsWith('removed:')), isTrue);
      expect(after, contains('removed:sub/deep/c.bin'));
      expect(File('${copyRoot()}/sub/deep/c.bin').existsSync(), isTrue);
    }
  });

  test(
    'the hash check finds a silent edit that compare already shows',
    () async {
      await run();
      final hidden = File('${source.path}/.hidden');
      final stamp = hidden.lastModifiedSync();
      await hidden.writeAsString('x'); // тот же размер
      await hidden.setLastModified(stamp); // и та же дата

      // «Сравнить» читает байты и видит правку.
      expect(compare(), contains('changed:.hidden'));

      // Обычный запуск по размеру и дате её не замечает.
      await run();
      expect(File('${copyRoot()}/.hidden').readAsStringSync(), 'h');

      // С включённой сверкой по хешу правка попадает в копию.
      await run(deep: true);
      expect(File('${copyRoot()}/.hidden').readAsStringSync(), 'x');
      expect(compare(), isEmpty);
    },
  );

  test('renames by letter case or unicode form leave no duplicates', () async {
    await run();
    File('${source.path}/Docs.txt').renameSync('${source.path}/docs.txt');
    // «й» одной буквой становится «и» с краткой.
    File('${source.path}/\u0439.txt')
        .renameSync('${source.path}/\u0438\u0306.txt');

    await run();

    final names = Directory(copyRoot())
        .listSync()
        .map((e) => p.basename(e.path))
        .toList();
    expect(names.where((n) => n.toLowerCase() == 'docs.txt'), hasLength(1));
    expect(names.where((n) => n.endsWith('.txt')), hasLength(3));
    if (mode == SyncMode.mirror) {
      expect(names, contains('docs.txt'));
      expect(names, contains('\u0438\u0306.txt'));
      expect(compare(), isEmpty);
    } else {
      expect(compare().where((line) => !line.startsWith('removed:')), isEmpty);
    }
  });

  test('a link that was retargeted is updated', () async {
    await run();
    final link = Link('${source.path}/link');
    link.deleteSync();
    link.createSync('sub/b.txt');
    expect(compare(), contains('changed:link'));
    await run();
    expect(Link('${copyRoot()}/link').targetSync(), 'sub/b.txt');
    expect(compare(), isEmpty);
  });

  test('a file replaced by a folder and back is handled', () async {
    await run();
    await File('${source.path}/a.txt').delete();
    await Directory('${source.path}/a.txt').create();
    await File('${source.path}/a.txt/inner.txt').writeAsString('inner');
    await run();
    expect(File('${copyRoot()}/a.txt/inner.txt').readAsStringSync(), 'inner');
    expect(compare().where((line) => !line.startsWith('removed:')), isEmpty);
  });

  test('a copy made in the other scope is not mistaken for this one', () async {
    // Копия «только содержимое» лежит прямо на диске. Сравнение «папки»
    // смотрит в подпапку и честно говорит, что её ещё нет.
    await SyncEngine(_quietLog()).run(
      jobs: [
        SyncRequest(
          sourcePath: source.path,
          destinationPath: disk.path,
          mode: SyncMode.additive,
          scope: CopyScope.contents,
        ),
      ],
      cancellation: CancellationToken(),
      onProgress: (_) {},
    );
    final result = FolderCompare(_quietLog()).compareDetailed([
      SyncRequest(
        sourcePath: source.path,
        destinationPath: disk.path,
        mode: mode,
        scope: CopyScope.folder,
      ),
    ]).single;
    expect(result.destinationExists, isFalse);
    expect(
      result.differences.every((item) => item.kind.name == 'added'),
      isTrue,
    );
  });
}

Future<void> _seed(Directory root) async {
  await File('${root.path}/a.txt').writeAsString('alpha');
  await Directory('${root.path}/sub/deep').create(recursive: true);
  await File('${root.path}/sub/b.txt').writeAsString('bravo');
  final random = Random(7);
  await File('${root.path}/sub/deep/c.bin')
      .writeAsBytes(List<int>.generate(300 * 1024, (_) => random.nextInt(256)));
  await Directory('${root.path}/empty').create();
  await File('${root.path}/.hidden').writeAsString('h');
  await File('${root.path}/\u0439.txt').writeAsString('unicode');
  await File('${root.path}/Docs.txt').writeAsString('docs');
  await Link('${root.path}/link').create('a.txt');
}

/// Относительный путь → содержимое, «dir» или «link -> цель».
Map<String, String> _snapshot(Directory root) {
  final result = <String, String>{};
  for (final entity in root.listSync(recursive: true, followLinks: false)) {
    final relative = p.relative(entity.path, from: root.path);
    if (entity is Link) {
      result[relative] = 'link -> ${entity.targetSync()}';
    } else if (entity is Directory) {
      result[relative] = 'dir';
    } else if (entity is File) {
      result[relative] = entity.readAsBytesSync().join(',');
    }
  }
  return result;
}

AppLog _quietLog() =>
    AppLog(Talker(settings: TalkerSettings(useConsoleLogs: false)));
