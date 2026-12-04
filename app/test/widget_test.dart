import 'package:ble_mesh/app.dart';
import 'package:ble_mesh/core/di/service_locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump();

    // Main app shell appears with 4 navigation tabs
    expect(find.text('RANGER-01'), findsOneWidget);
    expect(find.text('Comms'), findsOneWidget);
    expect(find.text('Contacts'), findsOneWidget);
    expect(find.text('Mesh Lab'), findsOneWidget);
    expect(find.text('Radio'), findsOneWidget);

    // Send a broadcast message in Comms tab
    await tester.enterText(find.byType(TextField).first, 'Beacon test over BLE');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump();
    expect(find.text('Beacon test over BLE'), findsOneWidget);

    // Visit Mesh Lab and run Phase 2 verification
    await tester.tap(find.text('Mesh Lab'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('PROTOCOL VERIFICATION LAB'), findsOneWidget);

    await tester.ensureVisible(find.text('Phase 2: 500-char 3-Chunk'));
    await tester.tap(find.text('Phase 2: 500-char 3-Chunk'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
    await tester.pump();
    expect(find.textContaining('Phase 2 Chunking OK'), findsOneWidget);

    // Visit Contacts & Radio tabs
    await tester.tap(find.text('Contacts'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('My QR'), findsOneWidget);

    await tester.tap(find.text('Radio'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('BATTERY & BLE DUTY-CYCLE MODE'), findsOneWidget);

    await tester.runAsync(() => services.dispose());
  });
}
