import 'package:copi/core/domain/copy_scope.dart';
import 'package:copi/core/domain/sync_mode.dart';
import 'package:copi/features/presets/data/preferences_preset_repository.dart';
import 'package:copi/features/presets/domain/preset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('presets round-trip through json', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final repository = PreferencesPresetRepository(preferences);
    const preset = Preset(
      id: '1',
      name: 'Monthly',
      deepCheck: true,
      pairs: [
        PresetPair(
          id: 'pair',
          sourceBookmark: 'source-bookmark',
          destinationBookmark: 'dest-bookmark',
          sourceLabel: '/docs',
          destinationLabel: '/backup',
          mode: SyncMode.mirror,
          scope: CopyScope.contents,
        ),
      ],
    );

    await repository.save(preset);
    final loaded = repository.load();

    expect(loaded, hasLength(1));
    expect(loaded.single.name, 'Monthly');
    expect(loaded.single.deepCheck, isTrue);
    expect(loaded.single.pairs.single.mode, SyncMode.mirror);
    expect(loaded.single.pairs.single.scope, CopyScope.contents);
    expect(loaded.single.pairs.single.sourceBookmark, 'source-bookmark');

    await repository.delete('1');
    expect(repository.load(), isEmpty);
  });

  test('presets saved before the placement choice copy the folder', () {
    final loaded = decodePresets(
      '[{"id":"1","name":"Old","pairs":[{"id":"p","sourceBookmark":"s",'
      '"destinationBookmark":"d","sourceLabel":"/a","destinationLabel":"/b",'
      '"mode":"additive"}]}]',
    );

    expect(loaded.single.pairs.single.scope, CopyScope.folder);
    expect(loaded.single.pairs.single.mode, SyncMode.additive);
    expect(loaded.single.deepCheck, isFalse);
  });
}
