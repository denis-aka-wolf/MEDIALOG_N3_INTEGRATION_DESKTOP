import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Защищённое хранилище секретов текущего пользователя Windows (DPAPI).
class WindowsSecretStore {
  WindowsSecretStore._();

  static final DynamicLibrary _crypt32 = DynamicLibrary.open('crypt32.dll');
  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');

  static final _protect = _crypt32.lookupFunction<
      _CryptProtectDataNative, _CryptProtectDataDart>('CryptProtectData');
  static final _unprotect = _crypt32.lookupFunction<
      _CryptUnprotectDataNative, _CryptUnprotectDataDart>('CryptUnprotectData');
  static final _localFree = _kernel32.lookupFunction<
      _LocalFreeNative, _LocalFreeDart>('LocalFree');

  static Future<File> _file() async {
    if (!Platform.isWindows) {
      throw UnsupportedError('Защищённое хранение пароля доступно только в Windows.');
    }
    final appData = Platform.environment['APPDATA'];
    if (appData == null || appData.isEmpty) {
      throw StateError('Не удалось определить APPDATA для хранения пароля.');
    }
    final directory = Directory('$appData\\MedialogN3');
    await directory.create(recursive: true);
    return File('${directory.path}\\medialog_sql_password.dpapi');
  }

  /// Protects a value in memory with DPAPI for the current Windows user.
  /// The enc:v1 value can safely be persisted in the local SQLite database.
  static String protectValue(String value) {
    if (!Platform.isWindows) {
      throw UnsupportedError('DPAPI доступен только в Windows.');
    }
    final bytes = Uint8List.fromList(utf8.encode(value));
    final input = calloc<_DataBlob>();
    final output = calloc<_DataBlob>();
    final inputBytes = calloc<Uint8>(bytes.length);
    try {
      inputBytes.asTypedList(bytes.length).setAll(0, bytes);
      input.ref..cbData = bytes.length..pbData = inputBytes;
      if (_protect(input, nullptr, nullptr, nullptr, nullptr, 1, output) == 0) {
        throw StateError('CryptProtectData: ${_lastError()}');
      }
      final encrypted = Uint8List.fromList(
        output.ref.pbData.asTypedList(output.ref.cbData),
      );
      return 'enc:v1:${base64Encode(encrypted)}';
    } finally {
      bytes.fillRange(0, bytes.length, 0);
      inputBytes.asTypedList(bytes.length).fillRange(0, bytes.length, 0);
      if (output.ref.pbData != nullptr) _localFree(output.ref.pbData.cast());
      calloc.free(inputBytes);
      calloc.free(input);
      calloc.free(output);
    }
  }

  static Future<void> save(String value) async {
    final bytes = Uint8List.fromList(utf8.encode(value));
    final input = calloc<_DataBlob>();
    final output = calloc<_DataBlob>();
    final inputBytes = calloc<Uint8>(bytes.length);
    try {
      inputBytes.asTypedList(bytes.length).setAll(0, bytes);
      input.ref..cbData = bytes.length..pbData = inputBytes;
      if (_protect(input, nullptr, nullptr, nullptr, nullptr, 1, output) == 0) {
        throw StateError('CryptProtectData: ${_lastError()}');
      }
      final encrypted = Uint8List.fromList(
        output.ref.pbData.asTypedList(output.ref.cbData),
      );
      final file = await _file();
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsBytes(encrypted, flush: true);
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
    } finally {
      if (output.ref.pbData != nullptr) _localFree(output.ref.pbData.cast());
      calloc.free(inputBytes);
      calloc.free(input);
      calloc.free(output);
    }
  }

  static Future<String?> load() async {
    final file = await _file();
    if (!await file.exists()) return null;
    final encrypted = await file.readAsBytes();
    final input = calloc<_DataBlob>();
    final output = calloc<_DataBlob>();
    final inputBytes = calloc<Uint8>(encrypted.length);
    try {
      inputBytes.asTypedList(encrypted.length).setAll(0, encrypted);
      input.ref..cbData = encrypted.length..pbData = inputBytes;
      if (_unprotect(input, nullptr, nullptr, nullptr, nullptr, 1, output) == 0) {
        throw StateError('CryptUnprotectData: ${_lastError()}');
      }
      return utf8.decode(output.ref.pbData.asTypedList(output.ref.cbData));
    } finally {
      if (output.ref.pbData != nullptr) _localFree(output.ref.pbData.cast());
      calloc.free(inputBytes);
      calloc.free(input);
      calloc.free(output);
    }
  }

  static Future<void> clear() async {
    final file = await _file();
    if (await file.exists()) await file.delete();
  }

  static int _lastError() => _kernel32
      .lookupFunction<Uint32 Function(), int Function()>('GetLastError')();
}

final class _DataBlob extends Struct {
  @Uint32()
  external int cbData;
  external Pointer<Uint8> pbData;
}

typedef _CryptProtectDataNative = Int32 Function(
  Pointer<_DataBlob>, Pointer<Utf16>, Pointer<_DataBlob>,
  Pointer<Void>, Pointer<Void>, Uint32, Pointer<_DataBlob>);
typedef _CryptProtectDataDart = int Function(
  Pointer<_DataBlob>, Pointer<Utf16>, Pointer<_DataBlob>,
  Pointer<Void>, Pointer<Void>, int, Pointer<_DataBlob>);
typedef _CryptUnprotectDataNative = Int32 Function(
  Pointer<_DataBlob>, Pointer<Pointer<Utf16>>, Pointer<_DataBlob>,
  Pointer<Void>, Pointer<Void>, Uint32, Pointer<_DataBlob>);
typedef _CryptUnprotectDataDart = int Function(
  Pointer<_DataBlob>, Pointer<Pointer<Utf16>>, Pointer<_DataBlob>,
  Pointer<Void>, Pointer<Void>, int, Pointer<_DataBlob>);
typedef _LocalFreeNative = Pointer<Void> Function(Pointer<Void>);
typedef _LocalFreeDart = Pointer<Void> Function(Pointer<Void>);
