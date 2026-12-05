import 'package:ble_mesh/app.dart';
import 'package:ble_mesh/core/di/service_locator.dart';
import 'package:ble_mesh/features/mesh/presentation/mesh_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpUntilFound(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  }
}

void main() {
  testWidgets('Onboarding creates identity and navigates across Comms, Contacts, Mesh Lab, and Radio', (tester) async {
    final services = await tester.runAsync(
      () => ServiceLocator.bootstrap(inMemoryDb: true, forceSimulation: true),
    );
    expect(services, isNotNull);

    await tester.pumpWidget(AetherMeshApp(services: services!));
    await tester.pump();

    expect(find.text('AETHERMESH'), findsOneWidget);
    expect(find.text('Generate Keys & Launch Radio'), findsOneWidget);

    await tester.ensureVisible(find.text('Generate Keys & Launch Radio'));
    await tester.pump();
    await tester.tap(find.text('Generate Keys & Launch Radio'));
    await _pumpUntilFound(tester, find.text('RANGER-01'));

    // Main app shell appears with 4 navigation tabs
    expect(find.text('RANGER-01'), findsOneWidget);
    expect(find.text('Comms'), findsOneWidget);
    expect(find.text('Contacts'), findsOneWidget);
    expect(find.text('Mesh Lab'), findsOneWidget);
    expect(find.text('Radio'), findsOneWidget);

    // Wait briefly for MeshController attachIdentity async DB load before sending
    await _pumpUntilFound(tester, find.text('RX ACTIVE'));

    // Send a broadcast message in Comms tab
    await tester.enterText(find.byType(TextField).first, 'Beacon test over BLE');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await _pumpUntilFound(tester, find.text('Beacon test over BLE'));
    expect(find.text('Beacon test over BLE'), findsOneWidget);

    // Visit Mesh Lab and run Phase 2 verification
    await tester.tap(find.text('Mesh Lab'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.scrollUntilVisible(
      find.text('PROTOCOL VERIFICATION LAB'),
      250,
      scrollable: find.descendant(
        of: find.byType(MeshScreen),
        matching: find.byType(Scrollable),
      ).first,
    );
    expect(find.text('PROTOCOL VERIFICATION LAB'), findsOneWidget);

    await tester.ensureVisible(find.text('Phase 2: 500-char 3-Chunk'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Phase 2: 500-char 3-Chunk'));
    await _pumpUntilFound(tester, find.textContaining('Phase 2 Chunking OK'));
    expect(find.textContaining('Phase 2 Chunking OK'), findsOneWidget);

    await tester.ensureVisible(find.text('Phase 5: P99 Bench'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Phase 5: P99 Bench'));
    await _pumpUntilFound(tester, find.textContaining('Phase 5 P99 Benchmark'));
    expect(find.textContaining('Phase 5 P99 Benchmark'), findsOneWidget);
    expect(find.textContaining('leak=0:true'), findsOneWidget);

    // Visit Contacts & Radio tabs, plus Hint Lookup dialog lifecycle
    await tester.tap(find.text('Contacts'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('My QR'), findsOneWidget);

    await tester.tap(find.text('Hint Lookup'));
    await tester.pumpAndSettle();
    expect(find.text('Lookup by 4-Byte Hint'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '52debaaa');
    await tester.enterText(find.byType(TextField).last, 'ALPHA-01');
    await tester.tap(find.text('Resolve'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Radio'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('BATTERY & BLE DUTY-CYCLE MODE'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() => services.dispose());
  });
}
