import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:copi/core/app.dart';
import 'package:copi/core/domain/copy_scope.dart';
import 'package:copi/core/domain/sync_mode.dart';
import 'package:copi/core/l10n/locale_resolution.dart';
import 'package:copi/core/logging/talker_provider.dart';
import 'package:copi/core/navigation/app_routes.dart';
import 'package:copi/core/presentation/apple_icon.dart';
import 'package:copi/core/presentation/launch_screen.dart';
import 'package:copi/core/presentation/macos_button.dart';
import 'package:copi/core/presentation/macos_switch.dart';
import 'package:copi/core/storage/shared_preferences_provider.dart';
import 'package:copi/core/theme/accent_color.dart';
import 'package:copi/core/theme/accent_provider.dart';
import 'package:copi/features/home/presentation/hidden_files_provider.dart';
import 'package:copi/features/presets/data/preferences_preset_repository.dart';
import 'package:copi/features/presets/domain/preset.dart';
import 'package:copi/features/presets/presentation/preset_providers.dart';
import 'package:copi/features/sync/domain/conflict_decision.dart';
import 'package:copi/features/sync/domain/deletion_notice.dart';
import 'package:copi/features/sync/domain/sync_progress.dart';
import 'package:copi/features/access/domain/bookmark_gateway.dart';
import 'package:copi/features/access/domain/external_volume.dart';
import 'package:copi/features/access/presentation/folder_access_provider.dart';
import 'package:copi/features/access/presentation/volume_access_provider.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

Finder _appleIcon(String symbol) => find.byWidgetPredicate(
  (widget) => widget is AppleIcon && widget.symbol == symbol,
);

/// Переключатель в той же строке, что и подпись.
Finder _switchNextTo(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Row)).first,
  matching: find.byType(MacosSwitch),
);

Finder _macosButton(Finder child) =>
    find.ancestor(of: child, matching: find.byType(MacosButton));

bool _radioSelected(WidgetTester tester, String label) {
  final containers = tester.widgetList<AnimatedContainer>(
    find.descendant(
      of: find.ancestor(
        of: find.text(label),
        matching: find.byType(CupertinoButton),
      ),
      matching: find.byType(AnimatedContainer),
    ),
  );
  return containers.any((container) => container.constraints?.maxWidth == 6);
}

