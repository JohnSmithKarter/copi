import 'dart:async';

import 'package:copi/core/i18n/strings.g.dart';
import 'package:copi/core/logging/talker_provider.dart';
import 'package:copi/core/presentation/macos_button.dart';
import 'package:copi/core/presentation/window_bar.dart';
import 'package:copi/core/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:talker_flutter/talker_flutter.dart';

/// Высота шапки Talker. Кнопка назад лежит поверх неё, а не в узком слоте leading.
const _talkerToolbarHeight = 60.0;

/// Кнопка «Показать файл» стоит правее кнопки назад.
const _revealButtonOffset = 48.0;

/// Журнал текущего запуска. После перезапуска экран пустой, но весь журнал
/// дублируется в файл, который открывается кнопкой рядом с «назад».
class LogsPage extends ConsumerWidget {
  const LogsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final talker = ref.watch(talkerProvider);
    final logFile = ref.watch(logFileProvider);
    return Stack(
      children: [
        Material(
          type: MaterialType.transparency,
          child: Builder(
            builder: (context) {
              final theme = Theme.of(context);
              return Theme(
                data: theme.copyWith(
                  textTheme: theme.textTheme.apply(fontFamily: appleSystemFont),
                  primaryTextTheme: theme.primaryTextTheme.apply(
                    fontFamily: appleSystemFont,
                  ),
                ),
                child: TalkerScreen(
                  talker: talker,
                  appBarTitle: '',
                  appBarLeading: const SizedBox.shrink(),
                  theme: const TalkerScreenTheme(
                    backgroundColor: Color(0x00000000),
                    cardColor: Color(0xFF2C2C2E),
                  ),
                ),
              );
            },
          ),
        ),
        // Talker принудительно выравнивает заголовок по левому краю, поэтому
        // собственный заголовок рисуем по центру поверх его шапки.
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: _talkerToolbarHeight,
          child: IgnorePointer(
            child: Center(
              child: Text(
                context.t.logs.title,
                style: const TextStyle(
                  color: Color(0xFFFFFFFF),
                  fontFamily: appleSystemFont,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
        const Positioned(
          left: windowButtonsInset,
          top: 0,
          height: _talkerToolbarHeight,
          child: Center(child: WindowBackButton()),
        ),
        if (logFile != null)
          Positioned(
            left: windowButtonsInset + _revealButtonOffset,
            top: 0,
            height: _talkerToolbarHeight,
            child: Center(
              child: MacosButton(
                symbol: 'folder',
                semanticLabel: context.t.logs.showFile,
                onPressed: () => unawaited(revealInFinder(logFile.path)),
              ),
            ),
          ),
      ],
    );
  }
}
