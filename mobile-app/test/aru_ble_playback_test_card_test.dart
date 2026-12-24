import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:bird_monitoring_app/widgets/aru_ble_playback_test_card.dart';

void main() {
  testWidgets('playback test requires an authenticated BLE connection', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AruBlePlaybackTestCard(
            isConnectedAndAuthenticated: false,
            onRunTest: () async {},
          ),
        ),
      ),
    );

    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );
    expect(
      find.text(
        'Connect and authenticate this ARU over BLE to check playback-test support.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('unsupported firmware is reported without claiming playback', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AruBlePlaybackTestCard(
            isConnectedAndAuthenticated: true,
            onRunTest: () async {
              throw UnsupportedError(
                'The current ARU firmware does not support the BLE speaker-test command.',
              );
            },
          ),
        ),
      ),
    );

    await tester.tap(find.text('Run BLE playback test'));
    await tester.pumpAndSettle();

    expect(find.text('Unsupported'), findsOneWidget);
    expect(
      find.textContaining('No command was sent to the ARU.'),
      findsOneWidget,
    );
    expect(find.text('Test command completed.'), findsNothing);
  });
}
