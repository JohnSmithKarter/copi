/// Что зеркало собирается удалить в выбранной папке назначения.
class DeletionNotice {
  const DeletionNotice({
    required this.destinationPath,
    required this.fileCount,
  });

  /// Папка, из которой уйдут файлы.
  final String destinationPath;

  /// Сколько файлов и ссылок нет в источнике и будет удалено.
  final int fileCount;
}

/// Спрашивает, продолжать ли, когда зеркало с «Только содержимое»
/// удалит файлы, которых нет в источнике. Вызывается до первой записи.
typedef DeletionConfirmer = Future<bool> Function(DeletionNotice notice);
