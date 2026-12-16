import 'medialog_sql_client.dart';
import 'medialog_sql_bridge.dart';

class NetrikaWorkspaceData {
  const NetrikaWorkspaceData({
    required this.rows,
    this.summary = const [],
    this.catalog = const [],
  });

  final List<Map<String, Object?>> rows;
  final List<Map<String, Object?>> summary;
  final List<Map<String, Object?>> catalog;
}

/// Read-only access to the Netrika integration database.
/// The configured MEDIALOG SQL login must be able to read Netrika on the same
/// SQL Server instance. Large XML/PDF/signature payloads are never loaded into
/// list views; only metadata and payload sizes are returned.
class NetrikaSqlClient {
  NetrikaSqlClient({MedialogSqlClient? sqlClient})
      : _sqlClient = sqlClient ?? MedialogSqlClient();

  final MedialogSqlClient _sqlClient;

  Future<NetrikaWorkspaceData> loadSection(String section) async {
    final bridge = await _sqlClient.openSavedConnection();
    try {
      switch (section) {
        case 'overview':
          final summary = await bridge.query('''
            SELECT
              (SELECT COUNT_BIG(*) FROM [Netrika].[dbo].[MSS_DATA_TO_NETRIKA]) AS exchange_count,
              (SELECT COUNT_BIG(*) FROM [Netrika].[dbo].[MSS_SEMD_DOC]) AS semd_count,
              (SELECT COUNT_BIG(*) FROM [Netrika].[dbo].[ElectroDigSig]) AS signature_count,
              (SELECT COUNT_BIG(*) FROM [Netrika].[dbo].[EGISZ_PARAMS]) AS parameter_count,
              (SELECT COUNT_BIG(*) FROM [Netrika].[dbo].[NSI_INFO]) AS nsi_count
          ''');
          final rows = await _semdQuery(bridge, 'WHERE d.Status IN (0, 1, 4)', 20);
          return NetrikaWorkspaceData(
            summary: summary.isEmpty ? const [] : [
              {'label': 'Записи обмена', 'value': summary.first['exchange_count']},
              {'label': 'Документы СЭМД', 'value': summary.first['semd_count']},
              {'label': 'Подписи', 'value': summary.first['signature_count']},
              {'label': 'Параметры МО', 'value': summary.first['parameter_count']},
              {'label': 'Справочники НСИ', 'value': summary.first['nsi_count']},
            ],
            rows: rows,
          );
        case 'queue':
          return NetrikaWorkspaceData(
            rows: await _semdQuery(bridge, 'WHERE d.Status IN (0, 1, 4)', 500),
          );
        case 'archive':
          return NetrikaWorkspaceData(
            rows: await _semdQuery(bridge, '', 1000),
          );
        case 'audit':
          return NetrikaWorkspaceData(rows: await bridge.query('''
            SELECT TOP (500)
              MSS_DATA_TO_NETRIKA_ID,
              MOTCONSU_ID,
              PATIENTS_ID,
              KRN_CREATE_DATE,
              Status,
              LEFT(COALESCE(Response, ''), 2000) AS ResponsePreview,
              LEFT(COALESCE(Logs, ''), 3000) AS LogsPreview,
              CASE WHEN AddCaseXML IS NULL THEN 0 ELSE 1 END AS HasAddCaseXml,
              CASE WHEN AddPatientXML IS NULL THEN 0 ELSE 1 END AS HasAddPatientXml,
              CASE WHEN SEMD IS NULL THEN 0 ELSE 1 END AS HasSemdXml,
              CASE WHEN AddMedRecord IS NULL THEN 0 ELSE 1 END AS HasMedRecord
            FROM [Netrika].[dbo].[MSS_DATA_TO_NETRIKA]
            ORDER BY MSS_DATA_TO_NETRIKA_ID DESC
          '''));
        case 'signatures':
          return NetrikaWorkspaceData(rows: await bridge.query('''
            SELECT TOP (500)
              s.ElectroDigSig_ID,
              s.MSS_SEMD_DOC_ID,
              d.SEMD_ID,
              t.NAME AS SEMD_NAME,
              d.MOTCONSU_ID,
              d.IdDocumentMis,
              s.MEDECINS_ID,
              s.DATE_ENTRY,
              DATALENGTH(s.DigitalSignature) AS SignatureBytes
            FROM [Netrika].[dbo].[ElectroDigSig] s
            LEFT JOIN [Netrika].[dbo].[MSS_SEMD_DOC] d
              ON d.MSS_SEMD_DOC_ID = s.MSS_SEMD_DOC_ID
            LEFT JOIN [Netrika].[dbo].[NSI_TYPES_SEMD_1079] t
              ON t.ID = d.SEMD_ID
            ORDER BY s.ElectroDigSig_ID DESC
          '''));
        case 'preflight':
          final candidates = await bridge.query('''
            SELECT TOP (100)
              MOTCONSU_ID,
              PATIENTS_ID,
              IdCaseMis,
              OpenDate,
              CloseDate,
              FamilyName_Patients,
              GivenName_Patients,
              MiddleName_Patient,
              BirthDate_Patients,
              IdCaseType,
              IdCaseResult,
              IdPersonMis_DoctorInCharge,
              FamilyName_DoctorInCharge,
              GivenName_DoctorInCharge,
              MiddleName_DoctorInCharge,
              IdSpeciality_DoctorInCharge,
              IdPosition_DoctorInCharge,
              MkbCode,
              Comment,
              MedOrgName,
              MedFIO,
              Header,
              CreationDate
            FROM [Netrika].[dbo].[MSS_VIEW_ENTRY_FOR_NETRIKA]
            ORDER BY OpenDate DESC
          ''');
          final parameters = await bridge.query('''
            SELECT TOP (1000)
              'Параметр МО' AS RecordType,
              CAST(FM_ORG_ID AS varchar(30)) AS ContextId,
              PRM_NAME AS RecordName,
              CASE
                WHEN PRM_VALUE IS NULL OR LTRIM(RTRIM(PRM_VALUE)) = '' THEN 'Не задано'
                ELSE 'Задано · ' + CAST(LEN(PRM_VALUE) AS varchar(20)) + ' символов'
              END AS RecordValue
            FROM [Netrika].[dbo].[EGISZ_PARAMS]
            UNION ALL
            SELECT
              'Статус СЭМД',
              '',
              CAST(MSS_STATUS_ID AS varchar(30)),
              COALESCE(NAME, '')
            FROM [Netrika].[dbo].[MSS_STATUS]
            UNION ALL
            SELECT
              'Тип СЭМД',
              COALESCE(Version, ''),
              CAST(ID AS varchar(30)),
              COALESCE(NAME, '')
            FROM [Netrika].[dbo].[NSI_TYPES_SEMD_1079]
            ORDER BY RecordType, RecordName
          ''');
          return NetrikaWorkspaceData(rows: candidates, catalog: parameters);
        case 'patients':
          return NetrikaWorkspaceData(rows: await bridge.query('''
            SELECT TOP (500)
              PATIENTS_ID,
              NOM,
              PRENOM,
              PATRONYME,
              NE_LE AS BirthDate,
              POL AS SexCode,
              N_OMON AS MedicalRecordNumber
            FROM [Medialog].[dbo].[PATIENTS]
            ORDER BY NOM, PRENOM, PATIENTS_ID
          '''));
        case 'nsi':
          final catalog = await bridge.query('''
            SELECT
              OID,
              NameRUS,
              NameTable,
              LastVersion,
              DateLastVersion,
              Code,
              DisplayName,
              VersionsKit
            FROM [Netrika].[dbo].[NSI_INFO]
            ORDER BY NameRUS
          ''');
          return NetrikaWorkspaceData(rows: const [], catalog: catalog);
        default:
          throw ArgumentError.value(section, 'section', 'Неизвестный раздел Netrika.');
      }
    } finally {
      await bridge.close();
    }
  }

