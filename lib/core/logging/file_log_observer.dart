import 'package:copi/core/logging/log_file.dart';
import 'package:copi/core/logging/log_redactor.dart';
import 'package:talker/talker.dart';

/// Записи, которые на экране логов остаются, а в файле только мешают читать:
/// рядовые строки «скопирован файл» (`verbose`) и служебные записи Riverpod о
/// создании, обновлении и удалении провайдеров. Сбои провайдеров
/// (`riverpod-fail`) в файл попадают.
const fileLogSkippedKeys = {
  TalkerKey.verbose,
  TalkerKey.riverpodAdd,
  TalkerKey.riverpodUpdate,
  TalkerKey.riverpodDispose,
  TalkerKey.riverpodMutationStart,
  TalkerKey.riverpodMutationSuccess,
  TalkerKey.riverpodMutationReset,
};

/// Дублирует записи приложения и все ошибки в файл. Экран логов от этого не
/// меняется: он показывает всё.
class FileLogObserver extends TalkerObserver {
  FileLogObserver(this._file, {required this._hidePaths});

  final LogFile _file;
  final bool Function() _hidePaths;

  @override
  void onLog(TalkerData log) => _write(log);

  @override
  void onError(TalkerError err) => _write(err);

  @override
  void onException(TalkerException err) => _write(err);

  void _write(TalkerData data) {
    if (fileLogSkippedKeys.contains(data.key)) return;
    final text = data.generateTextMessage(
      timeFormat: TimeFormat.yearMonthDayAndTime,
    );
    _file.write('${_hidePaths() ? redactPaths(text) : text}\n');
  }
}
