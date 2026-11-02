import 'package:flutter_test/flutter_test.dart';

import 'package:bird_monitoring_app/main.dart';

void main() {
  testWidgets('Home dashboard renders', (WidgetTester tester) async {
    await tester.pumpWidget(const BirdMonitoringApp());

    expect(find.text('Bird Acoustic Monitoring'), findsOneWidget);
    expect(find.text('Connect via BLE'), findsOneWidget);
  });
}
