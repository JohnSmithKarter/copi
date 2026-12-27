import 'package:copi/features/access/domain/external_volume.dart';
import 'package:copi/features/access/domain/volume_access.dart';
import 'package:copi/features/access/domain/volume_identity.dart';
import 'package:flutter_test/flutter_test.dart';

VolumeCandidate _volume(String path, {String? uuid}) => VolumeCandidate(
  name: path.split('/').last,
  path: path,
  internalDisk: false,
  ejectable: true,
  removable: true,
  uuid: uuid,
);

void main() {
  group('storage key', () {
    test('is the volume id, so a rename or remount does not change it', () {
      expect(
        volumeStorageKey(_volume('/Volumes/HP P600', uuid: 'AAA')),
        volumeStorageKey(_volume('/Volumes/HP P600 1', uuid: 'AAA')),
      );
      expect(
        volumeStorageKey(_volume('/Volumes/HP P600', uuid: 'AAA')),
        'uuid:AAA',
      );
    });

    test('falls back to the mount path when the volume has no id', () {
      expect(volumeStorageKey(_volume('/Volumes/Old')), '/Volumes/Old');
      expect(
        volumeStorageKey(_volume('/Volumes/Old', uuid: '')),
        '/Volumes/Old',
      );
    });

    test('the id comes through the platform channel payload', () {
      final volumes = decodeMountedVolumes([
        {'name': 'A', 'path': '/Volumes/A', 'uuid': 'U-1'},
        {'name': 'B', 'path': '/Volumes/B', 'uuid': ''},
        {'name': 'C', 'path': '/Volumes/C'},
      ]);

      expect(volumes.map((volume) => volume.uuid), ['U-1', null, null]);
    });
  });

  group('volumeContaining', () {
    test('picks the volume by whole path segments', () {
      final first = _volume('/Volumes/HP P600', uuid: '1');
      final second = _volume('/Volumes/HP P600 1', uuid: '2');

      expect(
        volumeContaining('/Volumes/HP P600 1/backup', [first, second]),
        second,
      );
      expect(volumeContaining('/Volumes/HP P600', [first, second]), first);
      expect(volumeContaining('/Users/me/docs', [first, second]), isNull);
    });
  });

  group('migration of old path-keyed permissions', () {
    final exfat = _volume('/Volumes/HP P600', uuid: 'EXFAT');
    final disc = _volume('/Volumes/HP P600 1', uuid: 'DISC');

    test(
      'names swapped: the bookmark goes to the disk it really points to',
      () async {
        // Раньше exFAT назывался «HP P600 1», и доступ записали под этим путём.
        // Теперь так называется образ диска, а закладка указывает на exFAT.
        final migrated = await migrateVolumeBookmarks(
          stored: {'/Volumes/HP P600 1': 'bookmark-exfat'},
          mounted: [exfat, disc],
          resolve: (bookmark) async => '/Volumes/HP P600',
        );

        expect(migrated, {'uuid:EXFAT': 'bookmark-exfat'});
      },
    );

    test(
      'a stale bookmark that cannot be opened stays until its disk is back',
      () async {
        final migrated = await migrateVolumeBookmarks(
          stored: {'/Volumes/HP P600': 'dead'},
          mounted: [exfat, disc],
          resolve: (bookmark) async => null,
        );

        expect(migrated, {'/Volumes/HP P600': 'dead'});
      },
    );

    test('a bookmark to a disk that is not plugged in is left alone', () async {
      final migrated = await migrateVolumeBookmarks(
        stored: {'/Volumes/Gone': 'b'},
        mounted: [exfat],
        resolve: (bookmark) async => '/Volumes/Gone/Backups',
      );

      expect(migrated, {'/Volumes/Gone': 'b'});
    });

    test('an entry already kept by id wins over an old duplicate', () async {
      final migrated = await migrateVolumeBookmarks(
        stored: {'uuid:EXFAT': 'new', '/Volumes/HP P600': 'old'},
        mounted: [exfat, disc],
        resolve: (bookmark) async => '/Volumes/HP P600/folder',
      );

      expect(migrated, {'uuid:EXFAT': 'new'});
    });

    test('nothing to migrate means nothing is opened', () async {
      var opened = 0;
      final migrated = await migrateVolumeBookmarks(
        stored: {'uuid:EXFAT': 'b'},
        mounted: [exfat],
        resolve: (bookmark) async {
          opened++;
          return null;
        },
      );

      expect(migrated, {'uuid:EXFAT': 'b'});
      expect(opened, 0);
    });

    test(
      'a volume without id keeps a path key, moved to its new path',
      () async {
        final plain = _volume('/Volumes/Plain');
        final migrated = await migrateVolumeBookmarks(
          stored: {'/Volumes/Plain Old': 'b'},
          mounted: [plain],
          resolve: (bookmark) async => '/Volumes/Plain/x',
        );

        expect(migrated, {'/Volumes/Plain': 'b'});
      },
    );
  });
}
