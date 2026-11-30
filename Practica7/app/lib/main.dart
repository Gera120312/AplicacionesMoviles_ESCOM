import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/api_client.dart';
import 'api/open_library.dart';
import 'app_controller.dart';
import 'config.dart';
import 'db/local_db.dart';
import 'nube/auth_service.dart';
import 'nube/firebase_init.dart';
import 'nube/perfil.dart';
import 'nube/push_service.dart';
import 'nube/temas.dart';
import 'repository.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/session_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await iniciarFirebase();
  if (!usarEmuladores) FirebaseMessaging.onBackgroundMessage(manejadorSegundoPlano);

  final auth = AuthService();
  final session = SessionStore(auth.idToken);
  final api = ApiClient(baseUrl: apiBaseUrl, session: session);
  final db = await LocalDb.open();
  final repo = AppRepository(db: db, api: api, openLibrary: OpenLibraryClient(), session: session);
  final push = PushService(api: api);
  await push.iniciar();
  final controller = AppController(
    api: api,
    repo: repo,
    connectivity: Connectivity(),
    auth: auth,
    perfiles: PerfilRepositorio(),
    push: push,
  );
  await controller.init();
  final tema = TemaController(await SharedPreferences.getInstance());

  runApp(InventarioApp(controller: controller, tema: tema));
}

final _mensajero = GlobalKey<ScaffoldMessengerState>();
String? _uidMostrado;

class InventarioApp extends StatelessWidget {
  const InventarioApp({super.key, required this.controller, required this.tema});

  final AppController controller;
  final TemaController tema;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: tema,
      builder: (context, _) => MaterialApp(
        title: 'Inventario P7',
        debugShowCheckedModeBanner: false,
        theme: tema.claro,
        darkTheme: tema.oscuro,
        themeMode: tema.modo,
        scaffoldMessengerKey: _mensajero,
        home: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            // Ningún aviso en pantalla de una sesión pasa a la siguiente.
            if (_uidMostrado != controller.uid) {
              _uidMostrado = controller.uid;
              WidgetsBinding.instance.addPostFrameCallback((_) => _mensajero.currentState?.clearSnackBars());
            }
            return controller.loggedIn
                ? HomeScreen(key: ValueKey(controller.uid), controller: controller, tema: tema)
                : LoginScreen(controller: controller);
          },
        ),
      ),
    );
  }
}
