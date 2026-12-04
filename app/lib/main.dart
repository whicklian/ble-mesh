import 'package:flutter/material.dart';

import 'app.dart';
import 'core/di/service_locator.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final services = await ServiceLocator.bootstrap();
  runApp(AetherMeshApp(services: services));
}
