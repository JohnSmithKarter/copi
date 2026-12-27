import 'dart:io';
import 'dart:ui';

import 'package:copi/core/app.dart';
import 'package:copi/core/i18n/strings.g.dart';
import 'package:copi/core/l10n/locale_resolution.dart';
import 'package:copi/core/logging/file_log_observer.dart';
import 'package:copi/core/logging/log_file.dart';
import 'package:copi/core/logging/talker_provider.dart';
import 'package:copi/core/storage/shared_preferences_provider.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:talker/talker.dart';
import 'package:talker_riverpod_logger/talker_riverpod_logger.dart';

/// Сколько записей держит экран логов. Копия из тысяч файлов пишет по строке
/// на файл, а полный журнал остаётся в файле.
const _historyLimit = 10000;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final preferences = await SharedPreferences.getInstance();
  final logFile = await _openLogFile();
  final talker = Talker(
    observer: logFile == null
        ? null
        : FileLogObserver(
            logFile,
            hidePaths: () =>
                preferences.getBool(hideLogPathsKey) ?? hideLogPathsDefault,
          ),
    settings: TalkerSettings(maxHistoryItems: _historyLimit),
  );
  await _logRunHeader(talker, preferences, hasFile: logFile != null);
  final stored = preferences.getString(localeStorageKey);
  final resolved = resolveInitialLocale(
    stored: stored,
    systemLanguageCode: PlatformDispatcher.instance.locale.languageCode,
  );
  if (stored == null) {
    await preferences.setString(localeStorageKey, resolved);
  }
  LocaleSettings.setLocaleSync(resolved == 'ru' ? AppLocale.ru : AppLocale.en);
  runApp(
    ProviderScope(
      observers: [
        TalkerRiverpodObserver(
          talker: talker,
          settings: const TalkerRiverpodLoggerSettings(
            printStateFullData: false,
          ),
        ),
      ],
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        talkerProvider.overrideWithValue(talker),
        logFileProvider.overrideWithValue(logFile?.file),
      ],
      child: const CopiApp(),
    ),
  );
}

Future<LogFile?> _openLogFile() async {
  try {
    final support = await getApplicationSupportDirectory();
    return LogFile.open(Directory(p.join(support.path, 'logs')));
  } on Object {
    // Без файла журнал остаётся в памяти. Приложение от этого не страдает.
    return null;
  }
}

/// Первые строки каждого запуска: по ним видно, на чём и как всё шло.
Future<void> _logRunHeader(
  Talker talker,
  SharedPreferences preferences, {
  required bool hasFile,
}) async {
  var version = 'unknown';
  try {
    final info = await PackageInfo.fromPlatform();
    version = '${info.version}+${info.buildNumber}';
  } on Object {
    // Версия нужна журналу, но не приложению.
  }
  talker.info(
    'Application started: copi $version, '
    '${Platform.operatingSystem} ${Platform.operatingSystemVersion}, '
    'system language ${PlatformDispatcher.instance.locale.languageCode}, '
    'paths hidden in the log file: '
    '${preferences.getBool(hideLogPathsKey) ?? hideLogPathsDefault}, '
    'log file: ${hasFile ? 'on' : 'unavailable'}',
  );
}
