final _userFolder = RegExp(r'/Users/[^/\s"“”«»]+');
final _disk = RegExp(r'/Volumes/[^/\r\n"“”«»]+');

/// Убирает из текста имя пользователя и названия дисков.
///
/// Последняя страховка перед записью в файл: имена, которые попали в строку
/// мимо `AppLog.path`, всё равно не уходят из журнала.
String redactPaths(String text) => text
    .replaceAll(_userFolder, '/Users/<user>')
    .replaceAll(_disk, '/Volumes/<disk>');
