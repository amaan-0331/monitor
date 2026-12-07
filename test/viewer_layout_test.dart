import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:monitor/monitor.dart';

void main() {
  testWidgets('wide layout shows details inline, narrow uses bottom sheet', (
    tester,
  ) async {
    Monitor.init();
    Monitor.instance.clearLogs();
    Monitor.info('hello world');

    Future<void> pumpAt(Size size) async {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpWidget(const MaterialApp(home: MonitorView()));
      await tester.pumpAndSettle();
    }

    // Wide
    await pumpAt(const Size(1400, 900));
    expect(find.text('Select a log to see details'), findsOneWidget);
    await tester.tap(find.text('hello world').first);
    await tester.pumpAndSettle();
    expect(find.text('Select a log to see details'), findsNothing);
    expect(find.text('Message'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);

    // Narrow
    await pumpAt(const Size(420, 900));
    expect(find.text('Select a log to see details'), findsNothing);
    await tester.tap(find.text('hello world').first);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsOneWidget);

    await tester.binding.setSurfaceSize(null);
  });
}
