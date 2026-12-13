import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:datx_studio/main.dart';

void main() {
  testWidgets('shows the DATX conversion workspace', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 820));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const DatxStudioApp());
    await tester.pumpAndSettle();

    expect(find.text('DATX Studio'), findsOneWidget);
    expect(find.text('处理参数'), findsOneWidget);
    expect(find.text('去除形状'), findsOneWidget);
    expect(find.textContaining('高斯样条固定'), findsOneWidget);
    expect(find.text('处理顺序'), findsNothing);
    expect(find.text('截止波长'), findsOneWidget);
    expect(find.text('短截止波长'), findsNothing);
    expect(find.text('长截止波长'), findsNothing);
    expect(find.text('开始导出'), findsOneWidget);
    expect(find.text('80 µm'), findsOneWidget);
    expect(find.text('800 µm'), findsOneWidget);
    expect(find.text('三维预览精度'), findsOneWidget);
    expect(find.text('三维高度比例'), findsOneWidget);
    expect(find.text('Zygo 参考'), findsOneWidget);
  });

  testWidgets('switches to fixed colour limits', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const DatxStudioApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('最低到最高'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自定义固定范围').last);
    await tester.pumpAndSettle();

    expect(find.text('下限'), findsOneWidget);
    expect(find.text('上限'), findsOneWidget);
  });
}
