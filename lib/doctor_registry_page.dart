import 'package:material_ui/material_ui.dart';
import 'data/doctor_repository.dart';
import 'local_storage_service.dart';
import 'services/medialog_sync_service.dart';
import 'services/medialog_sql_client.dart';

class DoctorRegistryPage extends StatefulWidget {
  const DoctorRegistryPage({super.key});

  @override
  State<DoctorRegistryPage> createState() => _DoctorRegistryPageState();
}

class _DoctorRegistryPageState extends State<DoctorRegistryPage> {
  late final DoctorRepository _repository;
  final TextEditingController _searchController = TextEditingController();
  List<DoctorRecord> _doctors = const [];
  bool _loading = true;
  String? _error;
  int _total = 0;
  int _offset = 0;
  static const int _pageSize = 100;
  bool _hasMore = false;
  bool _syncing = false;

  @override
  void initState() {
    super.initState();
    _repository = DoctorRepository(LocalStorageService.instance.database);
    _initialize();
  }

  Future<void> _initialize() async {
    await _load();
    if (!mounted) return;
    try {
      final settings = await MedialogSqlClient.loadSavedSettings();
      if (settings != null) await _synchronize();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        _repository.searchDoctors(query: _searchController.text, limit: _pageSize + 1, offset: _offset),
        _repository.countDoctors(),
      ]);
      if (!mounted) return;
      setState(() {
        final fetched = results[0] as List<DoctorRecord>;
        _hasMore = fetched.length > _pageSize;
        _doctors = fetched.take(_pageSize).toList(growable: false);
        _total = results[1] as int;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() { _error = error.toString(); _loading = false; });
    }
  }

  Future<void> _synchronize() async {
    setState(() { _syncing = true; _error = null; });
    try {
      final result = await MedialogSyncService().synchronize();
      _offset = 0;
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(
          'Синхронизация завершена: врачей ${result.doctorsReceived}, назначений ${result.certificatesReceived}, сертификатов CryptoPro ${result.cryptoCertificatesReceived}.${result.warning == null ? '' : '\n${result.warning}'}',
        ),
      ));
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _syncing = false);
    }
  }

  String _displayName(DoctorRecord doctor) {
    final name = doctor.surnameIo?.trim();
    if (name != null && name.isNotEmpty) return name;
    return [doctor.lastName, doctor.firstName].where((part) => part?.trim().isNotEmpty == true).join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final activeCertificates = _doctors.fold<int>(0, (sum, doctor) => sum + doctor.activeCertificateCount);
    final withoutCertificates = _doctors.where((doctor) => doctor.activeCertificateCount == 0).length;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(28),
      child: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1440),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Врачи и сертификаты', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Color(0xFF1E344A))),
        const SizedBox(height: 4),
        const Text('Локальный реестр MEDECINS и назначений CRYPTO_DATA из Медиалога', style: TextStyle(fontSize: 12, color: Color(0xFF718096))),
        const SizedBox(height: 18),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Spacer(),
          FilledButton.icon(
            onPressed: _loading || _syncing ? null : _synchronize,
            icon: _syncing
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.sync, size: 17),
            label: const Text('Синхронизировать с Медиалогом'),
          ),
          const SizedBox(width: 8),
          OutlinedButton.icon(
            onPressed: _loading || _syncing ? null : _load,
            icon: const Icon(Icons.refresh, size: 17),
            label: const Text('Обновить'),
          ),
        ]),
        const SizedBox(height: 18),
        LayoutBuilder(builder: (context, constraints) {
          final columns = constraints.maxWidth < 720 ? 2 : 3;
          return GridView.count(
            crossAxisCount: columns,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: columns == 2 ? 2.8 : 3.2,
            children: [
              _RegistryMetric(label: 'Врачей в локальном реестре', value: '$_total', icon: Icons.medical_services_outlined),
              _RegistryMetric(label: 'Активных назначений на странице', value: '$activeCertificates', icon: Icons.verified_outlined),
              _RegistryMetric(label: 'Без активного сертификата на странице', value: '$withoutCertificates', icon: Icons.warning_amber_outlined),
            ],
          );
        }),
        const SizedBox(height: 18),
        TextField(
          controller: _searchController,
          onSubmitted: (_) { _offset = 0; _load(); },
          decoration: InputDecoration(
            hintText: 'Поиск по ФИО, специальности или ID врача',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(
              tooltip: 'Очистить поиск',
              onPressed: () { _searchController.clear(); _offset = 0; _load(); },
              icon: const Icon(Icons.close),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_error != null)
          Card(child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              const Icon(Icons.error_outline, color: Color(0xFFB42318)),
              const SizedBox(width: 10),
              Expanded(child: Text(_error!, style: const TextStyle(color: Color(0xFFB42318), fontSize: 12))),
            ]),
          )),
        if (_loading)
          const Padding(padding: EdgeInsets.all(36), child: Center(child: CircularProgressIndicator()))
        else if (_doctors.isEmpty)
          Card(child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 38),
            child: Column(children: [
              const Icon(Icons.person_search_outlined, size: 42, color: Color(0xFF91A0AF)),
              const SizedBox(height: 12),
              Text(_total == 0 ? 'Локальный реестр пока пуст' : 'По запросу ничего не найдено',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              const SizedBox(height: 6),
              Text(_total == 0
                ? 'После настройки подключения и первой синхронизации здесь появятся сотрудники из MEDECINS и их сертификаты из CRYPTO_DATA.'
                : 'Измените поисковый запрос и попробуйте ещё раз.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: Color(0xFF718096))),
            ]),
          ))
        else
          Card(child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              child: Row(children: [
                const Expanded(child: Text('РЕЕСТР ВРАЧЕЙ', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: .7, color: Color(0xFF718096)))),
                Text('Показано: ${_doctors.length}', style: const TextStyle(fontSize: 10, color: Color(0xFF718096))),
              ]),
            ),
            const Divider(height: 1),
            for (var i = 0; i < _doctors.length; i++) ...[
              _DoctorRow(
                doctor: _doctors[i],
                name: _displayName(_doctors[i]),
                onTap: () => _showDoctor(_doctors[i]),
              ),
              if (i != _doctors.length - 1) const Divider(height: 1, indent: 16),
            ],
          ])),
        if (!_loading && _total > _pageSize) ...[
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Text('Строки ${_offset + 1}–${_offset + _doctors.length} из $_total',
              style: const TextStyle(fontSize: 10, color: Color(0xFF718096))),
            const SizedBox(width: 12),
            OutlinedButton(
              onPressed: _offset == 0 ? null : () { setState(() => _offset = (_offset - _pageSize).clamp(0, _total)); _load(); },
              child: const Text('Назад'),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: !_hasMore ? null : () { setState(() => _offset += _pageSize); _load(); },
              child: const Text('Далее'),
            ),
          ]),
        ],
        const SizedBox(height: 12),
        const Text('Источник истины: SQL Server Медиалога. SQLite хранит локальную проекцию и не изменяет данные Медиалога самостоятельно.',
          style: TextStyle(fontSize: 10, color: Color(0xFF8794A3))),
      ]))),
    );
  }

  Future<void> _showDoctor(DoctorRecord doctor) async {
    final certificates = await _repository.getCertificates(doctor.id);
    final doctorCrtMatches = await _repository.findCryptoProMatches(doctor.crtId);
    final matchesByCertificateId = <int, List<CryptoProCertificateMatch>>{};
    for (final certificate in certificates) {
      matchesByCertificateId[certificate.id] =
          await _repository.findCryptoProMatches(certificate.certificate);
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final testingThumbprints = <String>{};
        final testMessages = <String, String>{};
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
        title: Text(_displayName(doctor).isEmpty ? 'Врач #${doctor.id}' : _displayName(doctor)),
        content: SizedBox(
          width: 620,
          child: SingleChildScrollView(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _DoctorDetailLine(label: 'ID Медиалога', value: '${doctor.id}'),
              _DoctorDetailLine(label: 'Фамилия', value: doctor.lastName),
              _DoctorDetailLine(label: 'Имя', value: doctor.firstName),
              _DoctorDetailLine(label: 'Специальность', value: doctor.specialisation),
              _DoctorDetailLine(label: 'Дата рождения', value: doctor.birthDate),
              _DoctorDetailLine(
                label: 'СНИЛС',
                value: doctor.encryptedSnils == null ? null : 'Значение сохранено в локальной базе с защитой Windows DPAPI',
              ),
              _DoctorDetailLine(
                label: 'SYS_SNILS',
                value: doctor.encryptedSysSnils == null ? null : 'Значение сохранено в локальной базе с защитой Windows DPAPI',
              ),
              _DoctorDetailLine(label: 'CRT_ID', value: doctor.crtId),
              const SizedBox(height: 8),
              const Text('СВЕРКА CRT_ID С ХРАНИЛИЩЕМ CRYPTOPRO', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF718096))),
              const SizedBox(height: 5),
              if (doctorCrtMatches.isEmpty)
                const Text('Точного совпадения CRT_ID с серийным номером или SHA-1 thumbprint не найдено.',
                  style: TextStyle(fontSize: 10, color: Color(0xFFB54708)))
              else
                for (final match in doctorCrtMatches)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Text(
                      'Совпадение по ${match.matchType == "serialNumber" ? "серийному номеру" : "SHA-1 thumbprint"}: ${match.subject ?? match.thumbprint}',
                      style: const TextStyle(fontSize: 10, color: Color(0xFF23845B)),
                    ),
                  ),
              _DoctorDetailLine(label: 'Криптопровайдер', value: doctor.crtProviderCode),
              _DoctorDetailLine(label: 'Алгоритм', value: doctor.crtAlgorithmId),
              _DoctorDetailLine(label: 'Хранилище', value: doctor.crtStorageCode),
              const SizedBox(height: 14),
              const Text('СЕРТИФИКАТЫ CRYPTO_DATA', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Color(0xFF718096))),
              const SizedBox(height: 8),
              if (certificates.isEmpty)
                const Text('Назначенные сертификаты отсутствуют.', style: TextStyle(fontSize: 12, color: Color(0xFF718096)))
              else
                for (final certificate in certificates)
                  Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(color: const Color(0xFFF6F8FA), borderRadius: BorderRadius.circular(9)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(certificate.owner ?? certificate.fio ?? 'Сертификат #${certificate.id}',
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700))),
                        _CertificateStatus(active: certificate.active, sourcePresent: certificate.sourcePresent),
                      ]),
                      const SizedBox(height: 5),
                      Text('ID: ${certificate.id} · Сертификат: ${certificate.certificate ?? 'не указан'}',
                        style: const TextStyle(fontSize: 10, color: Color(0xFF718096))),
                      Text('Действует: ${certificate.validFrom ?? 'не указано'} — ${certificate.validTo ?? 'не указано'}',
                        style: const TextStyle(fontSize: 10, color: Color(0xFF718096))),
                      const SizedBox(height: 8),
                      if ((matchesByCertificateId[certificate.id] ?? const []).isEmpty)
                        const Row(children: [
                          Icon(Icons.search_off, size: 14, color: Color(0xFFB54708)),
                          SizedBox(width: 6),
                          Expanded(child: Text('Нет точного совпадения по серийному номеру или SHA-1 thumbprint в хранилище CryptoPro сервера.',
                            style: TextStyle(fontSize: 10, color: Color(0xFFB54708)))),
                        ])
                      else
                        for (final match in matchesByCertificateId[certificate.id]!)
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Icon(
                                match.isReadyForSigning ? Icons.verified_outlined : Icons.warning_amber_outlined,
                                size: 14,
                                color: match.isReadyForSigning ? const Color(0xFF23845B) : const Color(0xFFB54708),
                              ),
                              const SizedBox(width: 6),
                              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(
                                  'Совпадение по ${match.matchType == "serialNumber" ? "серийному номеру" : "SHA-1 thumbprint"}',
                                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
                                ),
                                Text(match.subject ?? 'Владелец сертификата не указан',
                                  style: const TextStyle(fontSize: 10, color: Color(0xFF718096))),
                                Text('Срок CryptoPro: ${match.validFrom ?? 'не указано'} — ${match.validTo ?? 'не указано'}',
                                  style: const TextStyle(fontSize: 9, color: Color(0xFF8794A3))),
                                Text(
                                  !match.hasPrivateKey
                                    ? 'Закрытый ключ недоступен'
                                    : !match.dateRangeValid
                                      ? 'Сертификат вне срока действия'
                                      : match.isReadyForSigning
                                        ? 'Bridge сообщает о готовности. Для подтверждения ключа нужен signing-test.'
                                        : 'Сертификат найден, готовность к подписанию не подтверждена.',
                                  style: const TextStyle(fontSize: 10, color: Color(0xFF718096)),
                                ),
                                Text('Отпечаток: ${match.thumbprint}',
                                  style: const TextStyle(fontSize: 9, color: Color(0xFF8794A3))),
                                const SizedBox(height: 7),
                                OutlinedButton.icon(
                                  onPressed: testingThumbprints.contains(match.thumbprint) ? null : () async {
                                    setDialogState(() {
                                      testingThumbprints.add(match.thumbprint);
                                      testMessages.remove(match.thumbprint);
                                    });
                                    try {
                                      final result = await MedialogSyncService()
                                          .testSigningCertificate(match.thumbprint);
                                      final success = result.isSuccess &&
                                          result.responseJson?['success'] == true;
                                      setDialogState(() {
                                        testMessages[match.thumbprint] = success
                                          ? 'Signing-test пройден: сервер подписал тестовый файл и проверил подпись.'
                                          : 'Signing-test не пройден. HTTP ${result.statusCode}: ${result.responseText}';
                                      });
                                    } catch (error) {
                                      setDialogState(() => testMessages[match.thumbprint] = error.toString());
                                    } finally {
                                      setDialogState(() => testingThumbprints.remove(match.thumbprint));
                                    }
                                  },
                                  icon: testingThumbprints.contains(match.thumbprint)
                                    ? const SizedBox(width: 13, height: 13, child: CircularProgressIndicator(strokeWidth: 2))
                                    : const Icon(Icons.key_outlined, size: 14),
                                  label: Text(testingThumbprints.contains(match.thumbprint) ? 'Проверка ключа...' : 'Проверить доступ к ключу'),
                                ),
                                if (testMessages.containsKey(match.thumbprint))
                                  Padding(
                                    padding: const EdgeInsets.only(top: 5),
                                    child: Text(testMessages[match.thumbprint]!,
                                      style: TextStyle(fontSize: 10,
                                        color: testMessages[match.thumbprint]!.startsWith('Signing-test пройден')
                                          ? const Color(0xFF23845B)
                                          : const Color(0xFFB42318))),
                                  ),
                              ])),
                            ]),
                          ),
                    ]),
                  ),
            ],
          )),
        ),
        actions: [TextButton(onPressed: testingThumbprints.isNotEmpty ? null : () => Navigator.pop(context), child: const Text('Закрыть'))],
      ),
        );
      },
    );
  }
}

