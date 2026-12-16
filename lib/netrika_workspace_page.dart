import 'package:material_ui/material_ui.dart';

import 'services/netrika_sql_client.dart';

class NetrikaWorkspacePage extends StatefulWidget {
  const NetrikaWorkspacePage({super.key, required this.section});

  final String section;

  @override
  State<NetrikaWorkspacePage> createState() => _NetrikaWorkspacePageState();
}

class _NetrikaWorkspacePageState extends State<NetrikaWorkspacePage> {
  final _client = NetrikaSqlClient();
  final _search = TextEditingController();
  bool _loading = true;
  String? _error;
  List<Map<String, Object?>> _rows = [];
  List<Map<String, Object?>> _summary = [];
  List<Map<String, Object?>> _catalog = [];
  String? _selectedNsiTable;
  bool _showPreflightParameters = false;

  static const _titles = <String, (String, String)>{
    'overview': ('Обзор интеграции Netrika', 'Сводные счётчики и 20 последних документов в очереди'),
    'preflight': ('Предварительный контроль', 'До 50 кандидатов из MSS_VIEW_ENTRY_FOR_NETRIKA либо параметры проверки'),
    'queue': ('Очередь СЭМД', 'Последние 500 документов со статусами формирования, готовности и перевыгрузки'),
    'archive': ('Архив документов', 'Последние 1000 документов СЭМД, сохранённых в Netrika'),
    'patients': ('ИЭМК пациентов', 'До 500 карточек пациентов из MEDIALOG 7, без загрузки СНИЛС'),
    'audit': ('Журнал обмена', 'Последние 500 записей, ответы и журналы MSS_DATA_TO_NETRIKA'),
    'signatures': ('Подписи документов', 'Последние 500 фактов подписания документов в Netrika'),
    'nsi': ('Справочники НСИ', 'Каталог НСИ и первые 200 строк выбранной таблицы'),
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant NetrikaWorkspacePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section != widget.section) {
      _search.clear();
      _load();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _rows = [];
      _summary = [];
      _catalog = [];
    });
    try {
      final data = await _client.loadSection(widget.section);
      var rows = data.rows;
      String? selectedTable;
      if (widget.section == 'nsi' && data.catalog.isNotEmpty) {
        final valid = data.catalog
            .map((row) => row['NameTable']?.toString() ?? '')
            .where((name) => RegExp(r'^NSI_[A-Z0-9_]+$').hasMatch(name))
            .toList();
        if (valid.isNotEmpty) {
          final currentTable = _selectedNsiTable;
          final chosenTable = currentTable != null && valid.contains(currentTable)
              ? currentTable
              : valid.first;
          selectedTable = chosenTable;
          rows = await _client.loadNsiTable(chosenTable);
        }
      }
      if (!mounted) return;
      setState(() {
        _summary = data.summary;
        _catalog = data.catalog;
        _selectedNsiTable = selectedTable;
        _rows = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _loadNsiTable(String? table) async {
    if (table == null || table.isEmpty) return;
    setState(() {
      _selectedNsiTable = table;
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _client.loadNsiTable(table);
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  List<Map<String, Object?>> get _filteredRows {
    final query = _search.text.trim().toLowerCase();
    final sourceRows = widget.section == 'preflight' && _showPreflightParameters ? _catalog : _rows;
    if (query.isEmpty) return sourceRows;
    return sourceRows.where((row) => row.values.any(
      (value) => _display(value).toLowerCase().contains(query),
    )).toList(growable: false);
  }

  String _display(Object? value) {
    if (value == null) return '—';
    if (value is bool) return value ? 'Да' : 'Нет';
    return value.toString();
  }

  String _columnTitle(String key) {
    const labels = <String, String>{
      'MSS_SEMD_DOC_ID': 'ID документа',
      'SEMD_ID': 'Код СЭМД',
      'SEMD_NAME': 'Тип СЭМД',
      'MSS_DATA_TO_NETRIKA_ID': 'ID обмена',
      'MOTCONSU_ID': 'ID случая',
      'IdDocumentMis': 'ID документа МИС',
      'Status': 'Код статуса',
      'StatusName': 'Статус',
      'DATE_ENTRY': 'Дата',
      'XmlBytes': 'Размер XML',
      'SignatureCount': 'Подписей',
      'ElectroDigSig_ID': 'ID подписи',
      'MEDECINS_ID': 'ID врача',
      'SignatureBytes': 'Размер подписи',
      'PATIENTS_ID': 'ID пациента',
      'KRN_CREATE_DATE': 'Дата создания',
      'ResponsePreview': 'Ответ ЕГИСЗ',
      'LogsPreview': 'Журнал',
      'NOM': 'Фамилия',
      'PRENOM': 'Имя',
      'PATRONYME': 'Отчество',
      'BirthDate': 'Дата рождения',
      'SexCode': 'Код пола',
      'MedicalRecordNumber': 'Номер медкарты',
      'RecordType': 'Тип записи',
      'ContextId': 'Подразделение',
      'RecordName': 'Наименование',
      'RecordValue': 'Значение / состояние',
      'OID': 'OID',
      'NameRUS': 'Справочник',
      'NameTable': 'Таблица',
      'LastVersion': 'Последняя версия',
      'DateLastVersion': 'Дата версии',
      'Code': 'Поле кода',
      'DisplayName': 'Поле наименования',
      'VersionsKit': 'Набор версий',
      'OpenDate': 'Дата открытия',
      'CloseDate': 'Дата закрытия',
      'FamilyName_Patients': 'Фамилия пациента',
      'GivenName_Patients': 'Имя пациента',
      'MiddleName_Patient': 'Отчество пациента',
      'BirthDate_Patients': 'Дата рождения',
      'IdCaseType': 'Тип случая',
      'IdCaseResult': 'Исход случая',
      'IdPersonMis_DoctorInCharge': 'ID врача',
      'FamilyName_DoctorInCharge': 'Фамилия врача',
      'GivenName_DoctorInCharge': 'Имя врача',
      'MiddleName_DoctorInCharge': 'Отчество врача',
      'IdSpeciality_DoctorInCharge': 'Специальность врача',
      'IdPosition_DoctorInCharge': 'Должность врача',
      'MkbCode': 'Код МКБ-10',
      'MedOrgName': 'Медицинская организация',
      'MedFIO': 'Врач',
      'Header': 'Заголовок документа',
      'CreationDate': 'Дата формирования',
    };
    return labels[key] ?? key;
  }

  void _showDetails(Map<String, Object?> row) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Сведения о записи'),
        content: SizedBox(
          width: 720,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final entry in row.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_columnTitle(entry.key),
                          style: const TextStyle(fontSize: 11, color: Color(0xFF718096), fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        SelectableText(_display(entry.value), style: const TextStyle(fontSize: 12)),
                        const Divider(height: 12),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Закрыть'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = _titles[widget.section] ?? _titles['overview']!;
    final rows = _filteredRows;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title.$1, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Color(0xFF1B2D40))),
                    const SizedBox(height: 5),
                    Text(title.$2, style: const TextStyle(fontSize: 12, color: Color(0xFF748396))),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Обновить данные',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_summary.isNotEmpty) ...[
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: _summary.map((item) => SizedBox(
                width: 170,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item['label']?.toString() ?? '', style: const TextStyle(fontSize: 11, color: Color(0xFF718096))),
                        const SizedBox(height: 7),
                        Text(_display(item['value']), style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Color(0xFF20364D))),
                      ],
                    ),
                  ),
                ),
              )).toList(),
            ),
            const SizedBox(height: 14),
          ],
          if (widget.section == 'preflight' && _catalog.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              initialValue: _showPreflightParameters ? 'parameters' : 'candidates',
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Набор данных'),
              items: const [
                DropdownMenuItem(value: 'candidates', child: Text('Кандидаты на выгрузку')),
                DropdownMenuItem(value: 'parameters', child: Text('Параметры, статусы и типы СЭМД')),
              ],
              onChanged: _loading ? null : (value) => setState(() {
                _showPreflightParameters = value == 'parameters';
                _search.clear();
              }),
            ),
            const SizedBox(height: 12),
          ],
          if (widget.section == 'nsi' && _catalog.isNotEmpty) ...[
            DropdownButtonFormField<String>(
              initialValue: _selectedNsiTable,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Таблица нормативно-справочной информации'),
              items: _catalog
                  .where((row) => RegExp(r'^NSI_[A-Z0-9_]+$').hasMatch(row['NameTable']?.toString() ?? ''))
                  .map((row) => DropdownMenuItem<String>(
                    value: row['NameTable'].toString(),
                    child: Text('${row['NameRUS'] ?? row['NameTable']} · ${row['NameTable']}', overflow: TextOverflow.ellipsis),
                  )).toList(),
              onChanged: _loading ? null : _loadNsiTable,
            ),
            const SizedBox(height: 12),
          ],
          if (widget.section != 'overview' || rows.isNotEmpty)
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                prefixIcon: const Icon(Icons.search, size: 18),
                hintText: 'Поиск по загруженным записям',
                suffixIcon: _search.text.isEmpty ? null : IconButton(
                  onPressed: () { _search.clear(); setState(() {}); },
                  icon: const Icon(Icons.close, size: 17),
                ),
              ),
            ),
          if (widget.section != 'overview' || rows.isNotEmpty) const SizedBox(height: 12),
          Expanded(
            child: Card(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _error != null
                      ? _errorPanel()
                      : rows.isEmpty
                          ? _emptyPanel()
                          : _dataTable(rows),
            ),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              const Icon(Icons.storage_outlined, size: 14, color: Color(0xFF8290A0)),
              const SizedBox(width: 6),
              const Expanded(child: Text('Источник: SQL Server · Netrika / Medialog. Режим чтения, без изменения исходной базы.',
                style: TextStyle(fontSize: 10, color: Color(0xFF8290A0)))),
              Text('${rows.length} записей', style: const TextStyle(fontSize: 10, color: Color(0xFF8290A0))),
            ],
          ),
        ],
      ),
    );
  }

  Widget _errorPanel() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 38, color: Color(0xFFB54708)),
            const SizedBox(height: 12),
            const Text('Не удалось получить данные из SQL Server',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 8),
            SelectableText(_error!, textAlign: TextAlign.center, style: const TextStyle(fontSize: 11, color: Color(0xFF667085))),
            const SizedBox(height: 14),
            FilledButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Повторить')),
            const SizedBox(height: 8),
            const Text('Проверьте, что учётная запись SQL имеет права чтения на базы Medialog и Netrika.',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: Color(0xFF718096))),
          ],
        ),
      ),
    ),
  );

  Widget _emptyPanel() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.inbox_outlined, size: 38, color: Color(0xFF98A2B3)),
        const SizedBox(height: 10),
        const Text('Записей нет', style: TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(widget.section == 'nsi' ? 'В справочнике нет доступных таблиц NSI_*.' : 'SQL Server не вернул данные для этого раздела.',
          style: const TextStyle(fontSize: 11, color: Color(0xFF7B8998))),
      ],
    ),
  );

  Widget _dataTable(List<Map<String, Object?>> rows) {
    final keys = rows.first.keys.toList(growable: false);
    return Scrollbar(
      thumbVisibility: true,
      child: SingleChildScrollView(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            headingRowHeight: 44,
            dataRowMinHeight: 44,
            dataRowMaxHeight: 62,
            columnSpacing: 22,
            columns: keys.map((key) => DataColumn(
              label: Text(_columnTitle(key), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
            )).toList(),
            rows: rows.map((row) => DataRow(
              onSelectChanged: (_) => _showDetails(row),
              cells: keys.map((key) => DataCell(
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 260),
                  child: Text(_display(row[key]), maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11)),
                ),
              )).toList(),
            )).toList(),
          ),
        ),
      ),
    );
  }
}
