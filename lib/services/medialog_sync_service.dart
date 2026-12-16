import '../data/doctor_repository.dart';
import '../local_storage_service.dart';
import 'medialog_sql_client.dart';
import 'signing_service_client.dart';

class MedialogSyncService {
  MedialogSyncService({
    LocalStorageService? storage,
    SigningServiceClient? client,
    MedialogSqlClient? sqlClient,
  })  : _storage = storage ?? LocalStorageService.instance,
        _client = client ?? SigningServiceClient(),
        _sqlClient = sqlClient ?? MedialogSqlClient();

  final LocalStorageService _storage;
  final SigningServiceClient _client;
  final MedialogSqlClient _sqlClient;

  Future<MedialogSnapshotResult> synchronize() async {
    // MEDECINS and CRYPTO_DATA are read directly from the configured SQL Server.
    final snapshot = await _sqlClient.fetchSnapshot();

    final serverAddress = await _storage.getPreference('signing_service_url');
    final thumbprint = await _storage.getPreference('signing_client_thumbprint');
    List<Map<String, Object?>>? cryptoProCertificates;
    String? warning;

    // CryptoPro enumeration is independent: a Signing Service failure or a
    // missing Admin role must not prevent the Medialog roster from loading.
    if (serverAddress != null && serverAddress.trim().isNotEmpty &&
        thumbprint != null && thumbprint.trim().isNotEmpty) {
      try {
        final rows = await _client.fetchCryptoProCertificates(
          serverAddress: serverAddress,
          clientCertificateThumbprint: thumbprint,
        );
        cryptoProCertificates = rows
            .map((row) => Map<String, Object?>.from(row))
            .toList(growable: false);
      } catch (error) {
        warning = 'Врачи и назначения загружены из MEDIALOG, но список сертификатов CryptoPro получить не удалось: $error';
      }
    } else {
      warning = 'Врачи и назначения загружены из MEDIALOG. Для сверки с CryptoPro настройте Signing Service и клиентский mTLS-сертификат.';
    }

    return DoctorRepository(_storage.database).applySnapshot(
      doctors: snapshot.doctors,
      certificates: snapshot.certificates,
      cryptoCertificates: cryptoProCertificates,
      warning: warning,
    );
  }

  Future<SigningServiceCheckResult> testSigningCertificate(String signerThumbprint) async {
    final serverAddress = await _storage.getPreference('signing_service_url');
    final clientThumbprint = await _storage.getPreference('signing_client_thumbprint');
    if (serverAddress == null || serverAddress.trim().isEmpty ||
        clientThumbprint == null || clientThumbprint.trim().isEmpty) {
      throw StateError('Сначала настройте адрес Signing Service и клиентский mTLS-сертификат.');
    }
    return _client.testSigningCertificate(
      serverAddress: serverAddress,
      clientCertificateThumbprint: clientThumbprint,
      signerCertificateThumbprint: signerThumbprint,
    );
  }
}
