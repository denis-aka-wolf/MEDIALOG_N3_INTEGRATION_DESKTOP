# Windows mTLS transport

## Purpose

`packages/medialog_native_mtls` is a local Flutter Windows plugin that uses Windows WinHTTP/Schannel for HTTPS requests with a client certificate from the current interactive Windows user's `CurrentUser\\MY` store.

The plugin is based on the native transport implementation in the companion `medialog_sign_cryptopro` client, extracted from the generated Runner into a reusable Flutter plugin. This keeps the transport intact when `scripts/build_release.ps1` regenerates the Windows Runner with `flutter create --platforms=windows .`.

## Certificate selection

The plugin lists certificates that:
- are in `CurrentUser\\MY`;
- have an accessible private key;
- include the `clientAuth` EKU;
- are currently within their validity period.

The UI stores only the selected certificate thumbprint in local SQLite. The private key is never exported. WinHTTP receives the selected certificate context and asks Windows CryptoAPI/CNG to perform client authentication.

These client mTLS certificates identify a workstation/application to the Signing Service. They are not doctor signing certificates and must not be mixed with the physician certificate registry.

## Transport guarantees

- HTTPS URLs only; embedded URL credentials are rejected.
- Standard Windows TLS certificate and server-name validation remains enabled.
- HTTP redirects are disabled so the client certificate cannot be forwarded to another origin.
- No callback disables TLS validation.
- Header CR/LF injection is rejected.
- Request bodies are limited to 32 MiB and response bodies to 64 MiB. Connection, send and receive timeouts are bounded; the response timeout is 120 seconds for full Medialog snapshots.
- WinHTTP uses the system proxy configuration and bounded timeouts.

## API

Dart entry point: `package:medialog_native_mtls/medialog_native_mtls.dart`.

- `NativeMtlsClient.listClientCertificates()`
- `NativeMtlsClient.request(method:, url:, thumbprint:, headers:, body:)`

The application wrapper is `lib/services/native_mtls_client.dart`; Signing Service API calls are wrapped by `SigningServiceClient`.

The settings screen stores the HTTPS base URL and selected thumbprint in SQLite and tests access using `GET /api/v1/admin/clients`. A successful result confirms both mTLS authentication and the Admin role.

## Build

The plugin is a path dependency in the desktop app's `pubspec.yaml`. The normal Flutter Windows plugin registration and CMake generation discover it during `flutter pub get` / Windows build. No hand-maintained code is added to the ignored `windows/` Runner directory.
