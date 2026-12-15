import 'dart:convert';
import 'package:medialog_native_mtls/medialog_native_mtls.dart';

class SigningServiceCheckResult {
  const SigningServiceCheckResult({
    required this.statusCode,
    required this.responseText,
    this.responseJson,
  });

  final int statusCode;
  final String responseText;
  final Map<String, dynamic>? responseJson;

  bool get isSuccess => statusCode >= 200 && statusCode < 300;
}

class SigningServiceApiException implements Exception {
  const SigningServiceApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

class SigningServiceClient {
  Uri _endpoint(String serverAddress, String path) {
    final base = Uri.tryParse(serverAddress.trim());
    if (base == null ||
        !base.hasAuthority ||
        base.host.isEmpty ||
        base.scheme != 'https' ||
        base.userInfo.isNotEmpty ||
        base.query.isNotEmpty ||
        base.fragment.isNotEmpty) {
      throw const FormatException(
        'Укажите HTTPS-адрес Signing Service без логина, пароля и query-параметров.',
      );
    }
    final basePath = base.path.replaceFirst(RegExp(r'/+$'), '');
    return base.replace(path: '$basePath$path');
  }

  Future<NativeMtlsResponse> _request({
    required String serverAddress,
    required String path,
    required String clientCertificateThumbprint,
  }) async {
    if (clientCertificateThumbprint.trim().isEmpty) {
      throw const FormatException('Выберите клиентский сертификат mTLS.');
    }
    return NativeMtlsClient.request(
      method: 'GET',
      url: _endpoint(serverAddress, path).toString(),
      thumbprint: clientCertificateThumbprint.replaceAll(' ', ''),
      headers: const {'Accept': 'application/json'},
    );
  }

  SigningServiceCheckResult _checkResult(NativeMtlsResponse response) {
    final text = utf8.decode(response.body, allowMalformed: true);
    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {}
    return SigningServiceCheckResult(
      statusCode: response.statusCode,
      responseText: text,
      responseJson: json,
    );
  }

  Future<SigningServiceCheckResult> checkAdminAccess({
    required String serverAddress,
    required String clientCertificateThumbprint,
  }) async {
    final response = await _request(
      serverAddress: serverAddress,
      path: '/api/v1/admin/clients',
      clientCertificateThumbprint: clientCertificateThumbprint,
    );
    return _checkResult(response);
  }

  Future<SigningServiceCheckResult> checkMedialogDatabase({
    required String serverAddress,
    required String clientCertificateThumbprint,
  }) async {
    final response = await _request(
      serverAddress: serverAddress,
      path: '/api/v1/admin/medialog/status',
      clientCertificateThumbprint: clientCertificateThumbprint,
    );
    return _checkResult(response);
  }

  Future<SigningServiceCheckResult> testSigningCertificate({
    required String serverAddress,
    required String clientCertificateThumbprint,
    required String signerCertificateThumbprint,
  }) async {
    final normalizedSignerThumbprint =
        signerCertificateThumbprint.replaceAll(RegExp(r'[^0-9A-Fa-f]'), '').toUpperCase();
    if (normalizedSignerThumbprint.length != 40) {
      throw const FormatException('Для signing-test требуется SHA-1 thumbprint сертификата.');
    }
    final response = await NativeMtlsClient.request(
      method: 'POST',
      url: _endpoint(serverAddress,
        '/api/v1/admin/diagnostics/signing-test/$normalizedSignerThumbprint').toString(),
      thumbprint: clientCertificateThumbprint.replaceAll(' ', ''),
      headers: const {'Accept': 'application/json'},
    );
    return _checkResult(response);
  }

  Future<List<Map<String, dynamic>>> fetchCryptoProCertificates({
    required String serverAddress,
    required String clientCertificateThumbprint,
  }) async {
    final response = await _request(
      serverAddress: serverAddress,
      path: '/api/v1/admin/certificates',
      clientCertificateThumbprint: clientCertificateThumbprint,
    );
    final text = utf8.decode(response.body, allowMalformed: true);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SigningServiceApiException(
        'Не удалось получить сертификаты CryptoPro. HTTP ${response.statusCode}: $text',
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic> || decoded['certificates'] is! List) {
      throw const FormatException('Signing Service вернул список сертификатов в неизвестном формате.');
    }
    return (decoded['certificates'] as List)
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> fetchMedialogSnapshot({
    required String serverAddress,
    required String clientCertificateThumbprint,
  }) async {
    final response = await _request(
      serverAddress: serverAddress,
      path: '/api/v1/admin/medialog/snapshot',
      clientCertificateThumbprint: clientCertificateThumbprint,
    );
    final text = utf8.decode(response.body, allowMalformed: true);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw SigningServiceApiException(
        'Signing Service вернул HTTP ${response.statusCode}: $text',
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Signing Service вернул снимок в неизвестном формате.');
    }
    return decoded;
  }
}
