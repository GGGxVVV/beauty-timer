import 'package:flutter_test/flutter_test.dart';
import 'package:beauty_timer/main.dart';

void main() {
  testWidgets('Beauty Timer smoke test', (WidgetTester tester) async {
    await tester.pumpWidget(const BeautyTimerApp());
    // タイトルは RichText（TextSpan）なので findRichText を有効にして探す
    expect(find.textContaining('Beauty', findRichText: true), findsOneWidget);
  });
}
