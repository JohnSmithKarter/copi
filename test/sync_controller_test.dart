import 'package:copi/core/domain/sync_phase.dart';
import 'package:copi/core/logging/talker_provider.dart';
import 'package:copi/features/presets/presentation/preset_providers.dart';
import 'package:copi/features/sync/domain/sync_progress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:talker/talker.dart';

class _Fixed extends SyncController {
  _Fixed(this.phase);

  final SyncPhase phase;

  @override
  SyncProgress? build() => SyncProgress(
    phase: phase,
    processedFiles: 0,
    totalFiles: 0,
    processedBytes: 0,
    totalBytes: 0,
  );
}

bool _logsCancel(SyncPhase phase) {
  final talker = Talker(settings: TalkerSettings(useConsoleLogs: false));
  final container = ProviderContainer(
    overrides: [
      talkerProvider.overrideWithValue(talker),
      syncControllerProvider.overrideWith(() => _Fixed(phase)),
    ],
  );
  addTearDown(container.dispose);

  container.read(syncControllerProvider.notifier).cancel();

  return talker.history.any(
    (entry) => entry.generateTextMessage().contains('cancel requested'),
  );
}

void main() {
  test('cancel is logged while a run is going', () {
    for (final phase in [
      SyncPhase.scanning,
      SyncPhase.checking,
      SyncPhase.copying,
      SyncPhase.deleting,
    ]) {
      expect(_logsCancel(phase), isTrue, reason: phase.name);
    }
  });

  test('closing a finished screen does not log a cancel', () {
    for (final phase in [
      SyncPhase.done,
      SyncPhase.error,
      SyncPhase.cancelled,
    ]) {
      expect(_logsCancel(phase), isFalse, reason: phase.name);
    }
  });
}
