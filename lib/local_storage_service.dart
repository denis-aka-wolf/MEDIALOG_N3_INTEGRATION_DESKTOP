import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class LocalStorageService {
  LocalStorageService._();
  static final LocalStorageService instance = LocalStorageService._();
  static const _databaseName = 'medialog_n3.sqlite';
  static const _schemaVersion = 4;
  Database? _database;
  String? _directoryPath;
  String? _configurationPath;
  bool _initialized = false;
  bool usedFallbackDirectory = false;

  String? get directoryPath => _directoryPath;
  String? get databasePath => _directoryPath == null ? null : p.join(_directoryPath!, _databaseName);
  bool get isInitialized => _initialized;
  Database get database {
    final db = _database;
    if (!_initialized || db == null || !db.isOpen) {
      throw StateError('Локальная база данных не открыта.');
    }
    return db;
  }

  Future<void> initialize() async {
    if (_initialized) return;
    if (!Platform.isWindows && !Platform.isLinux && !Platform.isMacOS) {
      throw UnsupportedError('Локальное хранилище поддерживает Windows, Linux и macOS.');
    }
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final executableDirectory = p.dirname(Platform.resolvedExecutable);
    final appData = Platform.environment['APPDATA'] ??
        Platform.environment['LOCALAPPDATA'] ??
        Platform.environment['HOME'] ?? Directory.systemTemp.path;
    final configDirectory = Directory(p.join(appData, 'MedialogN3'));
    await configDirectory.create(recursive: true);
    _configurationPath = p.join(configDirectory.path, 'storage_config.json');
    String? configuredDirectory;
    final configFile = File(_configurationPath!);
    if (await configFile.exists()) {
      try {
        final decoded = jsonDecode(await configFile.readAsString());
        if (decoded is Map<String, dynamic>) configuredDirectory = decoded['dataDirectory'] as String?;
      } catch (_) {}
    }
    final preferredDirectory = configuredDirectory?.trim().isNotEmpty == true
        ? configuredDirectory! : p.join(executableDirectory, 'data');
    try {
      await _openAt(preferredDirectory);
    } catch (_) {
      // Каталог рядом с EXE может быть недоступен для записи (например, Program Files).
      final fallbackDirectory = p.join(configDirectory.path, 'data');
      await _openAt(fallbackDirectory);
      usedFallbackDirectory = true;
      await _saveConfiguration(fallbackDirectory);
    }
    _initialized = true;
  }

  Future<void> _openAt(String directoryPath) async {
    final directory = Directory(directoryPath);
    await directory.create(recursive: true);
    _database = await openDatabase(
      p.join(directory.path, _databaseName),
      version: _schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
        await db.execute('PRAGMA journal_mode = WAL');
        await db.execute('PRAGMA synchronous = FULL');
        await db.execute('PRAGMA busy_timeout = 5000');
      },
      onCreate: _createSchema,
      onUpgrade: _upgradeSchema,
    );
    _directoryPath = directory.path;
  }

  Future<void> _createSchema(Database db, int version) async {
    await db.execute('''CREATE TABLE doctors (
      medecins_id INTEGER PRIMARY KEY, surname_io TEXT, nom TEXT, prenom TEXT,
      specialisation TEXT, date_rogdeniq TEXT, snils_encrypted TEXT, sys_snils_encrypted TEXT,
      crt_id TEXT, crt_provider_code TEXT, crt_alg_id TEXT, crt_storage_code TEXT,
      source_updated_at TEXT, synced_at TEXT NOT NULL, source_present INTEGER NOT NULL DEFAULT 1)''');
    await db.execute('''CREATE TABLE doctor_certificates (
      crypto_data_id INTEGER PRIMARY KEY, certificate TEXT, owner TEXT, date_to TEXT,
      date_from TEXT, krn_create_date TEXT, krn_create_user_id INTEGER,
      krn_modify_date TEXT, krn_modify_user_id INTEGER, krn_create_database_id INTEGER,
      krn_modify_database_id INTEGER, krn_guid TEXT, doctor_id INTEGER NOT NULL,
      active INTEGER NOT NULL DEFAULT 0, fio TEXT, synced_at TEXT NOT NULL, source_present INTEGER NOT NULL DEFAULT 1,
      FOREIGN KEY (doctor_id) REFERENCES doctors(medecins_id) ON DELETE CASCADE)''');
    await db.execute('CREATE INDEX idx_doctor_certificates_doctor ON doctor_certificates(doctor_id)');
    await db.execute('CREATE INDEX idx_doctor_certificates_certificate ON doctor_certificates(certificate)');
    await db.execute('''CREATE TABLE crypto_certificates (
      id INTEGER PRIMARY KEY AUTOINCREMENT, thumbprint TEXT NOT NULL UNIQUE,
      serial_number TEXT, subject TEXT, issuer TEXT, valid_from TEXT, valid_to TEXT,
      has_private_key INTEGER NOT NULL DEFAULT 0, date_range_valid INTEGER NOT NULL DEFAULT 0,
      is_ready_for_signing INTEGER NOT NULL DEFAULT 0, provider TEXT, container_name TEXT,
      revoked INTEGER, checked_at TEXT NOT NULL, source TEXT NOT NULL,
      source_present INTEGER NOT NULL DEFAULT 1)''');
    await db.execute('CREATE TABLE sync_state (key TEXT PRIMARY KEY, value TEXT, updated_at TEXT NOT NULL)');
    await db.execute('''CREATE TABLE sync_history (
      id INTEGER PRIMARY KEY AUTOINCREMENT, source TEXT NOT NULL, started_at TEXT NOT NULL,
      completed_at TEXT, status TEXT NOT NULL, records_read INTEGER NOT NULL DEFAULT 0,
      records_changed INTEGER NOT NULL DEFAULT 0, error TEXT)''');
    await db.execute('''CREATE TABLE operation_queue (
      id INTEGER PRIMARY KEY AUTOINCREMENT, operation_type TEXT NOT NULL,
      entity_type TEXT NOT NULL, entity_id TEXT NOT NULL, payload_json TEXT NOT NULL,
      created_at TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'pending',
      attempts INTEGER NOT NULL DEFAULT 0, last_error TEXT)''');
    await db.execute('''CREATE TABLE operation_log (
      id INTEGER PRIMARY KEY AUTOINCREMENT, occurred_at TEXT NOT NULL,
      operation_type TEXT NOT NULL, entity_type TEXT, entity_id TEXT,
      result TEXT NOT NULL, details TEXT)''');
    await db.execute('CREATE TABLE app_preferences (key TEXT PRIMARY KEY, value_json TEXT NOT NULL, updated_at TEXT NOT NULL)');
  }

  Future<void> _upgradeSchema(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 3) {
      final doctorColumns = await db.rawQuery('PRAGMA table_info(doctors)');
      final doctorNames = doctorColumns.map((row) => row['name']).toSet();

      // Старые значения SNILS не переименовываем в *_encrypted: это мог бы
      // быть открытый текст. Удаляем их при миграции, пока не настроено шифрование.
      if (doctorNames.contains('snils')) {
        await db.execute('ALTER TABLE doctors DROP COLUMN snils');
      }
      if (doctorNames.contains('sys_snils')) {
        await db.execute('ALTER TABLE doctors DROP COLUMN sys_snils');
      }
      if (!doctorNames.contains('snils_encrypted')) {
        await db.execute('ALTER TABLE doctors ADD COLUMN snils_encrypted TEXT');
      }
      if (!doctorNames.contains('sys_snils_encrypted')) {
        await db.execute('ALTER TABLE doctors ADD COLUMN sys_snils_encrypted TEXT');
      }
      // Очистить значения, которые прежняя версия могла ошибочно переименовать
      // из открытого SNILS в поле с суффиксом encrypted.
      await db.execute("UPDATE doctors SET snils_encrypted = NULL WHERE snils_encrypted IS NOT NULL AND snils_encrypted NOT LIKE 'enc:v1:%'");
      await db.execute("UPDATE doctors SET sys_snils_encrypted = NULL WHERE sys_snils_encrypted IS NOT NULL AND sys_snils_encrypted NOT LIKE 'enc:v1:%'");
      if (!doctorNames.contains('source_present')) {
        await db.execute('ALTER TABLE doctors ADD COLUMN source_present INTEGER NOT NULL DEFAULT 1');
      }

      final certificateColumns = await db.rawQuery('PRAGMA table_info(doctor_certificates)');
      if (!certificateColumns.any((row) => row['name'] == 'source_present')) {
        await db.execute('ALTER TABLE doctor_certificates ADD COLUMN source_present INTEGER NOT NULL DEFAULT 1');
      }
    }
    if (oldVersion < 4) {
      final cryptoColumns = await db.rawQuery('PRAGMA table_info(crypto_certificates)');
      final cryptoNames = cryptoColumns.map((row) => row['name']).toSet();
      if (!cryptoNames.contains('date_range_valid')) {
        await db.execute('ALTER TABLE crypto_certificates ADD COLUMN date_range_valid INTEGER NOT NULL DEFAULT 0');
      }
      if (!cryptoNames.contains('is_ready_for_signing')) {
        await db.execute('ALTER TABLE crypto_certificates ADD COLUMN is_ready_for_signing INTEGER NOT NULL DEFAULT 0');
      }
      if (!cryptoNames.contains('source_present')) {
        await db.execute('ALTER TABLE crypto_certificates ADD COLUMN source_present INTEGER NOT NULL DEFAULT 1');
      }
    }
    // Последующие изменения структуры добавляются отдельными миграциями.
  }

  Future<void> changeDirectory(String newDirectoryPath) async {
    if (!_initialized) await initialize();
    if (newDirectoryPath.trim().isEmpty) throw ArgumentError('Не указан каталог хранения.');
    final targetDirectory = Directory(newDirectoryPath.trim());
    await targetDirectory.create(recursive: true);
    final currentPath = databasePath!;
    final targetPath = p.join(targetDirectory.path, _databaseName);
    if (p.equals(p.normalize(currentPath), p.normalize(targetPath))) return;
    final targetFile = File(targetPath);
    if (await targetFile.exists()) {
      throw StateError(
        'В выбранном каталоге уже есть база $_databaseName. Выберите пустой каталог, чтобы случайно не переключиться на другие данные.',
      );
    }
    final currentFile = File(currentPath);
    final currentDb = _database;
    if (currentDb != null && currentDb.isOpen) {
      await currentDb.rawQuery('PRAGMA wal_checkpoint(FULL)');
      await currentDb.close();
      _database = null;
    }
    try {
      if (await currentFile.exists()) {
        await currentFile.copy(targetPath);
      }
      await _openAt(targetDirectory.path);
      await _saveConfiguration(targetDirectory.path);
      _directoryPath = targetDirectory.path;
    } catch (_) {
      final failedDatabase = _database;
      if (failedDatabase != null && failedDatabase.isOpen) {
        await failedDatabase.close();
      }
      _database = null;
      if (await currentFile.exists()) await _openAt(p.dirname(currentPath));
      rethrow;
    }
  }

  Future<void> _saveConfiguration(String directoryPath) async {
    final file = File(_configurationPath!);
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode({'dataDirectory': directoryPath}), flush: true);
  }

  Future<void> close() async {
    final db = _database;
    if (db != null && db.isOpen) await db.close();
    _database = null;
  }

  Future<String?> getPreference(String key) async {
    final db = _database;
    if (db == null || !db.isOpen) return null;
    final rows = await db.query('app_preferences', columns: ['value_json'],
      where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['value_json'] as String?;
  }

  Future<void> setPreference(String key, String value) async {
    final db = _database;
    if (db == null || !db.isOpen) throw StateError('Локальная база данных не открыта.');
    await db.insert('app_preferences', {
      'key': key,
      'value_json': value,
      'updated_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

}
