import 'dart:io';

import 'package:copi/core/logging/app_log.dart';
import 'package:copi/core/storage/shared_preferences_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:talker/talker.dart';

/// Ключ «скрывать пути в логах» в настройках.
const hideLogPathsKey = 'hide_log_paths';

/// По умолчанию пути скрыты: журнал часто отправляют другому человеку.
const hideLogPathsDefault = true;

/// Общий журнал сессии. В [main] подменяется тем же экземпляром, что у наблюдателя.
final talkerProvider = Provider<Talker>((ref) => Talker());

/// Файл журнала этого запуска. Пусто, если файл открыть не удалось.
final logFileProvider = Provider<File?>((ref) => null);

/// Журнал и обработка ошибок ключевых сценариев.
final appLogProvider = Provider<AppLog>(
  (ref) => AppLog(
    ref.watch(talkerProvider),
    hidePaths: () => ref.read(hideLogPathsProvider),
  ),
);

/// Скрывать ли в логах пути и оставлять только имена.
final hideLogPathsProvider = NotifierProvider<HideLogPathsController, bool>(
  HideLogPathsController.new,
);

/// Читает и сохраняет переключатель скрытия путей.
class HideLogPathsController extends Notifier<bool> {
  @override
  bool build() =>
      ref.watch(sharedPreferencesProvider).getBool(hideLogPathsKey) ??
      hideLogPathsDefault;

  Future<void> setHidden(bool hidden) async {
    state = hidden;
    await ref.read(sharedPreferencesProvider).setBool(hideLogPathsKey, hidden);
  }
}
