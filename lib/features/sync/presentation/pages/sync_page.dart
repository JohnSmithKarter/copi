import 'dart:async';
import 'dart:ui';

import 'package:copi/core/i18n/strings.g.dart';
import 'package:copi/core/navigation/app_routes.dart';
import 'package:copi/core/presentation/app_metrics.dart';
import 'package:copi/core/presentation/macos_button.dart';
import 'package:copi/core/presentation/progress_strip.dart';
import 'package:copi/core/presentation/surface_card.dart';
import 'package:copi/core/presentation/window_bar.dart';
import 'package:copi/features/presets/domain/preset.dart';
import 'package:copi/features/presets/presentation/preset_providers.dart';
import 'package:copi/features/sync/domain/conflict_decision.dart';
import 'package:copi/features/sync/domain/remaining_time.dart';
import 'package:copi/features/sync/domain/sync_progress.dart';
import 'package:copi/features/sync/presentation/conflict_dialog.dart';
import 'package:copi/features/sync/presentation/deletion_dialog.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Прогресс одного запуска. Крупная подпись меняется вместе с фазой.
class SyncPage extends ConsumerStatefulWidget {
  const SyncPage({required this.presetId, super.key});

  final String presetId;

  @override
  ConsumerState<SyncPage> createState() => _SyncPageState();
}

class _SyncPageState extends ConsumerState<SyncPage> {
  /// Время самого копирования. На паузе, пока открыт вопрос пользователю.
  final Stopwatch _copying = Stopwatch();
  Timer? _ticker;

  /// Пока запуск не начался, на экране нет итога прошлого запуска.
  bool _started = false;

