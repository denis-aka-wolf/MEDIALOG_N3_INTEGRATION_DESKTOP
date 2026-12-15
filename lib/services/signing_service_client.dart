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

class SigningServiceClient {
  Future<SigningServiceCheckResult> checkAdminAccess({
    required String serverAddress,
    required String clientCertificateThumbprint,
  }) async {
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
    if (clientCertificateThumbprint.trim().isEmpty) {
      throw const FormatException('Выберите клиентский сертификат mTLS.');
    }

    final basePath = base.path.replaceFirst(RegExp(r'/+$'), '');
    final endpoint = base.replace(path: '$basePath/api/v1/admin/status');
    final response = await NativeMtlsClient.request(
      method: 'GET',
      url: endpoint.toString(),
      thumbprint: clientCertificateThumbprint.replaceAll(' ', ''),
      headers: const {'Accept': 'application/json'},
    );
    final responseText = utf8.decode(response.body, allowMalformed: true);
    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(responseText);
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {}

    return SigningServiceCheckResult(
      statusCode: response.statusCode,
      responseText: responseText,
      responseJson: json,
    );
  }
}
