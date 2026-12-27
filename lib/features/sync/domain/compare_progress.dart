/// Что сравнение делает сейчас.
enum CompareStage {
  /// Читает папку источника.
  readingSource,

  /// Читает папку копии.
  readingCopy,

  /// Сверяет байты файлов, у которых совпал размер.
  comparing,
}

/// Снимок хода сравнения одной пары. Состоит из простых полей, поэтому
/// свободно ходит между изолятами.
class CompareProgress {
  const CompareProgress({
    required this.pair,
    required this.pairs,
    required this.stage,
    this.seen = 0,
    this.doneFiles = 0,
    this.totalFiles = 0,
    this.doneBytes = 0,
    this.totalBytes = 0,
  });

  /// Номер пары от нуля и сколько их всего.
  final int pair;
  final int pairs;

  final CompareStage stage;

  /// Сколько записей уже просмотрено, пока папку читают.
  final int seen;

  /// Сколько файлов и байт уже сверено и сколько надо всего.
  final int doneFiles;
  final int totalFiles;
  final int doneBytes;
  final int totalBytes;

  /// Доля от 0 до 1, пока идёт сверка. `null`, пока общий объём неизвестен.
  double? get fraction {
    if (stage != CompareStage.comparing) {
      return null;
    }
    if (totalBytes > 0) {
      return (doneBytes / totalBytes).clamp(0, 1);
    }
    if (totalFiles > 0) {
      return (doneFiles / totalFiles).clamp(0, 1);
    }
    return 1;
  }
}
