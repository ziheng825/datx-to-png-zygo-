import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:datx_studio/models/surface_preview.dart';
import 'package:datx_studio/widgets/interactive_surface_view.dart';

void main() {
  test('parses a lightweight surface grid', () {
    final data = SurfacePreviewData.fromJson({
      'source': 'sample',
      'spacingXUm': 1.2,
      'spacingYUm': 1.2,
      'scaleMinUm': -2.0,
      'scaleMaxUm': 3.0,
      'centerSpanUm': 0.8,
      'palette': 'zygo',
      'colors': ['#0000ff', '#00ff00', '#ff0000'],
      'z': [
        [-1.0, null, 0.5],
        [0.1, 1.2, 2.4],
      ],
    });

    expect(data.rows, 2);
    expect(data.columns, 3);
    expect(data.heights[0][1], isNull);
    expect(data.palette, 'zygo');
    expect(data.colorTable.length, 3);
    expect(data.centerSpanUm, 0.8);
  });

  testWidgets('renders the interactive surface view', (tester) async {
    final data = SurfacePreviewData.fromJson({
      'source': 'sample',
      'spacingXUm': 1.0,
      'spacingYUm': 1.0,
      'scaleMinUm': -1.0,
      'scaleMaxUm': 1.0,
      'palette': 'c1',
      'colors': ['#4f7190', '#d8c87e', '#b66b67'],
      'z': [
        [-0.6, -0.2, 0.1],
        [-0.1, 0.3, 0.8],
        [0.2, 0.5, 0.9],
      ],
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 320,
            child: InteractiveSurfaceView(data: data),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CustomPaint), findsWidgets);
    await tester.drag(
      find.byType(InteractiveSurfaceView),
      const Offset(30, -20),
    );
    await tester.pump();
    final center = tester.getCenter(find.byType(InteractiveSurfaceView));
    await tester.sendEventToBinding(
      PointerScrollEvent(position: center, scrollDelta: const Offset(0, -120)),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
