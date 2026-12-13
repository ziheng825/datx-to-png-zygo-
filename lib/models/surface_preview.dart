class SurfacePreviewData {
  const SurfacePreviewData({
    required this.source,
    required this.spacingXUm,
    required this.spacingYUm,
    required this.heights,
    required this.scaleMinUm,
    required this.scaleMaxUm,
    required this.centerSpanUm,
    required this.palette,
    required this.colorTable,
  });

  final String source;
  final double spacingXUm;
  final double spacingYUm;
  final List<List<double?>> heights;
  final double scaleMinUm;
  final double scaleMaxUm;
  final double centerSpanUm;
  final String palette;
  final List<List<int>> colorTable;

  int get rows => heights.length;
  int get columns => rows == 0 ? 0 : heights.first.length;

  factory SurfacePreviewData.fromJson(Map<String, dynamic> json) {
    final rows = (json['z'] as List<dynamic>)
        .map((row) {
          return (row as List<dynamic>)
              .map((value) {
                return value == null ? null : (value as num).toDouble();
              })
              .toList(growable: false);
        })
        .toList(growable: false);
    return SurfacePreviewData(
      source: json['source'] as String? ?? '',
      spacingXUm: (json['spacingXUm'] as num).toDouble(),
      spacingYUm: (json['spacingYUm'] as num).toDouble(),
      heights: rows,
      scaleMinUm: (json['scaleMinUm'] as num).toDouble(),
      scaleMaxUm: (json['scaleMaxUm'] as num).toDouble(),
      centerSpanUm:
          (json['centerSpanUm'] as num?)?.toDouble() ??
          ((json['scaleMaxUm'] as num).toDouble() -
                  (json['scaleMinUm'] as num).toDouble()) /
              20,
      palette: json['palette'] as String? ?? 'zygo',
      colorTable: ((json['colors'] as List<dynamic>?) ?? const [])
          .map((value) {
            final hex = (value as String).replaceFirst('#', '');
            return [
              int.parse(hex.substring(0, 2), radix: 16),
              int.parse(hex.substring(2, 4), radix: 16),
              int.parse(hex.substring(4, 6), radix: 16),
            ];
          })
          .toList(growable: false),
    );
  }
}
