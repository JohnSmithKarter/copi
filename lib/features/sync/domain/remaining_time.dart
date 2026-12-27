import 'dart:math' as math;

/// Оценивает, сколько копирование ещё займёт.
///
/// Время файла складывается из двух частей: постоянной (открыть, создать,
/// записать на диск, сверить) и зависящей от размера. Оценка только по байтам
/// на тысячах мелких файлов показывает часы, потому что их байтов мало, а
/// время уходит на постоянную часть. Поэтому оценщик на ходу подбирает
/// `время = A·доля_файлов + B·доля_байтов` (наименьшие квадраты по всем
/// событиям прогресса) и по нему считает остаток.
///
/// Пока идут одни крупные файлы, обе доли растут вместе, и данные не говорят,
/// сколько стоит мелкий файл. Тут помогают скромные исходные значения
/// ([_assumedSecondsPerFile], [_assumedSecondsPerMegabyte]): их вес мал, и
/// как только есть из чего считать, решают измерения.
///
/// Чтобы цифра не прыгала, сглаживается не остаток, а предсказанный момент
/// окончания.
///
/// Вызывать на каждое событие прогресса. [elapsed] — время самого копирования
/// без пауз на вопросы пользователю.
class RemainingTimeEstimator {
  static const _minElapsed = Duration(seconds: 4);
  static const _minFraction = 0.02;
  static const _smoothingSeconds = 6.0;
  static const _bytesInMegabyte = 1024 * 1024;

  /// Что ожидается, пока измерений нет: около 10 мс на файл (в основном
  /// запись на диск и сверка) и 100 МБ/с на содержимое.
  static const _assumedSecondsPerFile = 0.01;
  static const _assumedSecondsPerMegabyte = 0.01;

  /// Вес исходных значений относительно измерений.
  static const _priorWeight = 0.02;

  int _totalFiles = -1;
  int _totalBytes = -1;
  double _filesFiles = 0;
  double _filesBytes = 0;
  double _bytesBytes = 0;
  double _timeFiles = 0;
  double _timeBytes = 0;
  double? _smoothedFinish;
  double _lastSeconds = 0;

  /// `null`, пока данных мало или когда всё готово.
  Duration? update({
    required Duration elapsed,
    required int files,
    required int bytes,
    required int totalFiles,
    required int totalBytes,
  }) {
    if (totalFiles <= 0 || files >= totalFiles && bytes >= totalBytes) {
      return null;
    }
    if (totalFiles != _totalFiles || totalBytes != _totalBytes) {
      _reset(totalFiles, totalBytes);
    }
    final seconds = elapsed.inMilliseconds / 1000;
    final fileShare = files / totalFiles;
    final byteShare = totalBytes > 0 ? bytes / totalBytes : 0.0;
    _filesFiles += fileShare * fileShare;
    _filesBytes += fileShare * byteShare;
    _bytesBytes += byteShare * byteShare;
    _timeFiles += seconds * fileShare;
    _timeBytes += seconds * byteShare;

    final remaining = _remainingSeconds(fileShare, byteShare);
    if (remaining == null) {
      return null;
    }
    final finish = seconds + remaining;
    final previous = _smoothedFinish;
    if (previous == null) {
      _smoothedFinish = finish;
    } else {
      final alpha = 1 - math.exp(-(seconds - _lastSeconds) / _smoothingSeconds);
      _smoothedFinish = previous + (finish - previous) * alpha;
    }
    _lastSeconds = seconds;

    if (elapsed < _minElapsed ||
        math.max(fileShare, byteShare) < _minFraction) {
      return null;
    }
    final left = math.max(0, _smoothedFinish! - seconds);
    return Duration(milliseconds: (left * 1000).round());
  }

  void _reset(int totalFiles, int totalBytes) {
    _totalFiles = totalFiles;
    _totalBytes = totalBytes;
    _filesFiles = 0;
    _filesBytes = 0;
    _bytesBytes = 0;
    _timeFiles = 0;
    _timeBytes = 0;
    _smoothedFinish = null;
    _lastSeconds = 0;
  }

  double? _remainingSeconds(double fileShare, double byteShare) {
    if (_filesFiles == 0) {
      return null;
    }
    // Коэффициенты в секундах на весь объём: A — если бы были только файлы,
    // B — если бы были только байты.
    final priorFiles = _assumedSecondsPerFile * _totalFiles;
    final priorBytes =
        _assumedSecondsPerMegabyte * _totalBytes / _bytesInMegabyte;
    final lambda = _priorWeight * (_filesFiles + _bytesBytes) / 2;

    final a11 = _filesFiles + lambda;
    final a12 = _filesBytes;
    final a22 = _bytesBytes + lambda;
    final r1 = _timeFiles + lambda * priorFiles;
    final r2 = _timeBytes + lambda * priorBytes;
    final det = a11 * a22 - a12 * a12;
    var perFiles = (r1 * a22 - r2 * a12) / det;
    var perBytes = (r2 * a11 - r1 * a12) / det;
    if (perFiles < 0) {
      perFiles = 0;
      perBytes = math.max(0, r2 / a22);
    } else if (perBytes < 0) {
      perBytes = 0;
      perFiles = math.max(0, r1 / a11);
    }
    final left = perFiles * (1 - fileShare) + perBytes * (1 - byteShare);
    return left.isFinite ? math.max(0, left) : null;
  }
}

/// Часы, минуты и секунды для подписи. Секунды отбрасываются от часа,
/// чтобы подпись не мигала лишней точностью.
({int hours, int minutes, int seconds}) splitDuration(Duration value) {
  final total = value.inMilliseconds <= 0
      ? 0
      : (value.inMilliseconds / 1000).ceil();
  final hours = total ~/ 3600;
  final minutes = (total % 3600) ~/ 60;
  final seconds = total % 60;
  return (hours: hours, minutes: minutes, seconds: hours > 0 ? 0 : seconds);
}
