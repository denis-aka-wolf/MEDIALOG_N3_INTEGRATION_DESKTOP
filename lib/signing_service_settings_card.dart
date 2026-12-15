import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:medialog_native_mtls/medialog_native_mtls.dart';
import 'local_storage_service.dart';
import 'services/signing_service_client.dart';

class SigningServiceSettingsCard extends StatefulWidget {
  const SigningServiceSettingsCard({super.key});

  @override
  State<SigningServiceSettingsCard> createState() => _SigningServiceSettingsCardState();
}

class _SigningServiceSettingsCardState extends State<SigningServiceSettingsCard> {
  final _urlController = TextEditingController();
  final _storage = LocalStorageService.instance;
  final _client = SigningServiceClient();
  List<NativeClientCertificate> _certificates = const [];
  String? _selectedThumbprint;
  String? _message;
  bool _loading = true;
  bool _working = false;
  bool? _connected;
  bool? _databaseConnected;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    try {
      final values = await Future.wait([
        _storage.getPreference('signing_service_url'),
        _storage.getPreference('signing_client_thumbprint'),
      ]);
      if (!mounted) return;
      _urlController.text = values[0] ?? '';
      _selectedThumbprint = values[1];
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    }
    await _refreshCertificates(showLoading: false);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _refreshCertificates({bool showLoading = true}) async {
    if (!Platform.isWindows) {
      if (mounted) setState(() => _message = 'Нативный mTLS транспорт доступен только в Windows-версии.');
      return;
    }
    if (showLoading && mounted) setState(() { _working = true; _message = null; });
    try {
      final certificates = await NativeMtlsClient.listClientCertificates();
      if (!mounted) return;
      setState(() {
        _certificates = certificates;
        if (!_certificates.any((item) => item.thumbprint == _selectedThumbprint)) {
          _selectedThumbprint = _certificates.isEmpty ? null : _certificates.first.thumbprint;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _message = 'Не удалось прочитать CurrentUser\\MY: $error');
    } finally {
      if (showLoading && mounted) setState(() => _working = false);
    }
  }

  Future<void> _save() async {
    setState(() { _working = true; _message = null; });
    try {
      await _storage.setPreference('signing_service_url', _urlController.text.trim());
      await _storage.setPreference('signing_client_thumbprint', _selectedThumbprint ?? '');
      if (mounted) setState(() => _message = 'Настройки подключения сохранены в локальной SQLite.');
    } catch (error) {
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _checkConnection() async {
    setState(() { _working = true; _message = null; _connected = null; _databaseConnected = null; });
    try {
      await _storage.setPreference('signing_service_url', _urlController.text.trim());
      await _storage.setPreference('signing_client_thumbprint', _selectedThumbprint ?? '');
      final result = await _client.checkAdminAccess(
        serverAddress: _urlController.text,
        clientCertificateThumbprint: _selectedThumbprint ?? '',
      );
      if (!mounted) return;
      setState(() {
        _connected = result.isSuccess;
        _message = result.isSuccess
          ? 'mTLS и роль Admin подтверждены. HTTP ${result.statusCode}.'
          : 'Сервер ответил HTTP ${result.statusCode}. Проверьте регистрацию сертификата и роль Admin. ${result.responseText}';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _connected = false;
          _message = 'Ошибка подключения: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _checkMedialogDatabase() async {
    setState(() { _working = true; _message = null; _databaseConnected = null; _connected = null; });
    try {
      await _storage.setPreference('signing_service_url', _urlController.text.trim());
      await _storage.setPreference('signing_client_thumbprint', _selectedThumbprint ?? '');
      final result = await _client.checkMedialogDatabase(
        serverAddress: _urlController.text,
        clientCertificateThumbprint: _selectedThumbprint ?? '',
      );
      if (!mounted) return;
      final status = result.responseJson;
      final server = status?['server']?.toString() ?? '';
      final port = status?['port']?.toString() ?? '';
      final database = status?['database']?.toString() ?? '';
      final schema = status?['schema']?.toString() ?? '';
      final authMode = status?['authenticationMode']?.toString() ?? '';
      final tcpReachable = status?['tcpReachable'] == true;
      final sqlConnected = result.isSuccess && status?['connected'] == true;
      final diagnostic = status?['diagnostic']?.toString() ?? result.responseText;
      setState(() {
        _databaseConnected = sqlConnected;
        _message = sqlConnected
          ? 'SQL Медиалога доступен: $server:$port / $database ($schema), $authMode. TCP и проверка структуры таблиц пройдены.'
          : 'БД Медиалога недоступна. TCP: ${tcpReachable ? "доступен" : "недоступен"}; $server:$port / $database; $authMode. $diagnostic';
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _databaseConnected = false;
          _message = 'Ошибка проверки SQL Медиалога: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    NativeClientCertificate? selected;
    for (final certificate in _certificates) {
      if (certificate.thumbprint == _selectedThumbprint) {
        selected = certificate;
        break;
      }
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.security_outlined, color: Color(0xFF2878B8)),
            SizedBox(width: 10),
            Expanded(child: Text('Подключение к серверу подписания (mTLS)',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
          ]),
          const SizedBox(height: 7),
          const Text('Клиентский сертификат рабочей станции используется только для аутентификации приложения на сервере. Он не является сертификатом врача для подписания медицинских документов.',
            style: TextStyle(fontSize: 11, color: Color(0xFF718096))),
          const SizedBox(height: 16),
          TextField(
            controller: _urlController,
            enabled: !_working && !_loading,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Адрес Signing Service',
              hintText: 'https://signing.example.local:8443',
              prefixIcon: Icon(Icons.dns_outlined),
            ),
          ),
          const SizedBox(height: 12),
          Row(children: [
            const Expanded(child: Text('Клиентский сертификат Windows · CurrentUser\\MY',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700))),
            IconButton(
              tooltip: 'Обновить список сертификатов',
              onPressed: _working || _loading ? null : _refreshCertificates,
              icon: const Icon(Icons.refresh),
            ),
          ]),
          if (_certificates.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Text('Подходящие сертификаты не найдены. Нужен действующий сертификат с закрытым ключом и EKU clientAuth.',
                style: TextStyle(fontSize: 11, color: Color(0xFFB54708))),
            )
          else
            DropdownButtonFormField<String>(
              initialValue: _selectedThumbprint,
              isExpanded: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.verified_user_outlined),
                hintText: 'Выберите клиентский сертификат',
              ),
              items: _certificates.map((certificate) => DropdownMenuItem(
                value: certificate.thumbprint,
                child: Text('${certificate.subject} · ${certificate.thumbprint}',
                  overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
              )).toList(),
              onChanged: _working ? null : (value) => setState(() => _selectedThumbprint = value),
            ),
          if (selected != null) ...[
            const SizedBox(height: 6),
            Text('Отпечаток: ${selected.thumbprint} · Действителен до: ${selected.notAfterUtc}',
              style: const TextStyle(fontSize: 10, color: Color(0xFF8794A3))),
          ],
          if (_message != null) ...[
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(_databaseConnected == true || _connected == true ? Icons.check_circle_outline : _databaseConnected == false || _connected == false ? Icons.error_outline : Icons.info_outline,
                size: 17, color: _databaseConnected == true || _connected == true ? const Color(0xFF23845B) : _databaseConnected == false || _connected == false ? const Color(0xFFB42318) : const Color(0xFF718096)),
              const SizedBox(width: 8),
              Expanded(child: SelectableText(_message!, style: const TextStyle(fontSize: 11))),
            ]),
          ],
          const SizedBox(height: 14),
          Wrap(spacing: 10, runSpacing: 8, children: [
            OutlinedButton.icon(
              onPressed: _working || _loading ? null : _save,
              icon: const Icon(Icons.save_outlined, size: 17),
              label: const Text('Сохранить'),
            ),
            FilledButton.icon(
              onPressed: _working || _loading || _certificates.isEmpty ? null : _checkConnection,
              icon: const Icon(Icons.link, size: 17),
              label: const Text('Проверить mTLS и Admin'),
            ),
            OutlinedButton.icon(
              onPressed: _working || _loading || _certificates.isEmpty ? null : _checkMedialogDatabase,
              icon: const Icon(Icons.storage_outlined, size: 17),
              label: const Text('Проверить БД Медиалога'),
            ),
          ]),
        ]),
      ),
    );
  }
}
