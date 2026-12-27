import 'package:copi/core/domain/sync_phase.dart';

export 'package:copi/core/domain/sync_phase.dart';

/// Что именно сейчас делает запуск. Нужен экрану, чтобы объяснить паузы:
/// обход больших папок и проверка крупных файлов занимают заметное время.
enum SyncActivity {
  openingFolders,
  readingSource,
  readingDestination,
  planning,
  verifying,
}

/// Снимок прогресса. [message] — имя кода ошибки, если фаза ошибки.
class SyncProgress {
  const SyncProgress({
    required this.phase,
    required this.processedFiles,
    required this.totalFiles,
    required this.processedBytes,
    required this.totalBytes,
    this.currentFile,
    this.message,
    this.activity,
    this.count,
  });

  final SyncPhase phase;
  final int processedFiles;
  final int totalFiles;
  final int processedBytes;
  final int totalBytes;
  final String? currentFile;
  final String? message;

  /// Шаг внутри фазы или `null`, когда достаточно названия фазы.
  final SyncActivity? activity;

  /// Сколько записей найдено, пока папка читается и общего числа ещё нет.
  final int? count;

  /// Тот же снимок с другим шагом внутри фазы.
  SyncProgress withActivity(SyncActivity? next) => SyncProgress(
    phase: phase,
    processedFiles: processedFiles,
    totalFiles: totalFiles,
    processedBytes: processedBytes,
    totalBytes: totalBytes,
    currentFile: currentFile,
    message: message,
    activity: next,
    count: count,
  );

  double get fraction {
    if (totalBytes > 0) {
      return processedBytes / totalBytes;
    }
    if (totalFiles == 0) {
      return phase == SyncPhase.done ? 1 : 0;
    }
    return processedFiles / totalFiles;
  }
}