  /// Оценка оставшегося времени на момент [_estimatedAt]. Между событиями
  /// прогресса она уменьшается сама, поэтому подпись идёт как обратный отсчёт.
  Duration? _estimate;
  var _estimator = RemainingTimeEstimator();
  Duration _estimatedAt = Duration.zero;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      unawaited(_start());
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _copying.stop();
    super.dispose();
  }

  void _track(SyncProgress? progress) {
    if (progress?.phase != SyncPhase.copying) {
      _copying.stop();
      _ticker?.cancel();
      _ticker = null;
      _estimate = null;
      _estimator = RemainingTimeEstimator();
      return;
    }
    if (_ticker == null) {
      _copying
        ..reset()
        ..start();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          setState(() {});
        }
      });
    }
    _estimate = _estimator.update(
      elapsed: _copying.elapsed,
      files: progress!.processedFiles,
      bytes: progress.processedBytes,
      totalFiles: progress.totalFiles,
      totalBytes: progress.totalBytes,
    );
    _estimatedAt = _copying.elapsed;
  }

  /// Останавливает часы на время вопроса. Возвращает функцию «продолжить».
  void Function() _pauseClock() {
    final wasRunning = _copying.isRunning;
    _copying.stop();
    return () {
      if (wasRunning && mounted && _ticker != null) {
        _copying.start();
      }
    };
  }

  Duration? get _remaining {
    final estimate = _estimate;
    if (estimate == null) {
      return null;
    }
    final left = estimate - (_copying.elapsed - _estimatedAt);
    return left.isNegative ? Duration.zero : left;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(syncControllerProvider, (previous, next) => _track(next));
    final shared = ref.watch(syncControllerProvider);
    final progress = _started ? shared : null;
    final remaining = _remaining;
    final translations = context.t;
    final accent = CupertinoTheme.of(context).primaryColor;
    final phase = progress?.phase ?? SyncPhase.scanning;
    final finished =
        phase == SyncPhase.done ||
        phase == SyncPhase.error ||
        phase == SyncPhase.cancelled;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) {
          ref.read(syncControllerProvider.notifier).cancel();
        }
      },
      child: CupertinoPageScaffold(
        navigationBar: WindowBar(
          title: Text(translations.sync.title),
          trailing: phase == SyncPhase.error
              ? MacosButton(
                  symbol: 'list.bullet.rectangle',
                  semanticLabel: translations.settings.logs,
                  onPressed: () => unawaited(openLogs(context)),
                )
              : null,
        ),
        child: SafeArea(
          child: Padding(
            padding: AppPadding.syncPage,
            child: Column(
              children: [
                const Spacer(),
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: SurfaceCard(
                      padding: AppPadding.syncCard,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(
                            height: 160,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                ImageFiltered(
                                  imageFilter: ImageFilter.blur(
                                    sigmaX: 36,
                                    sigmaY: 36,
                                  ),
                                  child: Container(
                                    width: 140,
                                    height: 140,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: accent.withValues(alpha: 0.45),
                                    ),
                                  ),
                                ),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 280),
                                  child: Text(
                                    _phaseLabel(translations, phase),
                                    key: ValueKey(phase),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 28,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          AppGap.h8,
                          ProgressStrip(
                            fraction: progress?.fraction ?? 0,
                            indeterminate:
                                progress != null && phase == SyncPhase.scanning,
                            color: accent,
                          ),
                          AppGap.h12,
                          Text(
                            _counterLabel(translations, progress),
                            style: TextStyle(
                              color: CupertinoColors.secondaryLabel.resolveFrom(
                                context,
                              ),
                            ),
                          ),
                          // Высота занята всегда: карточка не прыгает, когда
                          // оценка появляется или пропадает.
                          SizedBox(
                            height: 22,
                            child: Center(
                              child: Text(
                                _statusLabel(translations, progress, remaining),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: CupertinoColors.tertiaryLabel
                                      .resolveFrom(context),
                                ),
                              ),
                            ),
                          ),
                          AppGap.h16,
                          AnimatedSwitcher(
                            duration: const Duration(milliseconds: 200),
                            child: Text(
                              progress?.currentFile ?? '',
                              key: ValueKey(progress?.currentFile),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                          ),
                          if (phase == SyncPhase.error)
                            Padding(
                              padding: AppPadding.top12,
                              child: Text(
                                _errorLabel(translations, progress?.message),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: CupertinoColors.systemRed.resolveFrom(
                                    context,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                MacosButton(
                  label: finished
                      ? translations.sync.close
                      : translations.sync.cancel,
                  onPressed: finished
                      ? () => Navigator.of(context).pop()
                      : () =>
                            ref.read(syncControllerProvider.notifier).cancel(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _start() async {
    final presets = await ref.read(presetsProvider.future);
    Preset? preset;
    for (final item in presets) {
      if (item.id == widget.presetId) {
        preset = item;
        break;
      }
    }
    if (!mounted || preset == null) {
      return;
    }
    setState(() => _started = true);
    await ref
        .read(syncControllerProvider.notifier)
        .start(
          preset,
          onConfirmDeletion: (notice) async {
            if (!mounted) {
              return false;
            }
            final resume = _pauseClock();
            try {
              return await showDeletionDialog(context, notice: notice);
            } finally {
              resume();
            }
          },
          onConflict: (relativePath) async {
            if (!mounted) {
              return const ConflictDecision(
                action: ConflictAction.skip,
                applyToAll: true,
              );
            }
            final resume = _pauseClock();
            final ConflictDecision? decision;
            try {
              decision = await showConflictDialog(
                context,
                relativePath: relativePath,
              );
            } finally {
              resume();
            }
            return decision ??
                const ConflictDecision(
                  action: ConflictAction.skip,
                  applyToAll: false,
                );
          },
        );
  }
}

String _phaseLabel(Translations translations, SyncPhase phase) =>
    switch (phase) {
      SyncPhase.scanning => translations.sync.scanning,
      SyncPhase.checking => translations.sync.checking,
      SyncPhase.copying => translations.sync.copying,
      SyncPhase.deleting => translations.sync.deleting,
      SyncPhase.done => translations.sync.done,
      SyncPhase.error => translations.sync.error,
      SyncPhase.cancelled => translations.sync.cancelled,
    };

/// Что сейчас делает запуск, если это не видно по счётчику и имени файла.
String _activityLabel(Translations translations, SyncActivity activity) =>
    switch (activity) {
      SyncActivity.openingFolders => translations.sync.openingFolders,
      SyncActivity.readingSource => translations.sync.readingSource,
      SyncActivity.readingDestination => translations.sync.readingDestination,
      SyncActivity.planning => translations.sync.planning,
      SyncActivity.verifying => translations.sync.verifying,
    };

/// Строка под индикатором: «277 из 5422» или «Найдено: 1234», пока папку
/// читают и общего числа ещё нет.
String _counterLabel(Translations translations, SyncProgress? progress) {
  if (progress == null) {
    return '';
  }
  final count = progress.count;
  if (count != null) {
    return translations.sync.found(count: count);
  }
  if (progress.phase == SyncPhase.scanning) {
    return '';
  }
  return translations.sync.progress(
    done: progress.processedFiles,
    total: progress.totalFiles,
  );
}

/// Шаг запуска, а когда шага нет, оставшееся время.
String _statusLabel(
  Translations translations,
  SyncProgress? progress,
  Duration? remaining,
) {
  final activity = progress?.activity;
  if (activity != null) {
    return _activityLabel(translations, activity);
  }
  if (remaining == null) {
    return '';
  }
  // Оценка истекла, а файлы ещё идут: честнее сказать это, чем держать «0 с».
  return remaining == Duration.zero
      ? translations.sync.finishing
      : _remainingLabel(translations, remaining);
}

String _remainingLabel(Translations translations, Duration value) {
  final parts = splitDuration(value);
  final pieces = [
    if (parts.hours > 0) translations.sync.hoursShort(n: parts.hours),
    if (parts.minutes > 0) translations.sync.minutesShort(n: parts.minutes),
    if (parts.hours == 0 && (parts.seconds > 0 || parts.minutes == 0))
      translations.sync.secondsShort(n: parts.seconds),
  ];
  return translations.sync.remaining(time: pieces.join(' '));
}

String _errorLabel(Translations translations, String? code) => switch (code) {
  'destinationUnavailable' => translations.errors.destinationUnavailable,
  'sameLocation' => translations.errors.sameLocation,
  'accessDenied' || 'bookmark' => translations.errors.accessDenied,
  'fileFailed' => translations.errors.fileFailed,
  'verificationFailed' => translations.errors.verificationFailed,
  _ => translations.sync.error,
};
