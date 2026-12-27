import 'dart:io';

import 'package:path/path.dart' as p;

/// Файл журнала одного запуска приложения.
///
/// В папке остаётся несколько последних запусков, старые стираются.
/// Запись не должна ронять приложение: если файл недоступен, [open]
/// возвращает `null`, а журнал живёт только в памяти.
class LogFile {
  LogFile._(this.file, this._handle);

  final File file;
  final RandomAccessFile _handle;

  /// Открывает новый файл `copi-ГГГГММДД-ЧЧММСС.log` в [directory].
  static LogFile? open(Directory directory, {int keep = 5, DateTime? now}) {
    try {
      directory.createSync(recursive: true);
      final file = File(
        p.join(directory.path, 'copi-${_stamp(now ?? DateTime.now())}.log'),
      );
      final handle = file.openSync(mode: FileMode.append);
      _prune(directory, keep: keep);
      return LogFile._(file, handle);
    } on FileSystemException {
      return null;
    }
  }

  void write(String text) {
    try {
      _handle.writeStringSync(text);
    } on FileSystemException {
      // Журнал в файле необязателен. Приложение работает дальше.
    }
  }

  void close() {
    try {
      _handle.closeSync();
    } on FileSystemException {
      // Файл уже закрыт.
    }
  }

  static void _prune(Directory directory, {required int keep}) {
    try {
      final logs =
          directory.listSync(followLinks: false).whereType<File>().where((
            file,
          ) {
            final name = p.basename(file.path);
            return name.startsWith('copi-') && name.endsWith('.log');
          }).toList()..sort((a, b) => b.path.compareTo(a.path));
      for (final old in logs.skip(keep)) {
        old.deleteSync();
      }
    } on FileSystemException {
      // Лишние файлы уберутся при следующем запуске.
    }
  }

  static String _stamp(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}${two(time.month)}${two(time.day)}-'
        '${two(time.hour)}${two(time.minute)}${two(time.second)}';
  }
}
