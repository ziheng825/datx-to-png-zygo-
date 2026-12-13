import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'models/conversion_settings.dart';
import 'models/surface_preview.dart';
import 'services/conversion_service.dart';
import 'services/native_dialog_service.dart';
import 'widgets/interactive_surface_view.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _dialogs = NativeDialogService();
  final _converter = ConversionService();
  final _outputController = TextEditingController();
  final _cutoffController = TextEditingController(text: '800');
  final _minController = TextEditingController();
  final _maxController = TextEditingController();
  final _logController = ScrollController();

  final List<String> _inputs = [];
  final List<_LogEntry> _logs = [];

  bool _removePlane = true;
  bool _filterEnabled = true;
  bool _fillMissing = true;
  bool _hideFooter = false;
  bool _overwrite = false;
  bool _running = false;
  ScaleMode _scaleMode = ScaleMode.minmax;
  HeightUnit _heightUnit = HeightUnit.auto;
  PalettePreset _palette = PalettePreset.zygo;
  int _previewResolution = 240;
  double _verticalScale = .55;
  int _current = 0;
  int _total = 0;
  int _written = 0;
  int _skipped = 0;
  int _failed = 0;
  String? _previewPath;
  String? _previewJsonPath;
  SurfacePreviewData? _surfacePreview;
  _PreviewMode _previewMode = _PreviewMode.surface3d;
  Process? _activeProcess;

  @override
  void dispose() {
    _outputController.dispose();
    _cutoffController.dispose();
    _minController.dispose();
    _maxController.dispose();
    _logController.dispose();
    super.dispose();
  }

  Future<void> _addFiles() async {
    try {
      final files = await _dialogs.pickDatxFiles();
      if (!mounted || files.isEmpty) {
        return;
      }
      setState(() {
        for (final file in files) {
          final normalized = p.normalize(p.absolute(file));
          if (!_inputs.contains(normalized)) {
            _inputs.add(normalized);
          }
        }
        if (_outputController.text.trim().isEmpty) {
          _outputController.text = p.join(p.dirname(files.first), 'DATX_PNG');
        }
      });
    } catch (error) {
      _showError('无法打开文件选择器：$error');
    }
  }

  Future<void> _addFolder() async {
    try {
      final folder = await _dialogs.pickInputDirectory();
      if (!mounted || folder == null) {
        return;
      }
      final normalized = p.normalize(p.absolute(folder));
      setState(() {
        if (!_inputs.contains(normalized)) {
          _inputs.add(normalized);
        }
        if (_outputController.text.trim().isEmpty) {
          _outputController.text = p.join(normalized, 'DATX_PNG');
        }
      });
    } catch (error) {
      _showError('无法打开文件夹选择器：$error');
    }
  }

  Future<void> _chooseOutput() async {
    try {
      final folder = await _dialogs.pickOutputDirectory();
      if (mounted && folder != null) {
        setState(() => _outputController.text = folder);
      }
    } catch (error) {
      _showError('无法选择输出目录：$error');
    }
  }

  Future<void> _runConversion() async {
    final cutoff = double.tryParse(_cutoffController.text.trim());
    final min = double.tryParse(_minController.text.trim());
    final max = double.tryParse(_maxController.text.trim());
    if (_inputs.isEmpty) {
      _showError('请先添加 DATX 文件或文件夹。');
      return;
    }
    if (_outputController.text.trim().isEmpty) {
      _showError('请选择输出目录。');
      return;
    }
    if (_filterEnabled && (cutoff == null || !cutoff.isFinite || cutoff <= 0)) {
      _showError('滤波截止波长必须是大于 0 的数值。');
      return;
    }
    if (_scaleMode == ScaleMode.fixed &&
        (min == null || max == null || min >= max)) {
      _showError('固定色标范围的下限必须小于上限。');
      return;
    }

    setState(() {
      _running = true;
      _current = 0;
      _total = 0;
      _written = 0;
      _skipped = 0;
      _failed = 0;
      _previewPath = null;
      _surfacePreview = null;
      _previewMode = _PreviewMode.surface3d;
      _logs.clear();
    });
    _appendLog('开始处理，共 ${_inputs.length} 个输入路径');
    _previewJsonPath = p.join(
      Directory.systemTemp.path,
      'datx_studio_preview_${DateTime.now().microsecondsSinceEpoch}.json',
    );

    final settings = ConversionSettings(
      outputDirectory: _outputController.text.trim(),
      previewJsonPath: _previewJsonPath!,
      previewResolution: _previewResolution,
      filterEnabled: _filterEnabled,
      filterPeriodUm: cutoff ?? 800,
      removePlane: _removePlane,
      fillMissing: _fillMissing,
      palette: _palette,
      scaleMode: _scaleMode,
      heightUnit: _heightUnit,
      hideFooter: _hideFooter,
      overwrite: _overwrite,
      fixedMinUm: min,
      fixedMaxUm: max,
    );

    try {
      final result = await _converter.convert(
        inputs: List.unmodifiable(_inputs),
        settings: settings,
        onStarted: (process) => _activeProcess = process,
        onEvent: (event) {
          if (!mounted) {
            return;
          }
          switch (event.type) {
            case ConversionEventType.progress:
              setState(() {
                _current = event.current ?? _current;
                _total = event.total ?? _total;
              });
            case ConversionEventType.output:
              setState(() => _previewPath = event.outputPath);
              _appendLog(event.message);
            case ConversionEventType.preview:
              unawaited(_loadSurfacePreview(event.previewPath));
            case ConversionEventType.summary:
              setState(() {
                _written = event.written;
                _skipped = event.skipped;
                _failed = event.failed;
              });
              _appendLog(event.message, error: event.isError);
            case ConversionEventType.log:
              _appendLog(event.message, error: event.isError);
          }
        },
      );
      if (!mounted) {
        return;
      }
      setState(() {
        _written = result.written;
        _skipped = result.skipped;
        _failed = result.failed;
      });
      if (result.successful) {
        _appendLog('任务完成');
      } else {
        _appendLog('任务结束，存在 ${result.failed} 个失败文件', error: true);
      }
    } catch (error) {
      if (mounted) {
        _appendLog('运行失败：$error', error: true);
        _showError('运行失败：$error');
      }
    } finally {
      if (mounted) {
        setState(() {
          _running = false;
          _activeProcess = null;
        });
      }
    }
  }

  Future<void> _loadSurfacePreview(String? path) async {
    if (path == null) {
      return;
    }
    try {
      final file = File(path);
      if (!await file.exists()) {
        return;
      }
      final payload = jsonDecode(await file.readAsString());
      final preview = SurfacePreviewData.fromJson(
        payload as Map<String, dynamic>,
      );
      if (mounted) {
        setState(() {
          _surfacePreview = preview;
          _previewMode = _PreviewMode.surface3d;
        });
      }
    } catch (error) {
      _appendLog('三维预览加载失败：$error', error: true);
    }
  }

  void _cancelConversion() {
    final process = _activeProcess;
    if (process == null) {
      return;
    }
    process.kill();
    _appendLog('已请求取消当前任务');
  }

  void _appendLog(String message, {bool error = false}) {
    if (!mounted) {
      return;
    }
    final now = DateTime.now();
    final stamp =
        '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
    setState(() => _logs.add(_LogEntry('$stamp  $message', error)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logController.hasClients) {
        _logController.animateTo(
          _logController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showError(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: const Color(0xFF8A3D35),
        ),
      );
  }

  void _resetSettings() {
    setState(() {
      _removePlane = true;
      _filterEnabled = true;
      _fillMissing = true;
      _hideFooter = false;
      _overwrite = false;
      _scaleMode = ScaleMode.minmax;
      _heightUnit = HeightUnit.auto;
      _palette = PalettePreset.zygo;
      _previewResolution = 240;
      _verticalScale = .55;
      _cutoffController.text = '800';
      _minController.clear();
      _maxController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          _buildHeader(context),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 1040;
                if (wide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 374,
                        child: ColoredBox(
                          color: const Color(0xFFF8FAF9),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.fromLTRB(22, 20, 22, 28),
                            child: _buildSettings(),
                          ),
                        ),
                      ),
                      const VerticalDivider(),
                      Expanded(child: _buildWorkspace(expanded: true)),
                    ],
                  );
                }
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: _panelDecoration(),
                        child: _buildSettings(),
                      ),
                      const SizedBox(height: 14),
                      _buildWorkspace(expanded: false),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      height: 72,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFD8DFDC))),
      ),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFF245A54),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Icon(Icons.stacked_line_chart, color: Colors.white),
          ),
          const SizedBox(width: 12),
          const Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'DATX Studio',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              Text(
                'ZYGO 表面形貌离线导出',
                style: TextStyle(fontSize: 12, color: Color(0xFF66716D)),
              ),
            ],
          ),
          const Spacer(),
          _StatusPill(running: _running, failed: _failed),
        ],
      ),
    );
  }

  Widget _buildSettings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Text(
              '处理参数',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            const Spacer(),
            IconButton(
              tooltip: '恢复默认参数',
              onPressed: _running ? null : _resetSettings,
              icon: const Icon(Icons.restart_alt, size: 20),
            ),
          ],
        ),
        const SizedBox(height: 8),
        _SwitchRow(
          title: '去除形状',
          subtitle: '表面类型：平面 · Sigma 裁剪关闭',
          value: _removePlane,
          onChanged: _running
              ? null
              : (value) => setState(() => _removePlane = value),
        ),
        _SwitchRow(
          title: '高通滤波',
          subtitle: '样条 · 高通 · 高斯样条固定',
          value: _filterEnabled,
          onChanged: _running
              ? null
              : (value) => setState(() => _filterEnabled = value),
        ),
        AnimatedOpacity(
          opacity: _filterEnabled ? 1 : 0.45,
          duration: const Duration(milliseconds: 160),
          child: IgnorePointer(
            ignoring: !_filterEnabled || _running,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 12),
              child: Column(
                children: [
                  TextField(
                    controller: _cutoffController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: '截止波长',
                      suffixText: 'µm',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final value in [80.0, 200.0, 800.0])
              ChoiceChip(
                label: Text('${value.toInt()} µm'),
                selected:
                    double.tryParse(_cutoffController.text.trim()) == value,
                onSelected: _running
                    ? null
                    : (_) {
                        setState(
                          () => _cutoffController.text = value.toString(),
                        );
                      },
              ),
          ],
        ),
        const SizedBox(height: 6),
        _SwitchRow(
          title: '数据填充',
          subtitle: '填充内部和外部缺测',
          value: _fillMissing,
          onChanged: _running
              ? null
              : (value) => setState(() => _fillMissing = value),
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<int>(
          initialValue: _previewResolution,
          decoration: const InputDecoration(labelText: '三维预览精度'),
          items: const [
            DropdownMenuItem(value: 160, child: Text('标准（160）')),
            DropdownMenuItem(value: 240, child: Text('高清（240）')),
            DropdownMenuItem(value: 320, child: Text('超清（320）')),
          ],
          onChanged: _running
              ? null
              : (value) {
                  if (value != null) {
                    setState(() => _previewResolution = value);
                  }
                },
        ),
        const SizedBox(height: 10),
        DropdownButtonFormField<double>(
          initialValue: _verticalScale,
          decoration: const InputDecoration(labelText: '三维高度比例'),
          items: const [
            DropdownMenuItem(value: .35, child: Text('较平（35%）')),
            DropdownMenuItem(value: .55, child: Text('标准（55%）')),
            DropdownMenuItem(value: .80, child: Text('增强（80%）')),
            DropdownMenuItem(value: 1.20, child: Text('明显（120%）')),
          ],
          onChanged: (value) {
            if (value != null) {
              setState(() => _verticalScale = value);
            }
          },
        ),
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Divider(),
        ),
        const Text(
          '配色',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.maxWidth - 8) / 2;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final palette in PalettePreset.values)
                  SizedBox(
                    width: width,
                    child: _PaletteChoice(
                      palette: palette,
                      selected: _palette == palette,
                      enabled: !_running,
                      onTap: () => setState(() => _palette = palette),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<ScaleMode>(
          initialValue: _scaleMode,
          decoration: const InputDecoration(labelText: '色标范围'),
          items: [
            for (final mode in ScaleMode.values)
              DropdownMenuItem(value: mode, child: Text(mode.label)),
          ],
          onChanged: _running
              ? null
              : (value) {
                  if (value != null) {
                    setState(() => _scaleMode = value);
                  }
                },
        ),
        if (_scaleMode == ScaleMode.fixed) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _minController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: '下限',
                    suffixText: 'µm',
                  ),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: TextField(
                  controller: _maxController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: '上限',
                    suffixText: 'µm',
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        DropdownButtonFormField<HeightUnit>(
          initialValue: _heightUnit,
          decoration: const InputDecoration(labelText: '高度单位'),
          items: [
            for (final unit in HeightUnit.values)
              DropdownMenuItem(value: unit, child: Text(unit.label)),
          ],
          onChanged: _running
              ? null
              : (value) {
                  if (value != null) {
                    setState(() => _heightUnit = value);
                  }
                },
        ),
        const SizedBox(height: 8),
        _SwitchRow(
          title: '隐藏底部处理说明',
          subtitle: '色标与坐标保持不变',
          value: _hideFooter,
          onChanged: _running
              ? null
              : (value) => setState(() => _hideFooter = value),
        ),
        _SwitchRow(
          title: '覆盖已有 PNG',
          subtitle: '关闭时跳过同名结果',
          value: _overwrite,
          onChanged: _running
              ? null
              : (value) => setState(() => _overwrite = value),
        ),
      ],
    );
  }

  Widget _buildWorkspace({required bool expanded}) {
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildInputSection(),
        const SizedBox(height: 14),
        _buildOutputSection(),
        const SizedBox(height: 14),
        _buildRunStrip(),
        const SizedBox(height: 14),
        if (expanded)
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(flex: 5, child: _buildPreviewPanel()),
                const SizedBox(width: 14),
                Expanded(flex: 6, child: _buildLogPanel()),
              ],
            ),
          )
        else ...[
          SizedBox(height: 320, child: _buildPreviewPanel()),
          const SizedBox(height: 14),
          SizedBox(height: 300, child: _buildLogPanel()),
        ],
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        expanded ? 22 : 0,
        20,
        expanded ? 22 : 0,
        22,
      ),
      child: content,
    );
  }

  Widget _buildInputSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                '输入',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 9),
              _CountBadge('${_inputs.length} 个路径'),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: _running ? null : _addFiles,
                icon: const Icon(Icons.note_add_outlined, size: 18),
                label: const Text('选择文件'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _running ? null : _addFolder,
                icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                label: const Text('添加文件夹'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 126,
            decoration: BoxDecoration(
              color: const Color(0xFFF6F8F7),
              border: Border.all(color: const Color(0xFFDDE4E1)),
              borderRadius: BorderRadius.circular(6),
            ),
            child: _inputs.isEmpty
                ? const Center(
                    child: Text(
                      '尚未添加 DATX 文件或目录',
                      style: TextStyle(color: Color(0xFF7B8682)),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    itemCount: _inputs.length,
                    separatorBuilder: (_, _) =>
                        const Divider(indent: 42, endIndent: 10),
                    itemBuilder: (context, index) {
                      final path = _inputs[index];
                      final isDirectory = FileSystemEntity.isDirectorySync(
                        path,
                      );
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          isDirectory
                              ? Icons.folder_outlined
                              : Icons.description_outlined,
                          size: 20,
                          color: const Color(0xFF3E716A),
                        ),
                        title: Text(
                          p.basename(path),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          path,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11),
                        ),
                        trailing: IconButton(
                          tooltip: '移除',
                          onPressed: _running
                              ? null
                              : () => setState(() => _inputs.removeAt(index)),
                          icon: const Icon(Icons.close, size: 18),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildOutputSection() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _panelDecoration(),
      child: Row(
        children: [
          const Icon(Icons.drive_folder_upload_outlined, size: 21),
          const SizedBox(width: 10),
          const Text('输出目录', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(width: 14),
          Expanded(
            child: TextField(
              controller: _outputController,
              readOnly: true,
              decoration: const InputDecoration(hintText: '选择 PNG 保存位置'),
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: _running ? null : _chooseOutput,
            child: const Text('浏览'),
          ),
        ],
      ),
    );
  }

  Widget _buildRunStrip() {
    final progress = _total == 0 ? 0.0 : (_current / _total).clamp(0.0, 1.0);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFFCFDFC),
        border: Border.all(color: const Color(0xFFD5DEDA)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 50,
            height: 50,
            child: Stack(
              alignment: Alignment.center,
              children: [
                CircularProgressIndicator(
                  value: _running ? progress : (_total > 0 ? 1 : 0),
                  strokeWidth: 4,
                  color: const Color(0xFF2F655F),
                  backgroundColor: const Color(0xFFE2E8E5),
                ),
                Icon(
                  _running ? Icons.auto_awesome_motion : Icons.insights,
                  size: 20,
                  color: const Color(0xFF2F655F),
                ),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _running
                      ? '正在处理 $_current / $_total'
                      : _total > 0
                      ? '完成 $_written，跳过 $_skipped，失败 $_failed'
                      : '等待开始',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 7),
                LinearProgressIndicator(
                  value: _running ? progress : (_total > 0 ? 1 : 0),
                  minHeight: 5,
                  borderRadius: BorderRadius.circular(3),
                  backgroundColor: const Color(0xFFE4E9E7),
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          if (_running)
            OutlinedButton.icon(
              onPressed: _cancelConversion,
              icon: const Icon(Icons.stop_circle_outlined, size: 19),
              label: const Text('取消'),
            )
          else
            FilledButton.icon(
              onPressed: _runConversion,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('开始导出'),
            ),
        ],
      ),
    );
  }

  Widget _buildPreviewPanel() {
    return Container(
      decoration: _panelDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAF9),
              border: Border(bottom: BorderSide(color: Color(0xFFDDE4E1))),
            ),
            child: Row(
              children: [
                const Text(
                  '结果预览',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                _PreviewModeButton(
                  tooltip: 'PNG 预览',
                  icon: Icons.image_outlined,
                  selected: _previewMode == _PreviewMode.png,
                  onTap: () {
                    setState(() => _previewMode = _PreviewMode.png);
                  },
                ),
                const SizedBox(width: 4),
                _PreviewModeButton(
                  tooltip: '交互三维预览',
                  icon: Icons.view_in_ar_outlined,
                  selected: _previewMode == _PreviewMode.surface3d,
                  onTap: () {
                    setState(() => _previewMode = _PreviewMode.surface3d);
                  },
                ),
                if (_previewPath != null)
                  IconButton(
                    tooltip: '在资源管理器中显示',
                    onPressed: () => _dialogs.revealInExplorer(_previewPath!),
                    icon: const Icon(Icons.open_in_new, size: 18),
                  ),
              ],
            ),
          ),
          Expanded(
            child: switch (_previewMode) {
              _PreviewMode.surface3d =>
                _surfacePreview == null
                    ? const _EmptyPreview(threeDimensional: true)
                    : Stack(
                        children: [
                          Positioned.fill(
                            child: InteractiveSurfaceView(
                              key: ValueKey(_surfacePreview!.source),
                              data: _surfacePreview!,
                              verticalScale: _verticalScale,
                            ),
                          ),
                          Positioned(
                            left: 10,
                            bottom: 8,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.88),
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: const Color(0xFFD7DFDC),
                                ),
                              ),
                              child: Text(
                                _surfacePreview!.source,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF59645F),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              _PreviewMode.png =>
                _previewPath == null
                    ? const _EmptyPreview()
                    : Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: ColoredBox(
                                color: Colors.white,
                                child: Image.file(
                                  File(_previewPath!),
                                  fit: BoxFit.contain,
                                  filterQuality: FilterQuality.medium,
                                  errorBuilder: (_, _, _) => const Center(
                                    child: Text('预览加载失败，可在输出目录中打开 PNG'),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              p.basename(_previewPath!),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF5F6B67),
                              ),
                            ),
                          ],
                        ),
                      ),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildLogPanel() {
    return Container(
      decoration: _panelDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAF9),
              border: Border(bottom: BorderSide(color: Color(0xFFDDE4E1))),
            ),
            child: Row(
              children: [
                const Text(
                  '运行日志',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _running || _logs.isEmpty
                      ? null
                      : () => setState(_logs.clear),
                  icon: const Icon(Icons.delete_sweep_outlined, size: 17),
                  label: const Text('清空'),
                ),
              ],
            ),
          ),
          Expanded(
            child: _logs.isEmpty
                ? const Center(
                    child: Text(
                      '运行后将在此显示处理日志',
                      style: TextStyle(color: Color(0xFF7B8682)),
                    ),
                  )
                : Container(
                    width: double.infinity,
                    color: const Color(0xFF17211E),
                    child: ListView.builder(
                      controller: _logController,
                      padding: const EdgeInsets.all(13),
                      itemCount: _logs.length,
                      itemBuilder: (context, index) {
                        final entry = _logs[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 7),
                          child: SelectableText(
                            entry.text,
                            style: TextStyle(
                              fontFamily: 'Consolas',
                              fontSize: 12,
                              height: 1.35,
                              color: entry.error
                                  ? const Color(0xFFFF9A8D)
                                  : const Color(0xFFC9D7D1),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  BoxDecoration _panelDecoration() {
    return BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFD8E0DD)),
      borderRadius: BorderRadius.circular(8),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF74807B),
                  ),
                ),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _PaletteChoice extends StatelessWidget {
  const _PaletteChoice({
    required this.palette,
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final PalettePreset palette;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = _paletteColors[palette]!;
    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Material(
        color: selected ? const Color(0xFFEAF3F0) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(
            color: selected ? const Color(0xFF2F655F) : const Color(0xFFD6DFDC),
            width: selected ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(9),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 8,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(2),
                    gradient: LinearGradient(colors: colors),
                  ),
                ),
                const SizedBox(height: 7),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        palette.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: selected
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                    if (selected)
                      const Icon(
                        Icons.check_circle,
                        size: 15,
                        color: Color(0xFF2F655F),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.running, required this.failed});

  final bool running;
  final int failed;

  @override
  Widget build(BuildContext context) {
    final color = running
        ? const Color(0xFF2F655F)
        : failed > 0
        ? const Color(0xFF9A4938)
        : const Color(0xFF63706B);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        border: Border.all(color: color.withValues(alpha: 0.25)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 7),
          Text(
            running
                ? '处理中'
                : failed > 0
                ? '有失败项'
                : '就绪',
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _CountBadge extends StatelessWidget {
  const _CountBadge(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF1EF),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, color: Color(0xFF52625D)),
      ),
    );
  }
}

class _PreviewModeButton extends StatelessWidget {
  const _PreviewModeButton({
    required this.tooltip,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: selected ? const Color(0xFFE7F0ED) : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(5),
          side: BorderSide(
            color: selected ? const Color(0xFF9CB7B0) : Colors.transparent,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(5),
          child: SizedBox(
            width: 32,
            height: 30,
            child: Icon(
              icon,
              size: 18,
              color: selected
                  ? const Color(0xFF2F655F)
                  : const Color(0xFF6D7874),
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyPreview extends StatelessWidget {
  const _EmptyPreview({this.threeDimensional = false});

  final bool threeDimensional;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            threeDimensional ? Icons.view_in_ar_outlined : Icons.image_outlined,
            size: 42,
            color: const Color(0xFFA0AAA6),
          ),
          const SizedBox(height: 10),
          Text(
            threeDimensional ? '导出完成后加载交互三维预览' : '导出完成后显示第一张 PNG',
            style: const TextStyle(color: Color(0xFF7B8682)),
          ),
        ],
      ),
    );
  }
}

enum _PreviewMode { png, surface3d }

class _LogEntry {
  const _LogEntry(this.text, this.error);

  final String text;
  final bool error;
}

const _paletteColors = <PalettePreset, List<Color>>{
  PalettePreset.zygo: [
    Color(0xFF0004D9),
    Color(0xFF017F59),
    Color(0xFF4AD406),
    Color(0xFFDBBA07),
    Color(0xFFDE5005),
    Color(0xFFDC0D07),
  ],
  PalettePreset.c1: [
    Color(0xFF4F7190),
    Color(0xFF78AFB9),
    Color(0xFFD8C87E),
    Color(0xFFE9B079),
    Color(0xFFB66B67),
  ],
  PalettePreset.viridis: [
    Color(0xFF440154),
    Color(0xFF31688E),
    Color(0xFF35B779),
    Color(0xFFFDE725),
  ],
  PalettePreset.turbo: [
    Color(0xFF30123B),
    Color(0xFF28BCEB),
    Color(0xFFA2FC3C),
    Color(0xFFFB8022),
    Color(0xFF7A0403),
  ],
  PalettePreset.rdbu: [
    Color(0xFF2166AC),
    Color(0xFF67A9CF),
    Color(0xFFF7F7F7),
    Color(0xFFEF8A62),
    Color(0xFFB2182B),
  ],
  PalettePreset.coolwarm: [
    Color(0xFF3B4CC0),
    Color(0xFF8DB0FE),
    Color(0xFFF7F7F7),
    Color(0xFFF4987A),
    Color(0xFFB40426),
  ],
  PalettePreset.greys: [
    Color(0xFFFFFFFF),
    Color(0xFFBDBDBD),
    Color(0xFF636363),
    Color(0xFF000000),
  ],
  PalettePreset.terrain: [
    Color(0xFF333399),
    Color(0xFF00A884),
    Color(0xFFFEDC00),
    Color(0xFFA6611A),
    Color(0xFF7A3B12),
  ],
};
