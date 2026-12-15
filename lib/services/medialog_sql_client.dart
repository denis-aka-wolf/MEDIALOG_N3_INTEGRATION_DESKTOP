import 'dart:io';

import 'package:mssql_native/mssql_native.dart';

class MedialogSqlSettings {
  const MedialogSqlSettings({
    required this.host,
    required this.port,
    required this.database,
    required this.useWindowsAuthentication,
    this.username = '',
    this.password = '',
  });

  final String host;
  final int port;
  final String database;
  final bool useWindowsAuthentication;
  final String username;
  final String password;
}

class MedialogSqlCheckResult {
  const MedialogSqlCheckResult({
    required this.database,
    required this.serverVersion,
    required this.serverName,
  });

  final String database;
  final String serverVersion;
  final String serverName;
}

/// Проверка прямого подключения desktop-клиента к MS SQL Server MEDIALOG.
/// Запрос только читает системные свойства SQL Server.
class MedialogSqlClient {
  Future<MedialogSqlCheckResult> check(MedialogSqlSettings settings) async {
    if (!Platform.isWindows) {
      throw UnsupportedError('Подключение к MEDIALOG SQL поддерживается в Windows.');
    }
    final host = settings.host.trim();
    final database = settings.database.trim();
    if (host.isEmpty || database.isEmpty) {
      throw const FormatException('Укажите сервер и имя базы данных MEDIALOG.');
    }
    if (settings.port < 1 || settings.port > 65535) {
      throw const FormatException('Порт SQL Server должен быть от 1 до 65535.');
    }
    if (!settings.useWindowsAuthentication &&
        (settings.username.trim().isEmpty || settings.password.isEmpty)) {
      throw const FormatException('Для SQL-аутентификации укажите логин и пароль.');
    }

    MssqlConnection? connection;
    try {
      await MssqlRuntime.instance.initialize();
      connection = settings.useWindowsAuthentication
          ? await MssqlConnection.connectIntegrated(
              host: host,
              port: settings.port,
              database: database,
              applicationName: 'MEDIALOG N3 Desktop',
            )
          : await MssqlConnection.connect(
              host: host,
              port: settings.port,
              database: database,
              username: settings.username,
              password: settings.password,
              applicationName: 'MEDIALOG N3 Desktop',
            );

      final rows = await connection.queryRows('''
        SELECT
          DB_NAME() AS database_name,
          CAST(SERVERPROPERTY('ProductVersion') AS varchar(50)) AS product_version,
          CAST(SERVERPROPERTY('ServerName') AS varchar(256)) AS server_name
      ''');
      if (rows.length != 1) {
        throw const FormatException('SQL Server вернул неожиданный ответ проверки.');
      }
      final row = rows.single;
      return MedialogSqlCheckResult(
        database: row['database_name']?.toString() ?? database,
        serverVersion: row['product_version']?.toString() ?? 'неизвестно',
        serverName: row['server_name']?.toString() ?? host,
      );
    } on SocketException catch (error) {
      throw StateError('Не удалось подключиться к SQL Server: ${error.message}');
    } finally {
      if (connection != null) await connection.close();
    }
  }
}
