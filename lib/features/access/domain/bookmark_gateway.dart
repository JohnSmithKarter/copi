import 'package:copi/features/access/domain/external_volume.dart';

/// Папка, выбранная системным диалогом.
class PickedFolder {
  const PickedFolder({required this.path, required this.bookmark});

  final String path;
  final String bookmark;
}

/// Закладки доступа к папкам. На macOS это security-scoped bookmark.
abstract interface class BookmarkGateway {
  Future<PickedFolder?> pickFolder({String? directory});

  Future<String> bookmarkForPath(String path);

  /// [quiet] для восстановления сохранённого доступа при старте: диск мог
  /// переименоваться или пропасть, это ожидаемо, и ошибкой в лог не пишется
  /// (вызывающий пишет предупреждение сам).
  Future<String> startAccess(String bookmark, {bool quiet = false});

  Future<void> stopAccess(String bookmark);

  /// Смонтированные тома. Пустой список, если канал недоступен.
  Future<List<VolumeCandidate>> mountedVolumes();
}
