import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/conversion_settings.dart';

enum ConversionEventType { log, progress, output, preview, summary }

class ConversionEvent {
  const ConversionEvent({
    required this.type,
    required this.message,
    this.current,
    this.total,
    this.outputPath,
    this.previewPath,
    this.written = 0,
    this.skipped = 0,
    this.failed = 0,
    this.isError = false,
  });

  final ConversionEventType type;
  final String message;
  final int? current;
  final int? total;
  final String? outputPath;
  final String? previewPath;
  final int written;
  final int skipped;
  final int failed;
  final bool isError;
}

class ConversionResult {
  const ConversionResult({
    required this.exitCode,
    required this.written,
    required this.skipped,
    required this.failed,
  });

  final int exitCode;
  final int written;
  final int skipped;
  final int failed;

  bool get successful => exitCode == 0;
}

class ConversionService {
  Future<ConversionResult> convert({
    required List<String> inputs,
    required ConversionSettings settings,
    required void Function(ConversionEvent event) onEvent,
    required void Function(Process process) onStarted,
  }) async {
    if (inputs.isEmpty) {
      throw ArgumentError('No input paths');
    }
    if (settings.outputDirectory.trim().isEmpty) {
      throw ArgumentError('No output directory');
    }
    if (!settings.filterPeriodUm.isFinite || settings.filterPeriodUm <= 0) {
      throw ArgumentError('Filter period must be positive');
    }
    if (settings.previewResolution < 96 || settings.previewResolution > 360) {
      throw ArgumentError('Preview resolution is outside the supported range');
    }
    if (settings.scaleMode == ScaleMode.fixed) {
      final min = settings.fixedMinUm;
      final max = settings.fixedMaxUm;
      if (min == null ||
          max == null ||
          !min.isFinite ||
          !max.isFinite ||
          min >= max) {
        throw ArgumentError('Fixed colour limits are invalid');
      }
    }

    final backend = await _resolveBackend();
    final args = <String>[
      backend.script.path,
      '--out',
      settings.outputDirectory,
      '--preview-json',
      settings.previewJsonPath,
      '--preview-resolution',
      settings.previewResolution.toString(),
      '--filter',
      settings.filterEnabled ? 'spline' : 'none',
      '--filter-period',
      settings.filterPeriodUm.toString(),
      settings.removePlane ? '--form-remove' : '--no-form-remove',
      settings.fillMissing ? '--fill-missing' : '--no-fill-missing',
      '--palette',
      settings.palette.name,
      '--scale-mode',
      settings.scaleMode.backendValue,
      '--height-unit',
      settings.heightUnit.backendValue,
      if (settings.scaleMode == ScaleMode.fixed) ...[
        '--scale-min',
        settings.fixedMinUm!.toString(),
        '--scale-max',
        settings.fixedMaxUm!.toString(),
      ],
      if (settings.hideFooter) '--no-footer',
      if (settings.overwrite) '--overwrite',
      ...inputs,
    ];

    final process = await Process.start(
      backend.python.path,
      args,
      workingDirectory: backend.directory.path,
      environment: {
        'PYTHONUTF8': '1',
        'PYTHONIOENCODING': 'utf-8',
        'MPLCONFIGDIR': p.join(Directory.systemTemp.path, 'DATX_Studio_mpl'),
        'TCL_LIBRARY': p.join(
          backend.directory.path,
          'runtime',
          'tcl',
          'tcl8.6',
        ),
        'TK_LIBRARY': p.join(backend.directory.path, 'runtime', 'tcl', 'tk8.6'),
      },
    );
    onStarted(process);

    var written = 0;
    var skipped = 0;
    var failed = 0;

    void handleLine(String line, {required bool isError}) {
      final fields = line.split('\t');
      switch (fields.first) {
        case 'TOTAL':
          final total = int.tryParse(fields.elementAtOrNull(1) ?? '') ?? 0;
          onEvent(
            ConversionEvent(
              type: ConversionEventType.progress,
              message: '准备处理 $total 个文件',
              current: 0,
              total: total,
            ),
          );
        case 'PROGRESS':
          final current = int.tryParse(fields.elementAtOrNull(1) ?? '') ?? 0;
          final total = int.tryParse(fields.elementAtOrNull(2) ?? '') ?? 0;
          final name = fields.elementAtOrNull(3) ?? '';
          onEvent(
            ConversionEvent(
              type: ConversionEventType.progress,
              message: '$current / $total  $name',
              current: current,
              total: total,
            ),
          );
        case 'OUTPUT':
          final outputPath = fields.skip(1).join('\t');
          onEvent(
            ConversionEvent(
              type: ConversionEventType.output,
              message: '已生成 ${p.basename(outputPath)}',
              outputPath: outputPath,
            ),
          );
        case 'PREVIEW':
          final previewPath = fields.skip(1).join('\t');
          onEvent(
            ConversionEvent(
              type: ConversionEventType.preview,
              message: '三维预览数据已生成',
              previewPath: previewPath,
            ),
          );
        case 'SUMMARY':
          written = int.tryParse(fields.elementAtOrNull(1) ?? '') ?? 0;
          skipped = int.tryParse(fields.elementAtOrNull(2) ?? '') ?? 0;
          failed = int.tryParse(fields.elementAtOrNull(3) ?? '') ?? 0;
          onEvent(
            ConversionEvent(
              type: ConversionEventType.summary,
              message: '完成 $written，跳过 $skipped，失败 $failed',
              written: written,
              skipped: skipped,
              failed: failed,
              isError: failed > 0,
            ),
          );
        default:
          if (line.trim().isNotEmpty) {
            onEvent(
              ConversionEvent(
                type: ConversionEventType.log,
                message: line,
                isError: isError,
              ),
            );
          }
      }
    }

    final pumps = <Future<void>>[
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .forEach((line) => handleLine(line, isError: false)),
      process.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .forEach((line) => handleLine(line, isError: true)),
    ];
    final exitCode = await process.exitCode;
    await Future.wait(pumps);

    return ConversionResult(
      exitCode: exitCode,
      written: written,
      skipped: skipped,
      failed: failed,
    );
  }

  Future<_BackendPaths> _resolveBackend() async {
    final exeDirectory = File(Platform.resolvedExecutable).parent.path;
    final candidates = <String>[
      p.join(exeDirectory, 'backend'),
      p.join(Directory.current.path, 'backend'),
      p.join(Directory.current.path, 'app', 'backend'),
    ];
    for (final candidate in candidates) {
      final directory = Directory(candidate);
      final python = File(p.join(directory.path, 'runtime', 'python.exe'));
      final script = File(p.join(directory.path, 'datx_png.py'));
      if (await directory.exists() &&
          await python.exists() &&
          await script.exists()) {
        return _BackendPaths(
          directory: directory,
          python: python,
          script: script,
        );
      }
    }
    throw FileSystemException(
      '找不到 backend/runtime/python.exe。请使用完整发布目录，或运行打包脚本。',
    );
  }
}

class _BackendPaths {
  const _BackendPaths({
    required this.directory,
    required this.python,
    required this.script,
  });

  final Directory directory;
  final File python;
  final File script;
}
