import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:bird_monitoring_app/screens/recordings/analysis_history_screen.dart';

void main() {
  testWidgets('analysis history preview opens a non-AI report', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: AnalysisHistoryScreen()));

    expect(find.text('Analysis history'), findsOneWidget);
    expect(find.text('Recording_001.wav'), findsOneWidget);
    expect(find.text('Processing'), findsOneWidget);
    expect(find.textContaining('Preview data only'), findsOneWidget);

    await tester.tap(find.text('Recording_001.wav'));
    await tester.pumpAndSettle();

    expect(find.text('Recording information'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('AI identification'), 300);
    await tester.pumpAndSettle();
    expect(find.text('AI identification'), findsOneWidget);
    expect(
      find.textContaining('AI identification is not connected'),
      findsOneWidget,
    );
    expect(find.text('Export PDF'), findsOneWidget);
  });
}
