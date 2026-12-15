import '../data/doctor_repository.dart';
import '../local_storage_service.dart';
import 'signing_service_client.dart';

class MedialogSyncService {
  MedialogSyncService({
    LocalStorageService? storage,
    SigningServiceClient? client,
  })  : _storage = storage ?? LocalStorageService.instance,
        _client = client ?? SigningServiceClient();

  final LocalStorageService _storage;
  final SigningServiceClient _client;

  Future<MedialogSnapshotResult> synchronize() async {
    final serverAddress = await _storage.getPreference('signing_service_url');
    final thumbprint = await _storage.getPreference('signing_client_thumbprint');
    if (serverAddress == null || serverAddress.trim().isEmpty) {
      throw StateError('Сначала укажите адрес Signing Service в настройках.');
    }
    if (thumbprint == null || thumbprint.trim().isEmpty) {
      throw StateError('Сначала выберите клиентский mTLS-сертификат в настройках.');
    }

    final snapshot = await _client.fetchMedialogSnapshot(
      serverAddress: serverAddress,
      clientCertificateThumbprint: thumbprint,
    );
    final cryptoProCertificates = await _client.fetchCryptoProCertificates(
      serverAddress: serverAddress,
      clientCertificateThumbprint: thumbprint,
    );
    final rawDoctors = snapshot['doctors'];
    final rawCertificates = snapshot['certificates'];
    if (rawDoctors is! List || rawCertificates is! List) {
      throw const FormatException('Ответ Signing Service не содержит массивы doctors и certificates.');
    }

    final doctors = rawDoctors.map(_asRow).toList(growable: false);
    final certificates = rawCertificates.map(_asRow).toList(growable: false);

    return DoctorRepository(_storage.database).applySnapshot(
      doctors: doctors,
      certificates: certificates,
      cryptoCertificates: cryptoProCertificates.map((row) => Map<String, Object?>.from(row)).toList(growable: false),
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

  Map<String, Object?> _asRow(Object? value) {
    if (value is! Map) {
      throw const FormatException('Строка снимка Медиалога имеет неверный формат.');
    }
    return value.map<String, Object?>(
      (key, item) => MapEntry(key.toString(), item),
    );
  }
}