Future<void> _pumpApp(
  WidgetTester tester, {
  bool settle = true,
  Map<String, Object> stored = const {},
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({localeStorageKey: 'en', ...stored});
  PackageInfo.setMockInitialValues(
    appName: 'copi',
    packageName: 'copi',
    version: '1.0.0',
    buildNumber: '1',
    buildSignature: 'test',
  );
  final preferences = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        ...overrides,
      ],
      child: const CopiApp(),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

const _monthlyPreset = '''
[{"id":"1","name":"Monthly","pairs":[{"id":"a","sourceBookmark":"s1","destinationBookmark":"d1","sourceLabel":"/Downloads","destinationLabel":"/Volumes/HP","mode":"mirror"}]}]
''';

/// Контроллер, который не копирует, а показывает заданные снимки прогресса.
/// До запуска в нём лежит итог «прошлого запуска».
class _ScriptedSync extends SyncController {
  _ScriptedSync({required this.previous, required this.running});

  final SyncProgress previous;
  final SyncProgress running;

  @override
  SyncProgress? build() => previous;

  @override
  Future<void> start(
    Preset preset, {
    ConflictResolver? onConflict,
    DeletionConfirmer? onConfirmDeletion,
  }) async {
    state = running;
  }
}

SyncProgress _snapshot(
  SyncPhase phase, {
  SyncActivity? activity,
  int? count,
  String? message,
}) => SyncProgress(
  phase: phase,
  processedFiles: 0,
  totalFiles: 0,
  processedBytes: 0,
  totalBytes: 0,
  activity: activity,
  count: count,
  message: message,
);

/// Закладка в тестах равна самому пути.
class _PathGateway implements BookmarkGateway {
  @override
  Future<String> startAccess(String bookmark, {bool quiet = false}) async =>
      bookmark;

  @override
  Future<void> stopAccess(String bookmark) async {}

  @override
  Future<PickedFolder?> pickFolder({String? directory}) async => null;

  @override
  Future<String> bookmarkForPath(String path) async => path;

  @override
  Future<List<VolumeCandidate>> mountedVolumes() async => const [];
}

void main() {
  testWidgets('home shows presets, settings, and standard folders', (
    tester,
  ) async {
    await _pumpApp(tester);

    expect(find.text('Copies'), findsOneWidget);
    expect(_appleIcon('gearshape'), findsOneWidget);
    expect(_appleIcon('info.circle'), findsOneWidget);
    expect(
      tester.getSize(_macosButton(find.text('Copies'))).height,
      tester.getSize(_macosButton(_appleIcon('gearshape'))).height,
    );
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Desktop'), findsOneWidget);
    expect(find.text('Documents'), findsOneWidget);
    expect(find.text('Downloads'), findsOneWidget);
  });

  testWidgets('launch mark plays, then leaves the home', (tester) async {
    await _pumpApp(tester, settle: false);

    expect(find.byKey(LaunchScreen.markKey), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(LaunchScreen.markKey), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.byKey(LaunchScreen.markKey), findsNothing);
    expect(find.text('Copies'), findsOneWidget);
  });

  testWidgets('reduce motion skips the launch mark', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await _pumpApp(tester, settle: false);

    expect(find.byKey(LaunchScreen.markKey), findsNothing);
    expect(find.text('Copies'), findsOneWidget);
  });

  testWidgets('the app is dark', (tester) async {
    await _pumpApp(tester);

    final theme = tester.widget<CupertinoApp>(find.byType(CupertinoApp)).theme;
    expect(theme?.brightness, Brightness.dark);
    expect(theme?.textTheme.textStyle.fontFamily, '.AppleSystemUIFont');
  });

  testWidgets('accent choice is stored', (tester) async {
    await _pumpApp(tester);
    await tester.tap(_appleIcon('gearshape'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey(AppAccent.green)));
    await tester.pump();

    final theme = tester.widget<CupertinoApp>(find.byType(CupertinoApp)).theme;
    expect(theme?.primaryColor, AppAccent.green.color);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(accentStorageKey), AppAccent.green.name);
  });

  testWidgets('settings fades in without sliding home aside', (tester) async {
    await _pumpApp(tester);
    final copies = find.text('Copies');
    final homeX = tester.getCenter(copies).dx;

    await tester.tap(_appleIcon('gearshape'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(find.text('Settings'), findsOneWidget);
    expect(tester.getCenter(find.text('Settings')).dx, closeTo(width / 2, 24));
    expect(tester.getCenter(copies).dx, closeTo(homeX, 1));
  });

  testWidgets('new copy screen shows both folders and the save card', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.text('Copies'));
    await tester.pumpAndSettle();

    expect(find.text('New copy'), findsOneWidget);
    expect(find.text('From'), findsOneWidget);
    expect(find.text('To'), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);

    await tester.tap(_appleIcon('info.circle'));
    await tester.pumpAndSettle();

    expect(find.text('How to use'), findsOneWidget);
    expect(find.text('What to copy'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('remembers the current pair'),
      200,
    );
    expect(find.textContaining('remembers the current pair'), findsOneWidget);
  });

  testWidgets('changing the mode and placement of a saved copy sticks', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      stored: {
        presetsStorageKey: '''
[{"id":"1","name":"Monthly","pairs":[{"id":"a","sourceBookmark":"s1","destinationBookmark":"d1","sourceLabel":"/Downloads","destinationLabel":"/Volumes/HP","mode":"mirror"},{"id":"b","sourceBookmark":"s2","destinationBookmark":"d2","sourceLabel":"/projects","destinationLabel":"/Volumes/HP","mode":"mirror"}]}]
''',
      },
    );
    await tester.tap(find.text('Copies'));
    await tester.pumpAndSettle();
    expect(find.text('Compare'), findsOneWidget);
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    expect(_radioSelected(tester, 'Match source'), isTrue);
    expect(_radioSelected(tester, 'New and changed'), isFalse);
    expect(_radioSelected(tester, 'Copy the folder'), isTrue);

    await tester.tap(find.text('Copy only the contents'));
    await tester.tap(find.text('New and changed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    expect(_radioSelected(tester, 'New and changed'), isTrue);
    expect(_radioSelected(tester, 'Match source'), isFalse);
    expect(_radioSelected(tester, 'Copy only the contents'), isTrue);
    final preferences = await SharedPreferences.getInstance();
    final pairs = decodePresets(preferences.getString(presetsStorageKey))
        .single
        .pairs;
    expect(pairs.map((pair) => pair.mode), [
      SyncMode.additive,
      SyncMode.additive,
    ]);
    expect(pairs.map((pair) => pair.scope), [
      CopyScope.contents,
      CopyScope.contents,
    ]);
  });

  testWidgets('the deep check switch of a saved copy sticks', (tester) async {
    await _pumpApp(
      tester,
      stored: {
        presetsStorageKey: '''
[{"id":"1","name":"Monthly","pairs":[{"id":"a","sourceBookmark":"s1","destinationBookmark":"d1","sourceLabel":"/Downloads","destinationLabel":"/Volumes/HP","mode":"mirror"}]}]
''',
      },
    );
    await tester.tap(find.text('Copies'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();

    final toggle = _switchNextTo('Compare contents by hash');
    await tester.ensureVisible(toggle);
    expect(tester.widget<MacosSwitch>(toggle).value, isFalse);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final preferences = await SharedPreferences.getInstance();
    expect(
      decodePresets(preferences.getString(presetsStorageKey)).single.deepCheck,
      isTrue,
    );
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<MacosSwitch>(_switchNextTo('Compare contents by hash'))
          .value,
      isTrue,
    );
  });

  testWidgets('a failed copy offers the logs button', (tester) async {
    await _pumpApp(
      tester,
      stored: {presetsStorageKey: _monthlyPreset},
      overrides: [
        syncControllerProvider.overrideWith(
          () => _ScriptedSync(
            previous: _snapshot(SyncPhase.done),
            running: _snapshot(SyncPhase.error, message: 'fileFailed'),
          ),
        ),
      ],
    );

    unawaited(openSync(tester.element(find.text('Copies')), presetId: '1'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'A file could not be handled. What was already done stays on the disk.',
      ),
      findsOneWidget,
    );
    await tester.tap(_appleIcon('list.bullet.rectangle'));
    await tester.pumpAndSettle();

    expect(find.text('Logs'), findsWidgets);
  });

  testWidgets('the progress screen shows what is happening, not the last run', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      stored: {presetsStorageKey: _monthlyPreset},
      overrides: [
        syncControllerProvider.overrideWith(
          () => _ScriptedSync(
            previous: _snapshot(SyncPhase.done),
            running: _snapshot(
              SyncPhase.scanning,
              activity: SyncActivity.readingSource,
              count: 1234,
            ),
          ),
        ),
      ],
    );

    unawaited(openSync(tester.element(find.text('Copies')), presetId: '1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Reading the source'), findsOneWidget);
    expect(find.text('Found: 1234'), findsOneWidget);
    expect(find.text('Done'), findsNothing);
    expect(find.textContaining(' of '), findsNothing);
  });

  testWidgets('verifying a big file is announced on the progress screen', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      stored: {presetsStorageKey: _monthlyPreset},
      overrides: [
        syncControllerProvider.overrideWith(
          () => _ScriptedSync(
            previous: _snapshot(SyncPhase.done),
            running: const SyncProgress(
              phase: SyncPhase.copying,
              processedFiles: 3,
              totalFiles: 10,
              processedBytes: 100,
              totalBytes: 1000,
              currentFile: 'big.iso',
              activity: SyncActivity.verifying,
            ),
          ),
        ),
      ],
    );

    unawaited(openSync(tester.element(find.text('Copies')), presetId: '1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Verifying the copy'), findsOneWidget);
    expect(find.text('3 of 10'), findsOneWidget);
  });

  testWidgets('compare looks into the copy folder and says when none exists', (
    tester,
  ) async {
    final source = Directory.systemTemp.createTempSync('copi_ui_cmp_src_');
    final disk = Directory.systemTemp.createTempSync('copi_ui_cmp_disk_');
    addTearDown(() {
      source.deleteSync(recursive: true);
      disk.deleteSync(recursive: true);
    });
    // Канал событий дисков в тесте ничего не шлёт.
    const volumeEvents = MethodChannel(volumeChannelName);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(volumeEvents, (call) async => null);
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(volumeEvents, null),
    );
    File('${source.path}/note.txt').writeAsStringSync('note');
    File('${disk.path}/other-project.txt').writeAsStringSync('other');
    final preset = jsonEncode([
      {
        'id': '1',
        'name': 'Monthly',
        'pairs': [
          {
            'id': 'a',
            'sourceBookmark': source.path,
            'destinationBookmark': disk.path,
            'sourceLabel': source.path,
            'destinationLabel': disk.path,
            'mode': 'mirror',
          },
        ],
      },
    ]);
    await _pumpApp(
      tester,
      stored: {presetsStorageKey: preset},
      overrides: [bookmarkGatewayProvider.overrideWithValue(_PathGateway())],
    );

    unawaited(openCompare(tester.element(find.text('Copies')), presetId: '1'));
    await tester.pump();
    await tester.runAsync(() async {
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
        if (find.text('note.txt').evaluate().isNotEmpty) {
          return;
        }
      }
    });
    await tester.pump();

    expect(find.text('note.txt'), findsOneWidget);
    expect(find.text('other-project.txt'), findsNothing);
    expect(find.textContaining('no copy of this folder'), findsOneWidget);
    expect(find.textContaining(p.basename(source.path)), findsWidgets);
  });

  testWidgets('logs title stays centered clear of the back button', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(_appleIcon('gearshape'));
    await tester.pumpAndSettle();
    await tester.tap(_appleIcon('list.bullet.rectangle'));
    await tester.pumpAndSettle();

    final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
    Rect? titleBox;
    for (final element in find.text('Logs').evaluate()) {
      final box = element.renderObject! as RenderBox;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (titleBox == null || rect.top < titleBox.top) {
        titleBox = rect;
      }
    }
    final title = titleBox!;
    final backBox = tester.getRect(_appleIcon('chevron.backward'));
    expect(title.top, lessThan(80));
    expect(title.center.dx, closeTo(width / 2, 24));
    expect(title.overlaps(backBox), isFalse);

    await tester.tap(_appleIcon('chevron.backward'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('hidden files switch is remembered', (tester) async {
    await _pumpApp(tester);
    await tester.tap(_appleIcon('gearshape'));
    await tester.pumpAndSettle();

    final toggle = _switchNextTo('Show hidden files');
    expect(find.text('Show hidden files'), findsOneWidget);
    expect(tester.widget<MacosSwitch>(toggle).value, isFalse);

    await tester.tap(toggle);
    await tester.pumpAndSettle();

    expect(tester.widget<MacosSwitch>(toggle).value, isTrue);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getBool(showHiddenFilesKey), isTrue);
  });

  testWidgets(
    'paths in log files are hidden by default and the choice sticks',
    (tester) async {
      await _pumpApp(tester);
      await tester.tap(_appleIcon('gearshape'));
      await tester.pumpAndSettle();

      final toggle = _switchNextTo('Hide paths in log files');
      expect(tester.widget<MacosSwitch>(toggle).value, isTrue);

      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(tester.widget<MacosSwitch>(toggle).value, isFalse);
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getBool(hideLogPathsKey), isFalse);
    },
  );

  testWidgets('language switch updates the settings title', (tester) async {
    await _pumpApp(tester);
    await tester.tap(_appleIcon('gearshape'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Русский'));
    await tester.pumpAndSettle();

    expect(find.text('Настройки'), findsOneWidget);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.getString(localeStorageKey), 'ru');
  });

  testWidgets('a new copy can place the folder or only its contents', (
    tester,
  ) async {
    await _pumpApp(tester);
    await tester.tap(find.text('Copies'));
    await tester.pumpAndSettle();

    expect(find.text('Copy the folder'), findsOneWidget);
    expect(find.text('Copy only the contents'), findsOneWidget);
    expect(_radioSelected(tester, 'Copy the folder'), isTrue);
    expect(
      find.text(
        'The folder is copied into the chosen place under its own name and then matches the source',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('Copy only the contents'));
    await tester.pumpAndSettle();

    expect(_radioSelected(tester, 'Copy only the contents'), isTrue);
    expect(_radioSelected(tester, 'Copy the folder'), isFalse);
    expect(
      find.text(
        'Only what is inside the folder is copied into the chosen place, and it then matches the source: extras there are removed',
      ),
      findsOneWidget,
    );
  });
}
