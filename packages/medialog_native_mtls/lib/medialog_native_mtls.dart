import 'dart:typed_data';

import 'package:flutter/services.dart';

class NativeClientCertificate {
  const NativeClientCertificate({
    required this.thumbprint,
    required this.subject,
    required this.notAfterUtc,
    required this.hasPrivateKey,
  });

  final String thumbprint;
  final String subject;
  final String notAfterUtc;
  final bool hasPrivateKey;

  factory NativeClientCertificate.fromMap(Map<dynamic, dynamic> map) =>
      NativeClientCertificate(
        thumbprint: map['thumbprint'] as String? ?? '',
        subject: map['subject'] as String? ?? '',
        notAfterUtc: map['notAfterUtc'] as String? ?? '',
        hasPrivateKey: map['hasPrivateKey'] as bool? ?? false,
      );
}

class NativeMtlsResponse {
  const NativeMtlsResponse({
    required this.statusCode,
    required this.headers,
    required this.body,
  });

  final int statusCode;
  final String headers;
  final Uint8List body;
}

class NativeMtlsClient {
  static const _channel = MethodChannel('medialog_n3/native_mtls');

  static Future<List<NativeClientCertificate>> listClientCertificates() async {
    final values = await _channel.invokeListMethod<dynamic>('listClientCertificates');
    return (values ?? const [])
        .whereType<Map>()
        .map(NativeClientCertificate.fromMap)
        .toList(growable: false);
  }

  static Future<NativeMtlsResponse> request({
    required String method,
    required String url,
    required String thumbprint,
    Map<String, String> headers = const {},
    Uint8List? body,
  }) async {
    final result = await _channel.invokeMapMethod<dynamic, dynamic>('request', {
      'method': method,
      'url': url,
      'clientCertificateThumbprint': thumbprint,
      'headers': headers,
      if (body != null) 'body': body,
    });
    if (result == null) {
      throw StateError('Windows mTLS transport returned an empty response.');
    }
    final responseBody = result['body'];
    return NativeMtlsResponse(
      statusCode: result['statusCode'] as int? ?? 0,
      headers: result['headers'] as String? ?? '',
      body: responseBody is Uint8List ? responseBody : Uint8List(0),
    );
  }
}