class _DoctorRow extends StatelessWidget {
  const _DoctorRow({required this.doctor, required this.name, required this.onTap});
  final DoctorRecord doctor;
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
    leading: CircleAvatar(
      backgroundColor: const Color(0xFFEAF2F8),
      child: Text(name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
        style: const TextStyle(color: Color(0xFF2878B8), fontWeight: FontWeight.w800)),
    ),
    title: Text(name.isEmpty ? 'Врач #${doctor.id}' : name,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
    subtitle: Text('ID ${doctor.id} · ${doctor.specialisation ?? 'Специальность не указана'}',
      style: const TextStyle(fontSize: 10, color: Color(0xFF718096))),
    trailing: SizedBox(
      width: 150,
      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
        Text('${doctor.activeCertificateCount} активных',
          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700,
            color: doctor.activeCertificateCount > 0 ? const Color(0xFF23845B) : const Color(0xFFB54708))),
        Text('Всего: ${doctor.certificateCount}',
          style: const TextStyle(fontSize: 9, color: Color(0xFF8794A3))),
      ]),
    ),
  );
}

class _RegistryMetric extends StatelessWidget {
  const _RegistryMetric({required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Card(child: Padding(
    padding: const EdgeInsets.all(13),
    child: Row(children: [
      Icon(icon, color: const Color(0xFF2878B8), size: 21),
      const SizedBox(width: 10),
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
        Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9, color: Color(0xFF718096))),
      ])),
    ]),
  ));
}

class _DoctorDetailLine extends StatelessWidget {
  const _DoctorDetailLine({required this.label, this.value});
  final String label;
  final String? value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(width: 145, child: Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF718096)))),
      Expanded(child: SelectableText(value?.trim().isNotEmpty == true ? value! : 'не указано',
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600))),
    ]),
  );
}

class _CertificateStatus extends StatelessWidget {
  const _CertificateStatus({required this.active, required this.sourcePresent});
  final bool active;
  final bool sourcePresent;
  @override
  Widget build(BuildContext context) {
    final label = !sourcePresent ? 'Нет в источнике' : active ? 'Активен' : 'Неактивен';
    final color = !sourcePresent ? const Color(0xFF8794A3) : active ? const Color(0xFF23845B) : const Color(0xFFB54708);
    return Text(label, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: color));
  }
}
