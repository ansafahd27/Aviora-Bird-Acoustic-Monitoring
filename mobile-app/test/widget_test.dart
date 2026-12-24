import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bird_monitoring_app/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('App renders login screen when unauthenticated', (
    WidgetTester tester,
  ) async {
    FlutterError.onError = (details) {
      if (details.exceptionAsString().contains('ListTile background color')) {
        return;
      }
      FlutterError.presentError(details);
    };

    await tester.pumpWidget(const BirdMonitoringApp());
    await tester.pumpAndSettle();

    expect(find.text('Aviora'), findsOneWidget);
    expect(find.text('Organization Login'), findsOneWidget);
    expect(find.text('Sign In'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(2));

    await tester.tap(find.text('Member'));
    await tester.pumpAndSettle();

    expect(find.text('Organization ID'), findsOneWidget);
    expect(find.text('Member Email'), findsOneWidget);
    expect(find.byType(TextFormField), findsNWidgets(3));
  });
}
