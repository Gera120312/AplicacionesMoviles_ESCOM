import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';

import '../config.dart';

/// Inicializa Firebase.
///
/// - Proyecto real: toma la configuración de `google-services.json` (Android) o
///   `GoogleService-Info.plist` (iOS). Ninguno de los dos se versiona (ver README).
/// - Emuladores (`--dart-define=USE_EMULATORS=true`): proyecto `demo-p7`, sin credenciales.
Future<void> iniciarFirebase() async {
  if (usarEmuladores) {
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: 'demo-api-key',
        appId: '1:000000000000:android:0000000000000000',
        messagingSenderId: '000000000000',
        projectId: 'demo-p7',
      ),
    );
    await FirebaseAuth.instance.useAuthEmulator(hostEmuladores, 9099);
    FirebaseFirestore.instance.useFirestoreEmulator(hostEmuladores, 8085);
  } else {
    await Firebase.initializeApp();
  }
  // Caché local de Firestore: la bandeja y el perfil se consultan sin red y se sincronizan
  // solos al reconectar.
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: 20 * 1024 * 1024,
  );
}
