import 'dart:io';

import 'package:copi/features/sync/data/file_hasher.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  const hasher = NativeFileHasher();
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('copi_hash_');
    addTearDown(() => directory.delete(recursive: true));
  });

  Future<String> shasum(String path) async {
    final result = await Process.run('shasum', ['-a', '256', path]);
    return (result.stdout as String).split(' ').first;
  }

  test('known vectors', () async {
    final abc = File(p.join(directory.path, 'abc'))..writeAsStringSync('abc');
    final empty = File(p.join(directory.path, 'empty'))..writeAsStringSync('');

    expect(
      await hasher.hash(abc.path),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
    expect(
      await hasher.hash(empty.path),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
  });

  test('a file bigger than one read block and the inline limit', () async {
    final big = File(p.join(directory.path, 'big.bin'));
    final bytes = List<int>.generate(
      NativeFileHasher.inlineLimit + 1234567,
      (i) => (i * 31 + i ~/ 7) & 0xff,
    );
    big.writeAsBytesSync(bytes);

    expect(await hasher.hash(big.path), await shasum(big.path));
  });

  test('uncached reading gives the same answer', () async {
    final file = File(p.join(directory.path, 'a.txt'))
      ..writeAsStringSync('some content' * 1000);

    expect(
      await hasher.hash(file.path, uncached: true),
      await hasher.hash(file.path),
    );
    expect(
      await hasher.hash(file.path, uncached: true),
      await shasum(file.path),
    );
  });

  test('one changed byte changes the hash', () async {
    final a = File(p.join(directory.path, 'a'))..writeAsBytesSync([1, 2, 3]);
    final b = File(p.join(directory.path, 'b'))..writeAsBytesSync([1, 2, 4]);

    expect(await hasher.hash(a.path), isNot(await hasher.hash(b.path)));
  });

  test('a missing file is an error, not an empty hash', () async {
    await expectLater(
      hasher.hash(p.join(directory.path, 'nope')),
      throwsA(isA<FileSystemException>()),
    );
  });
}
