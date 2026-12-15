import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'local_storage_service.dart';

class LocalStorageSettingsCard extends StatefulWidget {
  const LocalStorageSettingsCard({super.key});
  @override
  State<LocalStorageSettingsCard> createState() => _LocalStorageSettingsCardState();
}

class _LocalStorageSettingsCardState extends State<LocalStorageSettingsCard> {
  final _storage = LocalStorageService.instance;
  bool _busy = false;
  String? _error;

  Future<void> _chooseDirectory() async {
    final selected = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Выберите каталог локальных данных MEDIALOG N3',
      initialDirectory: _storage.directoryPath,
    );
    if (selected == null || !mounted) return;
    setState(() { _busy = true; _error = null; });
    try {
      await _storage.changeDirectory(selected);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Каталог локальных данных изменён.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openDirectory() async {
    final path = _storage.directoryPath;
    if (path == null) return;
    try {
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [path]);
      } else if (Platform.isMacOS) {
        await Process.start('open', [path]);
      } else {
        await Process.start('xdg-open', [path]);
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final path = _storage.directoryPath ?? 'Инициализация...';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.storage_outlined, color: Color(0xFF2878B8)),
            SizedBox(width: 10),
            Expanded(child: Text('Локальное хранилище',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
            _StorageStatus(),
          ]),
          const SizedBox(height: 8),
          const Text('База SQLite содержит локальный кэш врачей и сертификатов, историю синхронизации, журнал операций и настройки приложения.',
            style: TextStyle(fontSize: 11, color: Color(0xFF718096))),
          const SizedBox(height: 16),
          const Text('Каталог данных', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Container(
            width: double.infinity, padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFF5F7FA),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: const Color(0xFFE6EBF1))),
            child: SelectableText(path, style: const TextStyle(fontSize: 11, fontFamily: 'Consolas'))),
          const SizedBox(height: 6),
          Text('Файл базы: ${_storage.databasePath ?? 'не создан'}',
            style: const TextStyle(fontSize: 10, color: Color(0xFF8794A3))),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(fontSize: 11, color: Color(0xFFB42318))),
          ],
          const SizedBox(height: 14),
          Wrap(spacing: 10, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: _busy ? null : _chooseDirectory,
              icon: _busy
                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.folder_open_outlined, size: 17),
              label: const Text('Изменить каталог')),
            OutlinedButton.icon(
              onPressed: _busy || _storage.directoryPath == null ? null : _openDirectory,
              icon: const Icon(Icons.open_in_new, size: 16), label: const Text('Открыть каталог')),
          ]),
          if (_storage.usedFallbackDirectory) ...[
            const SizedBox(height: 10),
            const Text('Каталог рядом с приложением недоступен для записи. Используется резервный каталог в профиле Windows. Вы можете выбрать другой каталог.',
              style: TextStyle(fontSize: 11, color: Color(0xFFB54708))),
          ],
          const SizedBox(height: 8),
          const Text('По умолчанию данные размещаются в папке data рядом с EXE. При переносе существующая база копируется в новый каталог. Настройка расположения хранится отдельно в профиле Windows, чтобы выбранный каталог сохранялся между обновлениями приложения. Выбирайте выделенную папку с ограниченными NTFS-правами доступа: SQLite содержит персональные данные, кроме зашифрованных СНИЛС.',
            style: TextStyle(fontSize: 10, color: Color(0xFF8794A3))),
        ]),
      ),
    );
  }
}

class _StorageStatus extends StatelessWidget {
  const _StorageStatus();
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(color: const Color(0xFFE8F6F0), borderRadius: BorderRadius.circular(20)),
    child: const Text('SQLite', style: TextStyle(color: Color(0xFF23845B), fontSize: 10, fontWeight: FontWeight.w800)));
}
