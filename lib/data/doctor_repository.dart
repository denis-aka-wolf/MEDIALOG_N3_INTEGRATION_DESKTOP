import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class DoctorRecord {
  const DoctorRecord({
    required this.id,
    this.surnameIo,
    this.lastName,
    this.firstName,
    this.specialisation,
    this.birthDate,
    this.encryptedSnils,
    this.encryptedSysSnils,
    this.crtId,
    this.crtProviderCode,
    this.crtAlgorithmId,
    this.crtStorageCode,
    this.sourcePresent = true,
    this.certificateCount = 0,
    this.activeCertificateCount = 0,
    this.nearestCertificateExpiry,
  });

  final int id;
  final String? surnameIo;
  final String? lastName;
  final String? firstName;
  final String? specialisation;
  final String? birthDate;
  final String? encryptedSnils;
  final String? encryptedSysSnils;
  final String? crtId;
  final String? crtProviderCode;
  final String? crtAlgorithmId;
  final String? crtStorageCode;
  final bool sourcePresent;
  final int certificateCount;
  final int activeCertificateCount;
  final String? nearestCertificateExpiry;

  factory DoctorRecord.fromMap(Map<String, Object?> row) => DoctorRecord(
    id: row['medecins_id'] as int,
    surnameIo: row['surname_io'] as String?,
    lastName: row['nom'] as String?,
    firstName: row['prenom'] as String?,
    specialisation: row['specialisation'] as String?,
    birthDate: row['date_rogdeniq'] as String?,
    encryptedSnils: row['snils_encrypted'] as String?,
    encryptedSysSnils: row['sys_snils_encrypted'] as String?,
    crtId: row['crt_id'] as String?,
    crtProviderCode: row['crt_provider_code'] as String?,
    crtAlgorithmId: row['crt_alg_id'] as String?,
    crtStorageCode: row['crt_storage_code'] as String?,
    sourcePresent: (row['source_present'] as int? ?? 1) == 1,
    certificateCount: row['certificate_count'] as int? ?? 0,
    activeCertificateCount: row['active_certificate_count'] as int? ?? 0,
    nearestCertificateExpiry: row['nearest_certificate_expiry'] as String?,
  );
}

class DoctorCertificateRecord {
  const DoctorCertificateRecord({
    required this.id,
    required this.doctorId,
    this.certificate,
    this.owner,
    this.validTo,
    this.validFrom,
    this.createdAt,
    this.createdBy,
    this.modifiedAt,
    this.modifiedBy,
    this.createDatabaseId,
    this.modifyDatabaseId,
    this.guid,
    this.active = false,
    this.fio,
    this.sourcePresent = true,
  });

  final int id;
  final int doctorId;
  final String? certificate;
  final String? owner;
  final String? validTo;
  final String? validFrom;
  final String? createdAt;
  final int? createdBy;
  final String? modifiedAt;
  final int? modifiedBy;
  final int? createDatabaseId;
  final int? modifyDatabaseId;
  final String? guid;
  final bool active;
  final String? fio;
  final bool sourcePresent;

  factory DoctorCertificateRecord.fromMap(Map<String, Object?> row) => DoctorCertificateRecord(
    id: row['crypto_data_id'] as int,
    doctorId: row['doctor_id'] as int,
    certificate: row['certificate'] as String?,
    owner: row['owner'] as String?,
    validTo: row['date_to'] as String?,
    validFrom: row['date_from'] as String?,
    createdAt: row['krn_create_date'] as String?,
    createdBy: row['krn_create_user_id'] as int?,
    modifiedAt: row['krn_modify_date'] as String?,
    modifiedBy: row['krn_modify_user_id'] as int?,
    createDatabaseId: row['krn_create_database_id'] as int?,
    modifyDatabaseId: row['krn_modify_database_id'] as int?,
    guid: row['krn_guid'] as String?,
    active: (row['active'] as int? ?? 0) == 1,
    fio: row['fio'] as String?,
    sourcePresent: (row['source_present'] as int? ?? 1) == 1,
  );
}

