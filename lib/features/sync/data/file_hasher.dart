import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Считает SHA-256 файла. Хеш нужен, чтобы сверять содержимое, а не только
/// размер и дату.
abstract interface class FileHasher {
  /// Шестнадцатеричный SHA-256 файла.
  ///
  /// С [uncached] файл сначала сбрасывается на диск (`fsync`), а затем
  /// читается мимо кэша системы (`F_NOCACHE`). Так проверка записанной копии
  /// смотрит на диск, а не на то, что осталось в памяти после записи.
  Future<String> hash(String path, {bool uncached = false});
}

/// SHA-256 через CommonCrypto, он входит в macOS. Хеш на чистом Dart
/// в десятки раз медленнее диска, а CommonCrypto использует аппаратное
/// ускорение процессора.
class NativeFileHasher implements FileHasher {
  const NativeFileHasher();

  /// До этого размера файл читается прямо в главном потоке: это миллисекунды.
  /// Крупные файлы уходят в отдельный изолят, чтобы окно не замирало.
  static const inlineLimit = 4 * 1024 * 1024;

  @override
  Future<String> hash(String path, {bool uncached = false}) async {
    final size = File(path).lengthSync();
    if (size <= inlineLimit) {
      // Отдаём управление циклу событий: 5000 мелких файлов подряд
      // не должны держать интерфейс.
      await Future<void>.delayed(Duration.zero);
      return _hashFile(path, uncached);
    }
    return Isolate.run(() => _hashFile(path, uncached));
  }
}

const _chunk = 1024 * 1024;
const _contextSize = 104; // sizeof(CC_SHA256_CTX)
const _digestSize = 32;
const _readOnly = 0; // O_RDONLY
const _noCache = 48; // F_NOCACHE на macOS

final DynamicLibrary _system = DynamicLibrary.process();

final int Function(Pointer<Utf8>, int) _open = _system
    .lookupFunction<
      Int32 Function(Pointer<Utf8>, Int32),
      int Function(Pointer<Utf8>, int)
    >('open');
final int Function(int) _close = _system
    .lookupFunction<Int32 Function(Int32), int Function(int)>('close');
final int Function(int) _fsync = _system
    .lookupFunction<Int32 Function(Int32), int Function(int)>('fsync');
final int Function(int, int, int) _fcntl = _system
    .lookupFunction<
      Int32 Function(Int32, Int32, VarArgs<(Int32,)>),
      int Function(int, int, int)
    >('fcntl');
final int Function(int, Pointer<Void>, int) _read = _system
    .lookupFunction<
      IntPtr Function(Int32, Pointer<Void>, IntPtr),
      int Function(int, Pointer<Void>, int)
    >('read');
final int Function(Pointer<Void>) _shaInit = _system
    .lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>(
      'CC_SHA256_Init',
    );
final int Function(Pointer<Void>, Pointer<Void>, int) _shaUpdate = _system
    .lookupFunction<
      Int32 Function(Pointer<Void>, Pointer<Void>, Uint32),
      int Function(Pointer<Void>, Pointer<Void>, int)
    >('CC_SHA256_Update');
final int Function(Pointer<Uint8>, Pointer<Void>) _shaFinal = _system
    .lookupFunction<
      Int32 Function(Pointer<Uint8>, Pointer<Void>),
      int Function(Pointer<Uint8>, Pointer<Void>)
    >('CC_SHA256_Final');

/// Читает файл блоками и скармливает их CommonCrypto. Синхронный, поэтому
/// вызывается либо для маленьких файлов, либо из изолята.
String _hashFile(String path, bool uncached) {
  final native = path.toNativeUtf8();
  final descriptor = _open(native, _readOnly);
  calloc.free(native);
  if (descriptor < 0) {
    throw FileSystemException('Cannot open file for hashing', path);
  }
  final context = calloc<Uint8>(_contextSize).cast<Void>();
  final buffer = calloc<Uint8>(_chunk).cast<Void>();
  final digest = calloc<Uint8>(_digestSize);
  try {
    if (uncached) {
      _fsync(descriptor);
      _fcntl(descriptor, _noCache, 1);
    }
    _shaInit(context);
    while (true) {
      final count = _read(descriptor, buffer, _chunk);
      if (count < 0) {
        throw FileSystemException('Cannot read file for hashing', path);
      }
      if (count == 0) {
        break;
      }
      _shaUpdate(context, buffer, count);
    }
    _shaFinal(digest, context);
    return _hex(digest.asTypedList(_digestSize));
  } finally {
    _close(descriptor);
    calloc
      ..free(context)
      ..free(buffer)
      ..free(digest);
  }
}

String _hex(Uint8List bytes) {
  final out = StringBuffer();
  for (final byte in bytes) {
    out.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return out.toString();
}
