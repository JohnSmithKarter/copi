import 'dart:async';

import 'package:copi/core/logging/app_failure.dart';
import 'package:copi/core/logging/talker_provider.dart';
import 'package:copi/core/storage/shared_preferences_provider.dart';
import 'package:copi/features/access/data/preferences_volume_access_repository.dart';
import 'package:copi/features/access/domain/external_volume.dart';
import 'package:copi/features/access/domain/volume_access.dart';
import 'package:copi/features/access/domain/volume_identity.dart';
import 'package:copi/features/access/presentation/folder_access_provider.dart';
import 'package:copi/features/home/presentation/directory_providers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

const volumeChannelName = 'copi/volumes';

final volumeAccessRepositoryProvider =
    Provider<PreferencesVolumeAccessRepository>(
      (ref) => PreferencesVolumeAccessRepository(
        ref.watch(sharedPreferencesProvider),
      ),
    );

/// Подключённые внешние диски и сохранённый к ним доступ.
final mountedVolumesProvider =
    AsyncNotifierProvider<VolumeAccessController, List<VolumeAccess>>(
      VolumeAccessController.new,
    );

class VolumeAccessController extends AsyncNotifier<List<VolumeAccess>> {
  @override
  Future<List<VolumeAccess>> build() async {
    ref.watch(directoryRevisionProvider);
    final subscription = const EventChannel(volumeChannelName)
        .receiveBroadcastStream()
        .listen(
          (_) => ref.invalidateSelf(),
          onError: (Object error, StackTrace stackTrace) {},
        );
    ref.onDispose(() => unawaited(subscription.cancel()));

    final gateway = ref.read(bookmarkGatewayProvider);
    final repository = ref.read(volumeAccessRepositoryProvider);
    var stored = repository.read();
    List<VolumeCandidate> mounted;
    try {
      mounted = externalVolumes(await gateway.mountedVolumes());
    } on AppFailure {
      return const [];
    }
    if (mounted.isNotEmpty) {
      ref
          .read(appLogProvider)
          .info(
            'External disks: ${mounted.map((volume) => volume.name).join(', ')}',
          );
    }
    stored = await _migrate(repository, stored, mounted);
    final volumes = <VolumeAccess>[];
    for (final volume in mounted) {
      final bookmark = stored[volumeStorageKey(volume)];
      if (bookmark == null) {
        volumes.add(
          VolumeAccess(
            name: volume.name,
            mountPath: volume.path,
            path: null,
            bookmark: null,
          ),
        );
        continue;
      }
      try {
        final path = await gateway.startAccess(bookmark, quiet: true);
        volumes.add(
          VolumeAccess(
            name: volume.name,
            mountPath: volume.path,
            path: path,
            bookmark: bookmark,
          ),
        );
      } on AppFailure catch (error) {
        ref
            .read(appLogProvider)
            .warning(
              'Stored permission for ${volume.name} was not restored: ${error.message ?? error.code.name}',
            );
        volumes.add(
          VolumeAccess(
            name: volume.name,
            mountPath: volume.path,
            path: null,
            bookmark: bookmark,
          ),
        );
      }
    }
    return volumes;
  }

  /// Старые записи лежат под путём монтирования. Переносит их под
  /// идентификатор тома, проверив, на какой том закладка указывает сейчас.
  Future<Map<String, String>> _migrate(
    PreferencesVolumeAccessRepository repository,
    Map<String, String> stored,
    List<VolumeCandidate> mounted,
  ) async {
    if (stored.keys.every((key) => key.startsWith(volumeKeyPrefix))) {
      return stored;
    }
    final gateway = ref.read(bookmarkGatewayProvider);
    final migrated = await migrateVolumeBookmarks(
      stored: stored,
      mounted: mounted,
      resolve: (bookmark) async {
        try {
          final path = await gateway.startAccess(bookmark, quiet: true);
          await gateway.stopAccess(bookmark);
          return path;
        } on AppFailure {
          return null;
        }
      },
    );
    if (!mapEquals(migrated, stored)) {
      await repository.replaceAll(migrated);
      ref
          .read(appLogProvider)
          .info('Disk permissions are now kept by disk id, not by name');
    }
    return migrated;
  }

  Future<void> grant(String mountPath) async {
    final log = ref.read(appLogProvider);
    final gateway = ref.read(bookmarkGatewayProvider);
    log.info('Permission requested for disk ${log.path(mountPath)}');
    final picked = await gateway.pickFolder(directory: mountPath);
    if (picked == null) {
      log.info('Permission cancelled for disk ${log.path(mountPath)}');
      return;
    }
    // Ключ по идентификатору тома, а не по имени, которое macOS может
    // поменять при перемонтировании.
    final volumes = externalVolumes(await gateway.mountedVolumes());
    final volume = volumes.where((item) => item.path == mountPath).firstOrNull;
    await ref
        .read(volumeAccessRepositoryProvider)
        .save(
          volume == null ? mountPath : volumeStorageKey(volume),
          picked.bookmark,
        );
    await gateway.startAccess(picked.bookmark);
    log.info('Permission granted for disk ${log.path(mountPath)}');
    ref.invalidateSelf();
  }
}
