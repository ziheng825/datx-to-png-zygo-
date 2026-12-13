import 'dart:io';

import 'package:file_picker/file_picker.dart';

class NativeDialogService {
  Future<List<String>> pickDatxFiles() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: '选择 DATX 文件',
      type: FileType.custom,
      allowedExtensions: const ['datx'],
    );
    return files.map((file) => file.path).whereType<String>().toList();
  }

  Future<String?> pickInputDirectory() async {
    return _pickDirectory(dialogTitle: '选择包含 DATX 文件的文件夹');
  }

  Future<String?> pickOutputDirectory() async {
    return _pickDirectory(dialogTitle: '选择 PNG 输出文件夹');
  }

  Future<void> revealInExplorer(String path) async {
    final type = await FileSystemEntity.type(path);
    if (type == FileSystemEntityType.notFound) {
      return;
    }
    if (type == FileSystemEntityType.file) {
      await Process.start('explorer.exe', ['/select,', path]);
    } else {
      await Process.start('explorer.exe', [path]);
    }
  }

  Future<String?> _pickDirectory({required String dialogTitle}) async {
    final directory = await FilePicker.pickDirectory(dialogTitle: dialogTitle);
    return directory?.toFilePath();
  }
}
