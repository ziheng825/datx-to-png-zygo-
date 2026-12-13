enum ScaleMode { minmax, maxabs, p99, fixed }

enum HeightUnit { auto, nm, um }

enum PalettePreset { zygo, c1, viridis, turbo, rdbu, coolwarm, greys, terrain }

extension ScaleModeLabel on ScaleMode {
  String get label => switch (this) {
    ScaleMode.minmax => '最低到最高',
    ScaleMode.maxabs => '正负最大值',
    ScaleMode.p99 => '99% 表面细节',
    ScaleMode.fixed => '自定义固定范围',
  };

  String get backendValue => switch (this) {
    ScaleMode.minmax => 'minmax',
    ScaleMode.maxabs => 'maxabs',
    ScaleMode.p99 => 'p99',
    ScaleMode.fixed => 'minmax',
  };
}

extension HeightUnitLabel on HeightUnit {
  String get label => switch (this) {
    HeightUnit.auto => '自动',
    HeightUnit.nm => '纳米 nm',
    HeightUnit.um => '微米 µm',
  };

  String get backendValue => name;
}

extension PalettePresetLabel on PalettePreset {
  String get label => switch (this) {
    PalettePreset.zygo => 'Zygo 参考',
    PalettePreset.c1 => 'C1 雾蓝砖红',
    PalettePreset.viridis => 'Viridis',
    PalettePreset.turbo => 'Turbo',
    PalettePreset.rdbu => '冷暖 RdBu',
    PalettePreset.coolwarm => 'Coolwarm',
    PalettePreset.greys => '灰度',
    PalettePreset.terrain => '地形',
  };
}

class ConversionSettings {
  const ConversionSettings({
    required this.outputDirectory,
    required this.previewJsonPath,
    required this.previewResolution,
    required this.filterEnabled,
    required this.filterPeriodUm,
    required this.removePlane,
    required this.fillMissing,
    required this.palette,
    required this.scaleMode,
    required this.heightUnit,
    required this.hideFooter,
    required this.overwrite,
    this.fixedMinUm,
    this.fixedMaxUm,
  });

  final String outputDirectory;
  final String previewJsonPath;
  final int previewResolution;
  final bool filterEnabled;
  final double filterPeriodUm;
  final bool removePlane;
  final bool fillMissing;
  final PalettePreset palette;
  final ScaleMode scaleMode;
  final HeightUnit heightUnit;
  final bool hideFooter;
  final bool overwrite;
  final double? fixedMinUm;
  final double? fixedMaxUm;
}
