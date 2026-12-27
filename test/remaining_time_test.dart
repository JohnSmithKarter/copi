import 'package:copi/features/sync/domain/remaining_time.dart';
import 'package:flutter_test/flutter_test.dart';

const _megabyte = 1024 * 1024;

/// Файл: размер и сколько секунд на него уходит.
typedef _Item = ({int bytes, double seconds});

/// Гонит оценщик по набору файлов и возвращает (оценка, правда) после
/// каждого файла. Оценка `null`, пока оценщик молчит.
List<({Duration? estimate, double truth})> _simulate(
  List<_Item> items, {
  double eventEvery = 0.1,
}) {
  final estimator = RemainingTimeEstimator();
  final total = items.fold<double>(0, (sum, item) => sum + item.seconds);
  final totalBytes = items.fold<int>(0, (sum, item) => sum + item.bytes);
  final out = <({Duration? estimate, double truth})>[];
  var clock = 0.0;
  var bytes = 0;
  var lastEvent = -1.0;
  for (var i = 0; i < items.length; i++) {
    clock += items[i].seconds;
    bytes += items[i].bytes;
    if (clock - lastEvent < eventEvery && i != items.length - 1) {
      continue;
    }
    lastEvent = clock;
    out.add((
      estimate: estimator.update(
        elapsed: Duration(milliseconds: (clock * 1000).round()),
        files: i + 1,
        bytes: bytes,
        totalFiles: items.length,
        totalBytes: totalBytes,
      ),
      truth: total - clock,
    ));
  }
  return out;
}

void main() {
  group('RemainingTimeEstimator', () {
    test('many small files: the time is per file, not per byte', () {
      // 5000 файлов по 2 КБ, на каждый по 10 мс: байтов почти нет, а идёт долго.
      final items = List.filled(5000, (bytes: 2048, seconds: 0.01));
      final steps = _simulate(items);

      final at = steps[steps.length ~/ 5];
      expect(at.estimate, isNotNull);
      expect(
        at.estimate!.inMilliseconds / 1000,
        closeTo(at.truth, at.truth * 0.1),
      );
    });

    test('big files first and small ones after still gives a fair figure', () {
      // 20 файлов по 50 МБ (по 0,5 с), затем 4000 мелких по 10 мс.
      final items = [
        ...List.filled(20, (bytes: 50 * _megabyte, seconds: 0.5)),
        ...List.filled(4000, (bytes: 1024, seconds: 0.01)),
      ];
      final steps = _simulate(items);

      // Через 20 с (половина пути по времени) оценка в пределах 25 %.
      final at = steps.firstWhere(
        (step) => step.truth <= 25 && step.estimate != null,
      );
      expect(
        at.estimate!.inMilliseconds / 1000,
        closeTo(at.truth, at.truth * 0.25),
      );
    });

    test('the figure does not jump by minutes within seconds', () {
      final items = [
        ...List.filled(20, (bytes: 50 * _megabyte, seconds: 0.5)),
        ...List.filled(4000, (bytes: 1024, seconds: 0.01)),
      ];
      final shown = _simulate(items)
          .where((step) => step.estimate != null)
          .map((step) => step.estimate!.inMilliseconds / 1000)
          .toList();

      for (var i = 1; i < shown.length; i++) {
        // Между соседними событиями (0,1 с) оценка не может упасть или
        // вырасти больше, чем на несколько секунд.
        expect((shown[i] - shown[i - 1]).abs(), lessThan(3));
      }
    });

    test('a steady pace gives the rest of the time', () {
      final items = List.filled(400, (bytes: _megabyte, seconds: 0.1));
      final steps = _simulate(items);

      final at = steps[steps.length ~/ 4];
      expect(at.estimate!.inMilliseconds / 1000, closeTo(at.truth, 2));
    });

    test('says nothing until there is enough to go on', () {
      final estimator = RemainingTimeEstimator();
      expect(
        estimator.update(
          elapsed: const Duration(seconds: 2),
          files: 50,
          bytes: 50,
          totalFiles: 100,
          totalBytes: 100,
        ),
        isNull,
      );
      expect(
        RemainingTimeEstimator().update(
          elapsed: const Duration(seconds: 10),
          files: 1,
          bytes: 1,
          totalFiles: 1000,
          totalBytes: 1000,
        ),
        isNull,
      );
    });

    test('says nothing when everything is done or there is nothing to do', () {
      expect(
        RemainingTimeEstimator().update(
          elapsed: const Duration(seconds: 10),
          files: 10,
          bytes: 100,
          totalFiles: 10,
          totalBytes: 100,
        ),
        isNull,
      );
      expect(
        RemainingTimeEstimator().update(
          elapsed: const Duration(seconds: 10),
          files: 0,
          bytes: 0,
          totalFiles: 0,
          totalBytes: 0,
        ),
        isNull,
      );
    });

    test('empty files only: counts by files and never goes negative', () {
      final items = List.filled(1000, (bytes: 0, seconds: 0.02));
      final steps = _simulate(items).where((step) => step.estimate != null);

      expect(steps, isNotEmpty);
      for (final step in steps) {
        expect(step.estimate!.isNegative, isFalse);
        expect(
          step.estimate!.inMilliseconds / 1000,
          closeTo(step.truth, step.truth * 0.15 + 0.5),
        );
      }
    });
  });

  group('splitDuration', () {
    test('rounds a partial second up so the count ends on 1, not 0', () {
      expect(splitDuration(const Duration(milliseconds: 400)), (
        hours: 0,
        minutes: 0,
        seconds: 1,
      ));
      expect(splitDuration(Duration.zero), (hours: 0, minutes: 0, seconds: 0));
    });

    test('splits minutes and seconds', () {
      expect(splitDuration(const Duration(minutes: 1, seconds: 20)), (
        hours: 0,
        minutes: 1,
        seconds: 20,
      ));
    });

    test('drops seconds once there are hours', () {
      expect(splitDuration(const Duration(hours: 1, minutes: 5, seconds: 40)), (
        hours: 1,
        minutes: 5,
        seconds: 0,
      ));
    });
  });
}
