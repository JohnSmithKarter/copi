import 'dart:io';

import 'package:path/path.dart' as p;

/// Различает ли диск в [directory] регистр букв в именах.
///
/// Проверяется на деле: во временный файл с маленькими буквами идёт обращение
/// с большими. Если создать файл нельзя, берётся значение по умолчанию для
/// системы: macOS и Windows не различают регистр.
bool isCaseInsensitiveDirectory(String directory) {
  final name =
      '.copi-case-probe-${pid}x${DateTime.now().microsecondsSinceEpoch}';
  final probe = File('$directory${Platform.pathSeparator}$name');
  try {
    probe.createSync();
    final upper = File(
      '$directory${Platform.pathSeparator}${name.toUpperCase()}',
    );
    return FileSystemEntity.typeSync(upper.path, followLinks: false) !=
        FileSystemEntityType.notFound;
  } on FileSystemException {
    return Platform.isMacOS || Platform.isWindows;
  } finally {
    try {
      if (probe.existsSync()) {
        probe.deleteSync();
      }
    } on FileSystemException {
      // Пробный файл остаётся только в папке, куда и так копируют.
    }
  }
}

/// То же, что [isCaseInsensitiveDirectory], но ничего не создаёт: берёт имя
/// из самой папки и обращается к нему с переставленным регистром. Нужно
/// сравнению, которое не пишет на диск. Если в папке нет ни одного имени с
/// буквами, берётся значение по умолчанию для системы.
bool isCaseInsensitiveByLookup(String directory) {
  try {
    for (final entity in Directory(directory).listSync(followLinks: false)) {
      final decoded = p.basename(entity.path);
      final swapped = _swapCase(decoded);
      if (swapped == decoded) {
        continue;
      }
      return FileSystemEntity.typeSync(
            '$directory${Platform.pathSeparator}$swapped',
            followLinks: false,
          ) !=
          FileSystemEntityType.notFound;
    }
  } on FileSystemException {
    // Нет прав или папки нет: ниже значение по умолчанию.
  }
  return Platform.isMacOS || Platform.isWindows;
}

String _swapCase(String value) {
  final buffer = StringBuffer();
  for (final rune in value.runes) {
    final char = String.fromCharCode(rune);
    final upper = char.toUpperCase();
    buffer.write(upper == char ? char.toLowerCase() : upper);
  }
  return buffer.toString();
}