  Future<List<Map<String, Object?>>> loadNsiTable(String tableName) async {
    final normalized = tableName.trim();
    if (!RegExp(r'^NSI_[A-Z0-9_]+$').hasMatch(normalized)) {
      throw const FormatException('Недопустимое имя таблицы НСИ.');
    }
    final bridge = await _sqlClient.openSavedConnection();
    try {
      // The table name is accepted only after strict whitelist validation.
      return await bridge.query(
        'SELECT TOP (200) * FROM [Netrika].[dbo].[$normalized]',
      );
    } finally {
      await bridge.close();
    }
  }

  Future<List<Map<String, Object?>>> _semdQuery(
    MedialogSqlBridge bridge,
    String whereClause,
    int limit,
  ) async {
    return bridge.query('''
      SELECT TOP ($limit)
        d.MSS_SEMD_DOC_ID,
        d.SEMD_ID,
        t.NAME AS SEMD_NAME,
        d.MSS_DATA_TO_NETRIKA_ID,
        d.MOTCONSU_ID,
        d.IdDocumentMis,
        d.Status,
        COALESCE(d.Status_readable, st.NAME, CAST(d.Status AS varchar(20))) AS StatusName,
        d.DATE_ENTRY,
        DATALENGTH(d.SEMD_DOC) AS XmlBytes,
        (SELECT COUNT_BIG(*) FROM [Netrika].[dbo].[ElectroDigSig] s
          WHERE s.MSS_SEMD_DOC_ID = d.MSS_SEMD_DOC_ID) AS SignatureCount
      FROM [Netrika].[dbo].[MSS_SEMD_DOC] d
      LEFT JOIN [Netrika].[dbo].[MSS_STATUS] st
        ON st.MSS_STATUS_ID = d.Status
      LEFT JOIN [Netrika].[dbo].[NSI_TYPES_SEMD_1079] t
        ON t.ID = d.SEMD_ID
      $whereClause
      ORDER BY d.MSS_SEMD_DOC_ID DESC
    ''');
  }
}
