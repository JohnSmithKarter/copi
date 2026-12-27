import 'dart:io';

import 'package:copi/core/logging/app_failure.dart';
import 'package:path/path.dart' as p;
import 'package:talker/talker.dart';

/// Единая точка журнала и ошибок ключевых сценариев.
class AppLog {
  /// [hidePaths] спрашивается при каждой записи: настройку можно менять
  /// на ходу. По умолчанию пути пишутся целиком.
  AppLog(this._talker, {bool Function()? hidePaths})
    : _hidePaths = hidePaths ?? (() => false);

  final Talker _talker;
  final bool Function() _hidePaths;

  /// Путь для строки журнала. Когда пути скрыты, остаётся только имя.
  String path(String value) => _hidePaths() ? p.basename(value) : value;

  void info(String message) => _talker.info(message);

  /// Рядовая запись, например «скопирован такой-то файл». На экране логов она
  /// видна, в файл логов не пишется: там остаются план, итог, замены,
  /// удаления, пропуски и ошибки.
  void routine(String message) => _talker.verbose(message);

  void warning(String message) => _talker.warning(message);

  void error(String message, {Object? error, StackTrace? stackTrace}) =>
      _talker.error(message, _sanitize(error), stackTrace);

  /// Пишет ошибку в журнал и пробрасывает [AppFailure].
  Never abort(
    AppFailureCode code, {
    String? message,
    Object? cause,
    StackTrace? stackTrace,
  }) {
    final failure = AppFailure(code, message: message, cause: cause);
    error(
      message ?? code.name,
      error: cause ?? failure,
      stackTrace: stackTrace,
    );
    throw failure;
  }

  /// Системная ошибка файла приносит полный путь в собственном тексте.
  Object? _sanitize(Object? error) {
    if (!_hidePaths() || error is! FileSystemException) {
      return error;
    }
    final path = error.path;
    return FileSystemException(
      error.message,
      path == null || path.isEmpty ? path : p.basename(path),
      error.osError,
    );
  }
}
