import 'dart:convert';
import 'dart:io';

import '../local_storage_service.dart';
import 'medialog_sql_bridge.dart';
import 'windows_secret_store.dart';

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
    required this.doctorCount,
    required this.certificateCount,
    required this.netrikaExchangeCount,
    required this.netrikaSemdCount,
    required this.netrikaSignatureCount,
    required this.nsiReferenceCount,
  });

  final String database;
  final String serverVersion;
  final String serverName;
  final int doctorCount;
  final int certificateCount;
  final int netrikaExchangeCount;
  final int netrikaSemdCount;
  final int netrikaSignatureCount;
  final int nsiReferenceCount;
}

class MedialogSqlSnapshot {
  const MedialogSqlSnapshot({
    required this.doctors,
    required this.certificates,
  });

  final List<Map<String, Object?>> doctors;
  final List<Map<String, Object?>> certificates;
}

/// Direct MEDIALOG SQL access through the bundled Microsoft.Data.SqlClient bridge.
class MedialogSqlClient {
  static Future<MedialogSqlSettings?> loadSavedSettings() async {
    final raw = await LocalStorageService.instance.getPreference('medialog_sql_settings');
    if (raw == null || raw.trim().isEmpty) return null;

    final value = jsonDecode(raw);
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Сохранённые настройки MEDIALOG имеют неверный формат.');
    }
    final windowsAuth = value['windowsAuth'] as bool? ?? true;
    return MedialogSqlSettings(
      host: value['host']?.toString() ?? '',
      port: int.tryParse(value['port']?.toString() ?? '') ?? 1433,
      database: value['database']?.toString() ?? '',
      useWindowsAuthentication: windowsAuth,
      username: value['username']?.toString() ?? '',
      password: windowsAuth ? '' : (await WindowsSecretStore.load() ?? ''),
    );
  }

  /// Opens a connection using the saved MEDIALOG SQL settings.
  /// The same SQL Server login must have read access to both Medialog and Netrika.
  Future<MedialogSqlBridge> openSavedConnection() async {
    final settings = await loadSavedSettings();
    if (settings == null) {
      throw StateError('Сначала настройте подключение к MEDIALOG SQL Server.');
    }
    return _connect(settings);
  }

  Future<MedialogSqlCheckResult> check(MedialogSqlSettings settings) async {
    final bridge = await _connect(settings);
    try {
      final rows = await bridge.queryServerInfo();
      final tableCounts = await bridge.query('''
        SELECT
          (SELECT COUNT_BIG(*) FROM [Medialog].[dbo].[MEDECINS]) AS doctor_count,
          (SELECT COUNT_BIG(*) FROM [Medialog].[dbo].[CRYPTO_DATA]) AS certificate_count,
          (SELECT COUNT_BIG(*) FROM [Netrika].[dbo].[MSS_DATA_TO_NETRIKA]) AS netrika_exchange_count,
          (SELECT COUNT_BIG(*) FROM [Netrika].[dbo].[MSS_SEMD_DOC]) AS netrika_semd_count,
          (SELECT COUNT_BIG(*) FROM [Netrika].[dbo].[ElectroDigSig]) AS netrika_signature_count,
          (SELECT COUNT_BIG(*) FROM [Netrika].[dbo].[NSI_INFO]) AS nsi_reference_count
      ''');
      if (tableCounts.isEmpty) {
        throw const FormatException('MEDIALOG не вернул результат проверки таблиц MEDECINS и CRYPTO_DATA.');
      }
      return MedialogSqlCheckResult(
        database: rows['database_name']?.toString() ?? settings.database,
        serverVersion: rows['product_version']?.toString() ?? 'неизвестно',
        serverName: rows['server_name']?.toString() ?? settings.host,
        doctorCount: int.tryParse(tableCounts.first['doctor_count']?.toString() ?? '') ?? 0,
        certificateCount: int.tryParse(tableCounts.first['certificate_count']?.toString() ?? '') ?? 0,
        netrikaExchangeCount: int.tryParse(tableCounts.first['netrika_exchange_count']?.toString() ?? '') ?? 0,
        netrikaSemdCount: int.tryParse(tableCounts.first['netrika_semd_count']?.toString() ?? '') ?? 0,
        netrikaSignatureCount: int.tryParse(tableCounts.first['netrika_signature_count']?.toString() ?? '') ?? 0,
        nsiReferenceCount: int.tryParse(tableCounts.first['nsi_reference_count']?.toString() ?? '') ?? 0,
      );
    } finally {
      await bridge.close();
    }
  }

  /// Reads the actual MEDIALOG source tables. SNILS values are protected with
  /// Windows DPAPI before they are persisted in the local SQLite database.
  Future<MedialogSqlSnapshot> fetchSnapshot() async {
    if (!Platform.isWindows) {
      throw UnsupportedError('Подключение к MEDIALOG SQL поддерживается в Windows.');
    }
    final settings = await loadSavedSettings();
    if (settings == null) {
      throw StateError('Сначала настройте подключение к MEDIALOG SQL Server.');
    }

    final bridge = await _connect(settings);
    try {
      final doctorRows = await bridge.query('''
        SELECT
          MEDECINS_ID,
          SURNAME_IO,
          NOM,
          PRENOM,
          SPECIALISATION,
          DATA_ROGDENIQ,
          SNILS AS SNILS_VALUE,
          SYS_SNILS AS SYS_SNILS_VALUE,
          CRT_ID,
          CRT_PROVIDER_CODE,
          CRT_ALG_ID,
          CRT_STORAGE_CODE
        FROM [Medialog].[dbo].[MEDECINS]
        ORDER BY MEDECINS_ID
      ''');

      final certificateRows = await bridge.query('''
        SELECT
          CRYPTO_DATA_ID,
          CERTIFICATE,
          OWNER,
          DATE_TO,
          DATE_FROM,
          KRN_CREATE_DATE,
          KRN_CREATE_USER_ID,
          KRN_MODIFY_DATE,
          KRN_MODIFY_USER_ID,
          KRN_CREATE_DATABASE_ID,
          KRN_MODIFY_DATABASE_ID,
          KRN_GUID,
          DOCTOR_ID,
          ACTIVE,
          FIO
        FROM [Medialog].[dbo].[CRYPTO_DATA]
        ORDER BY CRYPTO_DATA_ID
      ''');

      final protectedDoctors = <Map<String, Object?>>[];
      for (final row in doctorRows) {
        final protectedRow = Map<String, Object?>.from(row);
        protectedRow['SNILS_ENCRYPTED'] = _protectSnilsValue(row['SNILS_VALUE']);
        protectedRow['SYS_SNILS_ENCRYPTED'] = _protectSnilsValue(row['SYS_SNILS_VALUE']);
        protectedRow.remove('SNILS_VALUE');
        protectedRow.remove('SYS_SNILS_VALUE');
        protectedDoctors.add(protectedRow);
      }

      return MedialogSqlSnapshot(
        doctors: protectedDoctors,
        certificates: certificateRows,
      );
    } finally {
      await bridge.close();
    }
  }

  String? _protectSnilsValue(Object? value) {
    if (value == null || value.toString().isEmpty) return null;
    return WindowsSecretStore.protectValue(value.toString());
  }

  Future<MedialogSqlBridge> _connect(MedialogSqlSettings settings) async {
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

    final bridge = MedialogSqlBridge();
    try {
      await bridge.start();
      await bridge.connect(
        host: host,
        port: settings.port,
        database: database,
        windowsAuthentication: settings.useWindowsAuthentication,
        username: settings.username,
        password: settings.password,
      );
      return bridge;
    } catch (_) {
      await bridge.close();
      rethrow;
    }
  }
}
