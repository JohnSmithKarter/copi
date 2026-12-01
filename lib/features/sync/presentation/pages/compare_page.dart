import 'dart:async';

import 'package:copi/core/domain/sync_mode.dart';
import 'package:copi/core/i18n/strings.g.dart';
import 'package:copi/core/logging/app_failure.dart';
import 'package:copi/core/logging/talker_provider.dart';
import 'package:copi/core/navigation/app_routes.dart';
import 'package:copi/core/presentation/app_metrics.dart';
import 'package:copi/core/presentation/macos_button.dart';
import 'package:copi/core/presentation/surface_card.dart';
import 'package:copi/core/presentation/window_bar.dart';
import 'package:copi/features/access/presentation/folder_access_provider.dart';
import 'package:copi/features/presets/domain/preset.dart';
import 'package:copi/features/presets/presentation/preset_providers.dart';
import 'package:copi/features/sync/data/folder_compare.dart';
import 'package:copi/features/sync/domain/folder_difference.dart';
import 'package:copi/features/sync/domain/sync_request.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Новые, изменённые и удалённые файлы копии. На диск ничего не пишется.
class ComparePage extends ConsumerStatefulWidget {
  const ComparePage({required this.presetId, super.key});

  final String presetId;

  @override
  ConsumerState<ComparePage> createState() => _ComparePageState();
}

class _ComparePageState extends ConsumerState<ComparePage> {
  var _loading = true;
  String? _errorCode;
  List<_PairRow> _rows = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      unawaited(_load());
    });
  }

  @override
  Widget build(BuildContext context) {
    final translations = context.t;
    return CupertinoPageScaffold(
      navigationBar: WindowBar(
        title: Text(translations.compare.title),
        trailing: _errorCode == null
            ? null
            : MacosButton(
                symbol: 'list.bullet.rectangle',
                semanticLabel: translations.settings.logs,
                onPressed: () => unawaited(openLogs(context)),
              ),
      ),
      child: SafeArea(
        child: _loading
            ? _Loading(label: translations.sync.scanning)
            : _errorCode != null
                ? Padding(
                    padding: AppPadding.page,
                    child: Text(
                      _errorLabel(translations, _errorCode),
                      style: TextStyle(
                        color: CupertinoColors.systemRed.resolveFrom(context),
                      ),
                    ),
                  )
                : Padding(
                    padding: AppPadding.page,
                    child: _Columns(rows: _rows),
                  ),
      ),
    );
  }

  Future<void> _load() async {
    final log = ref.read(appLogProvider);
    final presets = await ref.read(presetsProvider.future);
    Preset? preset;
    for (final item in presets) {
      if (item.id == widget.presetId) {
        preset = item;
        break;
      }
    }
    if (!mounted) {
      return;
    }
    if (preset == null) {
      setState(() {
        _loading = false;
        _errorCode = AppFailureCode.unexpected.name;
      });
      return;
    }
    final selected = preset;
    final gateway = ref.read(bookmarkGatewayProvider);
    final opened = <String>[];
    try {
      final jobs = <SyncRequest>[];
      for (final pair in selected.pairs) {
        log.info('Compare ${pair.sourceLabel} -> ${pair.destinationLabel}');
        final source = await gateway.startAccess(pair.sourceBookmark);
        final destination = await gateway.startAccess(pair.destinationBookmark);
        opened
          ..add(pair.sourceBookmark)
          ..add(pair.destinationBookmark);
        jobs.add(
          SyncRequest(
            sourcePath: source,
            destinationPath: destination,
            mode: pair.mode,
            scope: pair.scope,
          ),
        );
      }
      final payload = <Map<String, String>>[
        for (final job in jobs)
          {
            'source': job.sourcePath,
            'destination': job.destinationPath,
            'scope': job.scope.name,
          },
      ];
      final raw = await compute(comparePayload, payload);
      final failure = raw['error'];
      if (failure is String) {
        throw AppFailure(AppFailureCode.values.byName(failure));
      }
      final differences = _decodePairs(raw['pairs']);
      log.info('Compare finished');
      if (!mounted) {
        return;
      }
      setState(() {
        _rows = [
          for (var index = 0; index < selected.pairs.length; index++)
            _PairRow(
              sourceLabel: jobs[index].sourcePath,
              destinationLabel: jobs[index].destinationPath,
              mode: selected.pairs[index].mode,
              differences: differences[index],
            ),
        ];
        _loading = false;
      });
    } on AppFailure catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorCode = error.code.name;
        _loading = false;
      });
    } on Object catch (error, stackTrace) {
      log.error('Compare failed', error: error, stackTrace: stackTrace);
      if (!mounted) {
        return;
      }
      setState(() {
        _errorCode = AppFailureCode.unexpected.name;
        _loading = false;
      });
    } finally {
      for (final bookmark in opened) {
        try {
          await gateway.stopAccess(bookmark);
        } on AppFailure catch (error) {
          log.warning(
            'Could not close folder access: ${error.message ?? error.code.name}',
          );
        } on Object catch (error, stackTrace) {
          log.error(
            'Could not close folder access',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }
    }
  }
}

class _PairRow {
  const _PairRow({
    required this.sourceLabel,
    required this.destinationLabel,
    required this.mode,
    required this.differences,
  });

  final String sourceLabel;
  final String destinationLabel;
  final SyncMode mode;
  final List<FolderDifference> differences;
}

class _Loading extends StatelessWidget {
  const _Loading({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoActivityIndicator(
              radius: 16,
              color: CupertinoTheme.of(context).primaryColor,
            ),
            AppGap.h12,
            Text(label),
          ],
        ),
      );
}

class _Columns extends StatelessWidget {
  const _Columns({required this.rows});

  final List<_PairRow> rows;

