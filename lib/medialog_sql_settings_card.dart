import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'local_storage_service.dart';
import 'services/medialog_sql_client.dart';
import 'services/windows_secret_store.dart';

class MedialogSqlSettingsCard extends StatefulWidget {
  const MedialogSqlSettingsCard({super.key});

  @override
  State<MedialogSqlSettingsCard> createState() => _MedialogSqlSettingsCardState();
}

class _MedialogSqlSettingsCardState extends State<MedialogSqlSettingsCard> {
  final _storage = LocalStorageService.instance;
  final _host = TextEditingController();
  final _port = TextEditingController(text: '1433');
  final _database = TextEditingController(text: 'Medialog');
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _client = MedialogSqlClient();

  bool _windowsAuth = true;
  bool _loading = true;
  bool _working = false;
  String? _message;
  MedialogSqlCheckResult? _result;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _host.dispose();
    _port.dispose();
    _database.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final raw = await _storage.getPreference('medialog_sql_settings');
      if (raw != null && raw.isNotEmpty) {
        final value = jsonDecode(raw) as Map<String, dynamic>;
        _host.text = value['host'] as String? ?? '';
        _port.text = value['port']?.toString() ?? '1433';
        _database.text = value['database'] as String? ?? 'Medialog';
        _windowsAuth = value['windowsAuth'] as bool? ?? true;
        _username.text = value['username'] as String? ?? '';
        if (!_windowsAuth) _password.text = await WindowsSecretStore.load() ?? '';
      }
    } catch (error) {
      _message = 'Не удалось загрузить настройки MEDIALOG: $error';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    await _storage.setPreference('medialog_sql_settings', jsonEncode({
      'host': _host.text.trim(),
      'port': int.tryParse(_port.text.trim()) ?? 1433,
      'database': _database.text.trim(),
      'windowsAuth': _windowsAuth,
      'username': _username.text.trim(),
    }));
    if (_windowsAuth) {
      await WindowsSecretStore.clear();
    } else {
      await WindowsSecretStore.save(_password.text);
    }
  }

  Future<void> _check() async {
    setState(() {
      _working = true;
      _message = null;
      _result = null;
    });
    try {
      final settings = MedialogSqlSettings(
        host: _host.text.trim(),
        port: int.tryParse(_port.text.trim()) ?? 0,
        database: _database.text.trim(),
        useWindowsAuthentication: _windowsAuth,
        username: _username.text.trim(),
        password: _password.text,
      );
      await _save();
      final result = await _client.check(settings);
      if (!mounted) return;
      setState(() {
        _result = result;
        _message = 'Соединение установлено. База: ${result.database}; сервер: ${result.serverName}; MEDIALOG: ${result.doctorCount} врачей, ${result.certificateCount} назначений; Netrika: ${result.netrikaExchangeCount} записей обмена, ${result.netrikaSemdCount} СЭМД, ${result.netrikaSignatureCount} подписей, ${result.nsiReferenceCount} справочников НСИ. Настройки сохранены.';
      });
    } catch (error) {
      if (mounted) setState(() => _message = 'Ошибка проверки Medialog / Netrika: $error');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_loading && !_working;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(children: [
              Icon(Icons.storage_outlined, color: Color(0xFF2878B8)),
              SizedBox(width: 10),
              Expanded(child: Text('Подключение к MEDIALOG 7 + Netrika · MS SQL Server',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
            ]),
            const SizedBox(height: 7),
            const Text('Прямое подключение desktop-приложения к SQL Server. Приложение читает данные из баз Medialog и Netrika на одном сервере, поэтому учётная запись должна иметь права чтения на обе базы. Пароль SQL-аутентификации защищается Windows DPAPI для текущего пользователя.',
              style: TextStyle(fontSize: 11, color: Color(0xFF718096))),
            const SizedBox(height: 16),
            TextField(
              controller: _host,
              enabled: enabled,
              decoration: const InputDecoration(
                labelText: 'Сервер SQL Server',
                hintText: 'medialog-sql или 192.168.1.10',
                prefixIcon: Icon(Icons.dns_outlined),
              ),
            ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: TextField(
                controller: _port,
                enabled: enabled,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'TCP-порт', hintText: '1433'),
              )),
              const SizedBox(width: 12),
              Expanded(flex: 2, child: TextField(
                controller: _database,
                enabled: enabled,
                decoration: const InputDecoration(labelText: 'База данных', hintText: 'Medialog'),
              )),
            ]),
            const SizedBox(height: 12),
            DropdownButtonFormField<bool>(
              initialValue: _windowsAuth,
              decoration: const InputDecoration(labelText: 'Способ аутентификации'),
              items: const [
                DropdownMenuItem(value: true, child: Text('Windows Authentication · текущая учётная запись')),
                DropdownMenuItem(value: false, child: Text('SQL Server Authentication')),
              ],
              onChanged: enabled ? (value) => setState(() => _windowsAuth = value ?? true) : null,
            ),
            if (!_windowsAuth) ...[
              const SizedBox(height: 10),
              TextField(
                controller: _username,
                enabled: enabled,
                decoration: const InputDecoration(labelText: 'Логин SQL Server'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _password,
                enabled: enabled,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Пароль SQL Server'),
              ),
            ],
            if (_message != null) ...[
              const SizedBox(height: 10),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(_result == null ? Icons.info_outline : Icons.check_circle_outline,
                  size: 17, color: _result == null ? const Color(0xFFB54708) : const Color(0xFF23845B)),
                const SizedBox(width: 8),
                Expanded(child: SelectableText(_message!, style: const TextStyle(fontSize: 11))),
              ]),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: enabled ? _check : null,
              icon: _working
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.link, size: 17),
              label: Text(_working ? 'Подключение…' : 'Сохранить и проверить подключение'),
            ),
          ],
        ),
      ),
    );
  }
}
