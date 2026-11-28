import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

import 'api/api_client.dart';
import 'api/open_library.dart';
import 'app_controller.dart';
import 'config.dart';
import 'db/local_db.dart';
import 'repository.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/google_auth.dart';
import 'services/session_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final session = SessionStore();
  final api = ApiClient(baseUrl: apiBaseUrl, session: session);
  final db = await LocalDb.open();
  final repo = AppRepository(
    db: db,
    api: api,
    openLibrary: OpenLibraryClient(),
    session: session,
  );
  final controller = AppController(
    api: api,
    repo: repo,
    session: session,
    connectivity: Connectivity(),
    google: GoogleAuthService(),
  );
  await controller.init();

  runApp(InventarioApp(controller: controller));
}

class InventarioApp extends StatelessWidget {
  const InventarioApp({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Inventario',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
      home: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => controller.loggedIn
            ? HomeScreen(controller: controller)
            : LoginScreen(controller: controller),
      ),
    );
  }
}