  @override
  Widget build(BuildContext context) {
    final compare = context.t.compare;
    final several = rows.length > 1;
    final removedNote = rows.any(
      (row) =>
          row.mode == SyncMode.additive &&
          row.differences.any((item) => item.kind == DifferenceKind.removed),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!several && rows.isNotEmpty) ...[
          Text(
            _pairTitle(rows.first),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          AppGap.h12,
        ],
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _DiffColumn(
                  title: compare.added,
                  color: CupertinoColors.systemGreen.resolveFrom(context),
                  lines: _lines(DifferenceKind.added, several: several),
                  empty: compare.empty,
                ),
              ),
              AppGap.w12,
              Expanded(
                child: _DiffColumn(
                  title: compare.changed,
                  color: CupertinoColors.systemYellow.resolveFrom(context),
                  lines: _lines(DifferenceKind.changed, several: several),
                  empty: compare.empty,
                ),
              ),
              AppGap.w12,
              Expanded(
                child: _DiffColumn(
                  title: compare.removed,
                  color: CupertinoColors.systemRed.resolveFrom(context),
                  lines: _lines(DifferenceKind.removed, several: several),
                  empty: compare.empty,
                  note: removedNote ? compare.kept : null,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<_Line> _lines(DifferenceKind kind, {required bool several}) {
    final lines = <_Line>[];
    for (final row in rows) {
      final paths = [
        for (final difference in row.differences)
          if (difference.kind == kind) difference.relativePath,
      ];
      if (paths.isEmpty) {
        continue;
      }
      if (several) {
        lines.add(_Line.pair(_pairTitle(row)));
      }
      for (final path in paths) {
        lines.add(_Line.file(path));
      }
    }
    return lines;
  }
}

String _pairTitle(_PairRow row) =>
    '${row.sourceLabel} → ${row.destinationLabel}';

class _Line {
  const _Line.pair(this.text) : file = false;

  const _Line.file(this.text) : file = true;

  final String text;
  final bool file;
}

class _DiffColumn extends StatefulWidget {
  const _DiffColumn({
    required this.title,
    required this.color,
    required this.lines,
    required this.empty,
    this.note,
  });

  final String title;
  final Color color;
  final List<_Line> lines;
  final String empty;
  final String? note;

  @override
  State<_DiffColumn> createState() => _DiffColumnState();
}

class _DiffColumnState extends State<_DiffColumn> {
  final _across = ScrollController();
  final _down = ScrollController();

  @override
  void dispose() {
    _across.dispose();
    _down.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final secondary = CupertinoColors.secondaryLabel.resolveFrom(context);
    final files = widget.lines.where((line) => line.file).length;
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: widget.color,
                  ),
                ),
              ),
              Text('$files', style: TextStyle(color: widget.color)),
            ],
          ),
          if (widget.note != null) ...[
            AppGap.h8,
            Text(
              widget.note!,
              style: TextStyle(fontSize: 12, color: secondary),
            ),
          ],
          AppGap.h12,
          Expanded(
            child: files == 0
                ? Text(widget.empty, style: TextStyle(color: secondary))
                : LayoutBuilder(
                    builder: (context, constraints) => CupertinoScrollbar(
                      controller: _across,
                      thumbVisibility: true,
                      notificationPredicate: (notification) =>
                          notification.metrics.axis == Axis.horizontal,
                      child: SingleChildScrollView(
                        controller: _across,
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: _listWidth(context, constraints.maxWidth),
                          height: constraints.maxHeight,
                          child: CupertinoScrollbar(
                            controller: _down,
                            notificationPredicate: (notification) =>
                                notification.metrics.axis == Axis.vertical,
                            child: ListView.builder(
                              controller: _down,
                              primary: false,
                              itemCount: widget.lines.length,
                              itemBuilder: (context, index) {
                                final line = widget.lines[index];
                                return Padding(
                                  padding: AppPadding.bottom6,
                                  child: Text(
                                    line.text,
                                    softWrap: false,
                                    maxLines: 1,
                                    style: TextStyle(
                                      color: line.file ? widget.color : null,
                                      fontWeight: line.file
                                          ? FontWeight.w400
                                          : FontWeight.w600,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  double _listWidth(BuildContext context, double viewport) {
    var longest = '';
    for (final line in widget.lines) {
      if (line.text.length > longest.length) {
        longest = line.text;
      }
    }
    if (longest.isEmpty) {
      return viewport;
    }
    final painter = TextPainter(
      text: TextSpan(
        text: longest,
        style: DefaultTextStyle.of(context).style,
      ),
      textDirection: Directionality.of(context),
      maxLines: 1,
    )..layout();
    final full = painter.width + AppSpace.s16;
    return full > viewport ? full : viewport;
  }
}

List<List<FolderDifference>> _decodePairs(Object? raw) {
  if (raw is! List) {
    throw const AppFailure(AppFailureCode.unexpected);
  }
  return [
    for (final pair in raw)
      if (pair is List)
        [
          for (final line in pair)
            if (line is String) _decodeLine(line),
        ]
      else
        throw const AppFailure(AppFailureCode.unexpected),
  ];
}

FolderDifference _decodeLine(String line) {
  final tab = line.indexOf('\t');
  if (tab <= 0) {
    throw const AppFailure(AppFailureCode.unexpected);
  }
  return FolderDifference(
    kind: DifferenceKind.values.byName(line.substring(0, tab)),
    relativePath: line.substring(tab + 1),
  );
}

String _errorLabel(Translations translations, String? code) => switch (code) {
      'destinationUnavailable' => translations.errors.destinationUnavailable,
      'sameLocation' => translations.errors.sameLocation,
      'accessDenied' || 'bookmark' => translations.errors.accessDenied,
      _ => translations.sync.error,
    };
