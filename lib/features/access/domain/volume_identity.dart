import 'package:copi/features/access/domain/external_volume.dart';
import 'package:path/path.dart' as p;

/// Префикс ключа, под которым доступ хранится по идентификатору тома.
const volumeKeyPrefix = 'uuid:';

/// Под каким ключом хранится доступ к тому. Имя и путь монтирования у тома
/// меняются: два тома с одним названием macOS называет «Диск» и «Диск 1» в
/// порядке подключения, и после перемонтирования имена могут поменяться
/// местами. Идентификатор тома остаётся прежним. Если его нет, ключ — путь.
String volumeStorageKey(VolumeCandidate volume) {
  final uuid = volume.uuid;
  if (uuid != null && uuid.isNotEmpty) {
    return '$volumeKeyPrefix$uuid';
  }
  return volume.path;
}

/// Том, на котором лежит [path]. Берётся самый глубокий путь монтирования.
VolumeCandidate? volumeContaining(String path, List<VolumeCandidate> mounted) {
  VolumeCandidate? best;
  for (final volume in mounted) {
    final inside = p.equals(volume.path, path) || p.isWithin(volume.path, path);
    if (inside && (best == null || volume.path.length > best.path.length)) {
      best = volume;
    }
  }
  return best;
}

/// Переносит старые записи «путь тома → закладка» на ключи по идентификатору.
///
/// Старый ключ — путь, под которым том был смонтирован в момент выдачи
/// доступа. Если с тех пор имена поменялись местами, по ключу лежит закладка
/// от другого тома. Поэтому ключ не берётся на веру: [resolve] открывает
/// закладку и возвращает путь, на который она указывает сейчас (закладка
/// помнит папку, а не имя тома), и хозяином записи становится том, на котором
/// этот путь лежит. Закладку, которую не удалось открыть, или хозяина, которого
/// сейчас нет среди [mounted], запись не меняют: она дождётся своего диска.
/// Запись, уже лежащая под ключом хозяина, не перезаписывается.
Future<Map<String, String>> migrateVolumeBookmarks({
  required Map<String, String> stored,
  required List<VolumeCandidate> mounted,
  required Future<String?> Function(String bookmark) resolve,
}) async {
  final result = Map<String, String>.of(stored);
  for (final entry in stored.entries) {
    if (entry.key.startsWith(volumeKeyPrefix)) {
      continue;
    }
    final resolved = await resolve(entry.value);
    if (resolved == null) {
      continue;
    }
    final owner = volumeContaining(resolved, mounted);
    if (owner == null) {
      continue;
    }
    final key = volumeStorageKey(owner);
    if (key == entry.key) {
      continue;
    }
    result
      ..remove(entry.key)
      ..putIfAbsent(key, () => entry.value);
  }
  return result;
}
