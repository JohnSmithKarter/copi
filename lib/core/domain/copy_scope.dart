import 'package:path/path.dart' as p;

/// Куда ляжет источник: сама папка или только её содержимое.
enum CopyScope {
  /// Папка источника создаётся внутри назначения под своим именем.
  folder,

  /// Файлы и папки из источника ложатся прямо в назначение.
  contents,
}

/// Путь, в который попадёт источник.
String copyDestination({
  required String sourcePath,
  required String destinationPath,
  required CopyScope scope,
}) =>
    scope == CopyScope.contents
        ? destinationPath
        : p.join(destinationPath, p.basename(sourcePath));