class MedialogSnapshotResult {
  const MedialogSnapshotResult({
    required this.doctorsReceived,
    required this.certificatesReceived,
    required this.cryptoCertificatesReceived,
    required this.syncedAt,
  });
  final int doctorsReceived;
  final int certificatesReceived;
  final int cryptoCertificatesReceived;
  final DateTime syncedAt;
}

class CryptoProCertificateMatch {
  const CryptoProCertificateMatch({
    required this.thumbprint,
    required this.serialNumber,
    required this.subject,
    required this.issuer,
    required this.validFrom,
    required this.validTo,
    required this.hasPrivateKey,
    required this.dateRangeValid,
    required this.isReadyForSigning,
    required this.matchType,
  });
  final String thumbprint;
  final String? serialNumber;
  final String? subject;
  final String? issuer;
  final String? validFrom;
  final String? validTo;
  final bool hasPrivateKey;
  final bool dateRangeValid;
  final bool isReadyForSigning;
  final String matchType;
}

/// SQLite repository for the local projection of Medialog MEDECINS and CRYPTO_DATA.
///
/// This class accepts only already-protected SNILS values. It deliberately does
/// not implement SQL Server connectivity or cryptography.
class DoctorRepository {
  DoctorRepository(this._database);
  final Database _database;

  Future<int> countDoctors({bool includeMissingAtSource = false}) async {
    final rows = await _database.rawQuery(
      'SELECT COUNT(*) AS total FROM doctors ${includeMissingAtSource ? '' : 'WHERE source_present = 1'}',
    );
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<List<DoctorRecord>> searchDoctors({
    String query = '',
    int limit = 100,
    int offset = 0,
    bool includeMissingAtSource = false,
  }) async {
    final normalized = query.trim();
    final pattern = '%$normalized%';
    final rows = await _database.rawQuery('''
      SELECT d.*,
        COUNT(c.crypto_data_id) AS certificate_count,
        SUM(CASE WHEN c.active = 1 AND c.source_present = 1 THEN 1 ELSE 0 END) AS active_certificate_count,
        MIN(CASE WHEN c.active = 1 AND c.source_present = 1 THEN c.date_to END) AS nearest_certificate_expiry
      FROM doctors d
      LEFT JOIN doctor_certificates c ON c.doctor_id = d.medecins_id
      WHERE (? = 1 OR d.source_present = 1)
        AND (? = '' OR COALESCE(d.surname_io, '') LIKE ?
          OR COALESCE(d.nom, '') LIKE ? OR COALESCE(d.prenom, '') LIKE ?
          OR COALESCE(d.specialisation, '') LIKE ? OR CAST(d.medecins_id AS TEXT) LIKE ?)
      GROUP BY d.medecins_id
      ORDER BY COALESCE(d.surname_io, d.nom, '') COLLATE NOCASE, d.medecins_id
      LIMIT ? OFFSET ?
    ''', [
      includeMissingAtSource ? 1 : 0,
      normalized, pattern, pattern, pattern, pattern, pattern,
      limit.clamp(1, 500), offset < 0 ? 0 : offset,
    ]);
    return rows.map(DoctorRecord.fromMap).toList(growable: false);
  }

  Future<DoctorRecord?> getDoctor(int doctorId) async {
    final rows = await _database.rawQuery('''
      SELECT d.*,
        COUNT(c.crypto_data_id) AS certificate_count,
        SUM(CASE WHEN c.active = 1 AND c.source_present = 1 THEN 1 ELSE 0 END) AS active_certificate_count,
        MIN(CASE WHEN c.active = 1 AND c.source_present = 1 THEN c.date_to END) AS nearest_certificate_expiry
      FROM doctors d LEFT JOIN doctor_certificates c ON c.doctor_id = d.medecins_id
      WHERE d.medecins_id = ? GROUP BY d.medecins_id
    ''', [doctorId]);
    return rows.isEmpty ? null : DoctorRecord.fromMap(rows.first);
  }

  Future<List<DoctorCertificateRecord>> getCertificates(int doctorId, {bool includeMissingAtSource = true}) async {
    final rows = await _database.query(
      'doctor_certificates',
      where: 'doctor_id = ? AND (? = 1 OR source_present = 1)',
      whereArgs: [doctorId, includeMissingAtSource ? 1 : 0],
      orderBy: 'active DESC, date_to DESC, crypto_data_id DESC',
    );
    return rows.map(DoctorCertificateRecord.fromMap).toList(growable: false);
  }

  /// Atomically applies a complete source snapshot. Missing source rows are
  /// marked, not physically deleted, so historical relationships remain visible.
  Future<MedialogSnapshotResult> applySnapshot({
    required List<Map<String, Object?>> doctors,
    required List<Map<String, Object?>> certificates,
    List<Map<String, Object?>> cryptoCertificates = const [],
  }) async {
    final now = DateTime.now().toUtc();
    final stamp = now.toIso8601String();
    final syncId = await _database.insert('sync_history', {
      'source': 'medialog_integration',
      'started_at': stamp,
      'status': 'running',
      'records_read': doctors.length + certificates.length + cryptoCertificates.length,
    });

    try {
      await _database.transaction((txn) async {
        await txn.update('doctors', {'source_present': 0});
        await txn.update('doctor_certificates', {'source_present': 0});

        for (final row in doctors) {
          final id = _requiredInt(row, 'MEDECINS_ID');
          final encryptedSnils = _encryptedSnilsValue(row, 'SNILS_ENCRYPTED');
          final encryptedSysSnils = _encryptedSnilsValue(row, 'SYS_SNILS_ENCRYPTED');
          await txn.rawInsert('''
            INSERT INTO doctors (
              medecins_id, surname_io, nom, prenom, specialisation, date_rogdeniq,
              snils_encrypted, sys_snils_encrypted, crt_id, crt_provider_code,
              crt_alg_id, crt_storage_code, source_updated_at, synced_at, source_present
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1)
            ON CONFLICT(medecins_id) DO UPDATE SET
              surname_io=excluded.surname_io, nom=excluded.nom, prenom=excluded.prenom,
              specialisation=excluded.specialisation, date_rogdeniq=excluded.date_rogdeniq,
              snils_encrypted=excluded.snils_encrypted, sys_snils_encrypted=excluded.sys_snils_encrypted,
              crt_id=excluded.crt_id, crt_provider_code=excluded.crt_provider_code,
              crt_alg_id=excluded.crt_alg_id, crt_storage_code=excluded.crt_storage_code,
              source_updated_at=excluded.source_updated_at, synced_at=excluded.synced_at,
              source_present=1
          ''', [
            id, row['SURNAME_IO'], row['NOM'], row['PRENOM'], row['SPECIALISATION'],
            _dateValue(row['DATA_ROGDENIQ']),
            encryptedSnils, encryptedSysSnils,
            _stringValue(row['CRT_ID']), _stringValue(row['CRT_PROVIDER_CODE']),
            _stringValue(row['CRT_ALG_ID']), _stringValue(row['CRT_STORAGE_CODE']),
            _dateValue(row['SOURCE_UPDATED_AT']), stamp,
          ]);
        }

        for (final row in certificates) {
          final id = _requiredInt(row, 'CRYPTO_DATA_ID');
          final doctorId = _requiredInt(row, 'DOCTOR_ID');
          await txn.rawInsert('''
            INSERT INTO doctor_certificates (
              crypto_data_id, certificate, owner, date_to, date_from, krn_create_date,
              krn_create_user_id, krn_modify_date, krn_modify_user_id,
              krn_create_database_id, krn_modify_database_id, krn_guid, doctor_id,
              active, fio, synced_at, source_present
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1)
            ON CONFLICT(crypto_data_id) DO UPDATE SET
              certificate=excluded.certificate, owner=excluded.owner,
              date_to=excluded.date_to, date_from=excluded.date_from,
              krn_create_date=excluded.krn_create_date,
              krn_create_user_id=excluded.krn_create_user_id,
              krn_modify_date=excluded.krn_modify_date,
              krn_modify_user_id=excluded.krn_modify_user_id,
              krn_create_database_id=excluded.krn_create_database_id,
              krn_modify_database_id=excluded.krn_modify_database_id,
              krn_guid=excluded.krn_guid, doctor_id=excluded.doctor_id,
              active=excluded.active, fio=excluded.fio, synced_at=excluded.synced_at,
              source_present=1
          ''', [
            id, row['CERTIFICATE'], row['OWNER'], _dateValue(row['DATE_TO']),
            _dateValue(row['DATE_FROM']), _dateValue(row['KRN_CREATE_DATE']),
            _intValue(row['KRN_CREATE_USER_ID']), _dateValue(row['KRN_MODIFY_DATE']),
            _intValue(row['KRN_MODIFY_USER_ID']), _intValue(row['KRN_CREATE_DATABASE_ID']),
            _intValue(row['KRN_MODIFY_DATABASE_ID']), _stringValue(row['KRN_GUID']),
            doctorId, _boolValue(row['ACTIVE']) ? 1 : 0, row['FIO'], stamp,
          ]);
        }

        await txn.update('crypto_certificates', {'source_present': 0});
        for (final row in cryptoCertificates) {
          final thumbprint = _normalizeHex(_stringValue(row['thumbprint']) ?? '');
          if (thumbprint.length != 40) {
            throw const FormatException('CryptoPro вернул сертификат без корректного SHA-1 thumbprint.');
          }
          await txn.rawInsert('''
            INSERT INTO crypto_certificates (
              thumbprint, serial_number, subject, issuer, valid_from, valid_to,
              has_private_key, date_range_valid, is_ready_for_signing,
              provider, container_name, revoked, checked_at, source, source_present
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, NULL, NULL, ?, 'SigningService/Bridge', 1)
            ON CONFLICT(thumbprint) DO UPDATE SET
              serial_number=excluded.serial_number, subject=excluded.subject,
              issuer=excluded.issuer, valid_from=excluded.valid_from,
              valid_to=excluded.valid_to, has_private_key=excluded.has_private_key,
              date_range_valid=excluded.date_range_valid,
              is_ready_for_signing=excluded.is_ready_for_signing,
              checked_at=excluded.checked_at, source=excluded.source,
              source_present=1
          ''', [
            thumbprint,
            _stringValue(row['serialNumber']),
            _stringValue(row['subjectName']),
            _stringValue(row['issuerName']),
            _dateValue(row['validFrom']),
            _dateValue(row['validTo']),
            _boolValue(row['hasPrivateKey']) ? 1 : 0,
            _boolValue(row['dateRangeValid']) ? 1 : 0,
            _boolValue(row['isReadyForSigning']) ? 1 : 0,
            stamp,
          ]);
        }

        final orphanRows = await txn.rawQuery('''
          SELECT c.crypto_data_id FROM doctor_certificates c
          LEFT JOIN doctors d ON d.medecins_id = c.doctor_id
          WHERE d.medecins_id IS NULL
        ''');
        if (orphanRows.isNotEmpty) {
          throw StateError('В CRYPTO_DATA обнаружены ссылки на отсутствующих врачей: ${orphanRows.length}.');
        }
      });

      await _database.update('sync_history', {
        'completed_at': DateTime.now().toUtc().toIso8601String(),
        'status': 'success',
        'records_changed': doctors.length + certificates.length + cryptoCertificates.length,
      }, where: 'id = ?', whereArgs: [syncId]);

      await _database.insert('sync_state', {
        'key': 'medialog_sql_last_success',
        'value': DateTime.now().toUtc().toIso8601String(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, conflictAlgorithm: ConflictAlgorithm.replace);

      return MedialogSnapshotResult(
        doctorsReceived: doctors.length,
        certificatesReceived: certificates.length,
        cryptoCertificatesReceived: cryptoCertificates.length,
        syncedAt: now,
      );
    } catch (error) {
      await _database.update('sync_history', {
        'completed_at': DateTime.now().toUtc().toIso8601String(),
        'status': 'error',
        'error': error.toString(),
      }, where: 'id = ?', whereArgs: [syncId]);
      rethrow;
    }
  }

  Future<List<CryptoProCertificateMatch>> findCryptoProMatches(String? medialogCertificate) async {
    final candidate = _normalizeHex(medialogCertificate ?? '');
    if (candidate.length < 8) return const [];
    final rows = await _database.query(
      'crypto_certificates',
      where: 'source_present = 1',
      orderBy: 'valid_to DESC',
    );
    final matches = <CryptoProCertificateMatch>[];
    for (final row in rows) {
      final serial = _normalizeHex(row['serial_number']?.toString() ?? '');
      final thumbprint = _normalizeHex(row['thumbprint']?.toString() ?? '');
      final matchType = candidate == serial
          ? 'serialNumber'
          : candidate == thumbprint
              ? 'thumbprint'
              : null;
      if (matchType == null) continue;
      matches.add(CryptoProCertificateMatch(
        thumbprint: row['thumbprint'] as String,
        serialNumber: row['serial_number'] as String?,
        subject: row['subject'] as String?,
        issuer: row['issuer'] as String?,
        validFrom: row['valid_from'] as String?,
        validTo: row['valid_to'] as String?,
        hasPrivateKey: (row['has_private_key'] as int? ?? 0) == 1,
        dateRangeValid: (row['date_range_valid'] as int? ?? 0) == 1,
        isReadyForSigning: (row['is_ready_for_signing'] as int? ?? 0) == 1,
        matchType: matchType,
      ));
    }
    return matches;
  }

  static String _normalizeHex(String value) {
    var normalized = value.trim().toUpperCase();
    if (normalized.startsWith('0X')) normalized = normalized.substring(2);
    normalized = normalized
        .replaceAll(' ', '')
        .replaceAll('\t', '')
        .replaceAll('\r', '')
        .replaceAll('\n', '')
        .replaceAll(':', '')
        .replaceAll('-', '');
    if (normalized.isEmpty) return '';
    for (final codeUnit in normalized.codeUnits) {
      final digit = codeUnit >= 48 && codeUnit <= 57;
      final letter = codeUnit >= 65 && codeUnit <= 70;
      if (!digit && !letter) return '';
    }
    return normalized;
  }
  static String? _encryptedSnilsValue(Map<String, Object?> row, String key) {
    final value = _stringValue(row[key]);
    if (value == null || value.isEmpty) return null;
    if (!value.startsWith('enc:v1:')) {
      throw FormatException('$key должен содержать значение, зашифрованное доверенным серверным компонентом. Открытый СНИЛС запрещено сохранять в SQLite.');
    }
    return value;
  }

  static int _requiredInt(Map<String, Object?> row, String key) {
    final value = _intValue(row[key]);
    if (value == null) throw FormatException('В ответе Медиалога отсутствует обязательное поле $key.');
    return value;
  }

  static int? _intValue(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString());
  }

  static String? _stringValue(Object? value) => value?.toString();

  static String? _dateValue(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value.toIso8601String();
    return value.toString();
  }

  static bool _boolValue(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    final normalized = value?.toString().toLowerCase();
    return normalized == '1' || normalized == 'true' || normalized == 'yes';
  }
}
).hasMatch(normalized)) {
      return '';
    }
    return normalized.toUpperCase().replaceAll(RegExp(r'[^0-9A-F]'), '');
  }

  static String? _encryptedSnilsValue(Map<String, Object?> row, String key) {
    final value = _stringValue(row[key]);
    if (value == null || value.isEmpty) return null;
    if (!value.startsWith('enc:v1:')) {
      throw FormatException('$key должен содержать значение, зашифрованное доверенным серверным компонентом. Открытый СНИЛС запрещено сохранять в SQLite.');
    }
    return value;
  }

  static int _requiredInt(Map<String, Object?> row, String key) {
    final value = _intValue(row[key]);
    if (value == null) throw FormatException('В ответе Медиалога отсутствует обязательное поле $key.');
    return value;
  }

  static int? _intValue(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString());
  }

  static String? _stringValue(Object? value) => value?.toString();

  static String? _dateValue(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value.toIso8601String();
    return value.toString();
  }

  static bool _boolValue(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    final normalized = value?.toString().toLowerCase();
    return normalized == '1' || normalized == 'true' || normalized == 'yes';
  }
}
