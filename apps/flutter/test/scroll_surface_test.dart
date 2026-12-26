import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mipb_infochecker/ui/scroll_surface.dart';

void main() {
  testWidgets('顶栏透出色块轮廓，正文保持清晰，底部渐隐限于导航区', (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.square(
            dimension: 200,
            child: RepaintBoundary(
              key: key,
              child: const MediaQuery(
                data: MediaQueryData(padding: EdgeInsets.only(top: 100, bottom: 56)),
                child: ScrollSurface(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: ColoredBox(color: Colors.black)),
                      Expanded(child: ColoredBox(color: Colors.white)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = (await image.toByteData())!;
      image.dispose();
      int red(int x, int y) => bytes.getUint8((y * 200 + x) * 4);
      int contrast(int y) => red(100, y) - red(99, y);

      // 实色遮挡会抹平两侧色差，单纯半透明遮罩会保留黑白分界线。
      for (final y in [0, 50, 72, 80]) {
        expect(red(150, y) - red(50, y), greaterThan(100));
        expect(contrast(y), lessThan(50));
      }
      // 从标题下方到正文逐渐恢复清晰度，整段使用与底部相反的渐变方向。
      final ramp = [
        for (final y in [72, 80, 86, 90, 96, 100, 104]) contrast(y),
      ];
      for (var i = 1; i < ramp.length; i++) {
        expect(ramp[i], greaterThan(ramp[i - 1] + 10));
      }
      expect(contrast(90), inExclusiveRange(70, 180));
      expect(contrast(104), 255);
      expect(contrast(143), 255);
      expect(contrast(160), inExclusiveRange(150, 255));
      expect(contrast(190), lessThan(24));
    });
  });
}
