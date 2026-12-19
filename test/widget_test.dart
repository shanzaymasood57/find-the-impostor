
import 'package:flutter_test/flutter_test.dart';
import 'package:find_the_impostor/main.dart';

void main() {
  testWidgets('Find The Impostor splash screen test',
          (WidgetTester tester) async {

        await tester.pumpWidget(
          const FindTheImpostorApp(),
        );

        expect(find.text('FIND THE'), findsOneWidget);
        expect(find.text('IMPOSTOR'), findsOneWidget);
        expect(
          find.text('TRUST NO ONE. FIND THE IMPOSTOR.'),
          findsOneWidget,
        );
        expect(find.text('INITIALIZING...'), findsOneWidget);
      });
}
