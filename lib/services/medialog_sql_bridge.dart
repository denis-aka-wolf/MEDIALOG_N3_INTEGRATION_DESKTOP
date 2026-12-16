import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Клиент JSON-lines SQL bridge. Соединение выполняется Microsoft.Data.SqlClient.
class MedialogSqlBridge {
  Process? _process;
  late StreamIterator<String> _responses;
  int _nextId = 1;

  Future<void> start() async {
    if (!Platform.isWindows) {
      throw UnsupportedError('SQL bridge поддерживается только в Windows.');
    }
    final executable = await _findExecutable();
    if (executable == null) {
      throw StateError(
        'Не найден Medialog.SqlBridge.exe. Выполните сборку Windows через scripts/build_release.ps1.',
      );
    }
    _process = await Process.start(
      executable.path,
      const [],
      mode: ProcessStartMode.normal,
      runInShell: false,
      workingDirectory: executable.parent.path,
    );
    _responses = StreamIterator<String>(
      _process!.stdout.transform(utf8.decoder).transform(const LineSplitter()),
    );
    _process!.stderr.transform(utf8.decoder).listen((_) {});
  }

  Future<File?> _findExecutable() async {
    final override = Platform.environment['MEDIALOG_SQL_BRIDGE'];
    if (override != null && override.trim().isNotEmpty) {
      final file = File(override.trim());
      if (await file.exists()) return file;
    }
    final appDirectory = File(Platform.resolvedExecutable).parent;
    final bundled = File('${appDirectory.path}\\Medialog.SqlBridge.exe');
    if (await bundled.exists()) return bundled;
    final development = File(
      '${Directory.current.path}\\tools\\sql_server_bridge\\bin\\Release\\net10.0-windows\\win-x64\\publish\\Medialog.SqlBridge.exe',
    );
    if (await development.exists()) return development;
    return null;
  }

  Future<Object?> _request(String method, Map<String, Object?> args) async {
    final process = _process;
    if (process == null) throw StateError('SQL bridge не запущен.');
    final id = _nextId++;
    process.stdin.writeln(jsonEncode({'id': id.toString(), 'method': method, 'args': args}));
    await process.stdin.flush();
    if (!await _responses.moveNext()) {
      throw StateError('SQL bridge завершил работу без ответа.');
    }
    final decoded = jsonDecode(_responses.current);
    if (decoded is! Map || decoded['id']?.toString() != id.toString()) {
      throw const FormatException('SQL bridge вернул некорректный ответ.');
    }
    if (decoded['ok'] != true) {
      throw StateError(decoded['error']?.toString() ?? 'Ошибка SQL bridge.');
    }
    return decoded['result'];
  }

  Future<void> connect({
    required String host,
    required int port,
    required String database,
    required bool windowsAuthentication,
    required String username,
    required String password,
  }) async {
    await _request('connect', {
      'host': host,
      'port': port,
      'database': database,
      'encrypt': false,
      'trustServerCertificate': true,
      'authMode': windowsAuthentication ? 'windowsCurrent' : 'sqlServer',
      if (!windowsAuthentication) 'username': username,
      if (!windowsAuthentication) 'password': password,
    });
  }

  Future<List<Map<String, Object?>>> query(String sql) async {
    final result = await _request('query', {
      'sql': sql,
      'parameters': <String, Object?>{},
    });
    if (result is! List) {
      throw const FormatException('SQL Server вернул ответ запроса в неизвестном формате.');
    }
    return result.map((row) {
      if (row is! Map) {
        throw const FormatException('SQL Server вернул строку в неизвестном формате.');
      }
      return row.map<String, Object?>(
        (key, value) => MapEntry(key.toString(), value),
      );
    }).toList(growable: false);
  }

  Future<Map<String, Object?>> queryServerInfo() async {
    final result = await _request('query', {
      'sql': '''
        SELECT
          DB_NAME() AS database_name,
          CAST(SERVERPROPERTY('ProductVersion') AS varchar(50)) AS product_version,
          CAST(SERVERPROPERTY('ServerName') AS varchar(256)) AS server_name
      ''',
      'parameters': <String, Object?>{},
    });
    if (result is! List || result.isEmpty || result.first is! Map) {
      throw const FormatException('SQL Server вернул неожиданный ответ проверки.');
    }
    return (result.first as Map).cast<String, Object?>();
  }

  Future<void> close() async {
    final process = _process;
    if (process == null) return;
    try {
      await _request('shutdown', const {});
    } finally {
      _process = null;
      await _responses.cancel();
      await process.stdin.close();
      process.kill();
    }
  }
}
