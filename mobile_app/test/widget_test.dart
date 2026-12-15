
import 'package:flutter_test/flutter_test.dart';
import 'package:visionguide/main.dart';

void main() {
  testWidgets('VisionGuide app starts successfully',
          (WidgetTester tester) async {
        await tester.pumpWidget(const VisionGuideApp());
        await tester.pump();

        expect(find.byType(VisionGuideApp), findsOneWidget);
      });
}
