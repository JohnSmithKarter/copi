import 'package:copi/core/domain/copy_scope.dart';
import 'package:copi/core/domain/sync_mode.dart';

/// Пара «откуда → куда» внутри пресета.
class PresetPair {
  const PresetPair({
    required this.id,
    required this.sourceBookmark,
    required this.destinationBookmark,
    required this.sourceLabel,
    required this.destinationLabel,
    required this.mode,
    required this.scope,
  });

  final String id;
  final String sourceBookmark;
  final String destinationBookmark;
  final String sourceLabel;
  final String destinationLabel;
  final SyncMode mode;
  final CopyScope scope;

  /// Та же пара с другим режимом и способом переноса.
  PresetPair copyWith({required SyncMode mode, required CopyScope scope}) =>
      PresetPair(
        id: id,
        sourceBookmark: sourceBookmark,
        destinationBookmark: destinationBookmark,
        sourceLabel: sourceLabel,
        destinationLabel: destinationLabel,
        mode: mode,
        scope: scope,
      );
}

/// Сохранённый набор пар копирования.
class Preset {
  const Preset({
    required this.id,
    required this.name,
    required this.pairs,
    this.deepCheck = false,
  });

  final String id;
  final String name;
  final List<PresetPair> pairs;

  /// Сверять по хешу и файлы, у которых совпали размер и дата.
  final bool deepCheck;
}
