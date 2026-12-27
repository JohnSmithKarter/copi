import 'package:copi/core/i18n/strings.g.dart';
import 'package:copi/features/sync/domain/deletion_notice.dart';
import 'package:cupertino_ui/cupertino_ui.dart';

/// Вопрос перед зеркалом «Только содержимое»: файлов, которых нет
/// в источнике, в выбранной папке будет удалено столько-то.
Future<bool> showDeletionDialog(
  BuildContext context, {
  required DeletionNotice notice,
}) async {
  final confirmed = await showCupertinoDialog<bool>(
    context: context,
    builder: (context) {
      final sync = context.t.sync;
      return CupertinoAlertDialog(
        title: Text(sync.deleteTitle),
        content: Text(
          sync.deleteBody(
            count: notice.fileCount,
            path: notice.destinationPath,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context, false),
            child: Text(sync.cancel),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(context, true),
            child: Text(sync.deleteConfirm),
          ),
        ],
      );
    },
  );
  return confirmed ?? false;
}
