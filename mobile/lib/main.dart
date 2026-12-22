import 'package:material_ui/material_ui.dart';

import 'config/app_config.dart';
import 'data/local_race_store.dart';
import 'data/race_api_client.dart';
import 'logic/race_controller.dart';
import 'logic/sync_service.dart';
import 'ui/screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final store = SqfliteRaceStore();
  final apiClient = HttpRaceApiClient(baseUrl: getApiBaseUrl());
  final syncService = SyncService(store: store, apiClient: apiClient);
  final controller = RaceController(store: store, syncService: syncService);
  await controller.initialize();

  runApp(FormulaUnoApp(controller: controller));
}

class FormulaUnoApp extends StatelessWidget {
  const FormulaUnoApp({super.key, required this.controller});

  final RaceController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Fórmula Uno',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFFD32F2F),
        scaffoldBackgroundColor: const Color(0xFF0C1017),
        useMaterial3: true,
      ),
      home: HomeScreen(controller: controller),
    );
  }
}
