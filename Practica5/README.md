# Práctica 5 · Consulta de APIs, caché offline y funciones específicas (Android)

> Continuación de la Práctica 2 (`Practica2/`). Cliente **Flutter** + backend **Flask** dockerizado.
>
> **Alcance de esta entrega:** Android. La parte de iOS no está implementada en esta entrega
> (requiere macOS con Xcode). El código Flutter es multiplataforma, pero solo se ha probado en Android.

## Estructura

```
Practica5/
├── backend/          API REST (Flask + SQLite + Docker Compose)
│   ├── app.py        Endpoints: auth, CRUD de productos, historial, favoritos, administración
│   ├── docker-compose.yml
│   └── .env.example  Plantilla de variables (SECRET_KEY, ADMIN_USERNAMES)
├── app/              Cliente Flutter
│   ├── lib/
│   │   ├── api/          Cliente HTTP (ApiClient) y cliente de Open Library
│   │   ├── db/           Base local SQLite: caché, historial, favoritos, cola de operaciones
│   │   ├── services/     Sesión segura (flutter_secure_storage)
│   │   ├── repository.dart    Escritura local + cola + sincronización
│   │   ├── recommender.dart   Recomendaciones con reglas reproducibles
│   │   └── screens/           Login, Inventario, Buscar, Favoritos, Para ti, Administración
│   └── test/         Pruebas unitarias del motor de recomendaciones
└── docs/
    └── MATRIZ_PRUEBAS.md   Escenarios de prueba (llenar con resultados reales)
```

## Requisitos cubiertos

| Requisito | Dónde |
|---|---|
| CRUD REST (GET, POST, PUT, DELETE) | `backend/app.py` · `repository.dart` |
| Registro, login y cierre de sesión | `app_controller.dart` · `session_store.dart` |
| Token guardado en almacenamiento seguro | `services/session_store.dart` |
| Estados de lista vacía, error HTTP, sin red y datos malformados | `api_client.dart`, `models.dart`, pantallas |
| Caché local con fecha de actualización | `db/local_db.dart` (`last_sync`, `updated_at`) |
| Sincronización al iniciar y al recuperar conexión, con reintentos | `app_controller.dart` (`sync`, reintento cada 30 s) |
| Cola de operaciones pendientes sin duplicados | `db/local_db.dart` (`enqueue` con `op_key`) |
| API pública (Open Library): búsqueda, detalle, caché | `api/open_library.dart`, `search_tab.dart` |
| Historial de búsquedas | `history` en backend y local |
| Favoritos con persistencia | `favorites` en backend y local |
| Recomendaciones con criterio explicado (≥3 cuando hay datos) | `recommender.dart`, `recommendations_tab.dart` |
| Rol administrador validado en backend | `admin_required` en `backend/app.py` |
| Datos separados por cuenta | Backend filtra por `user_id`; el cliente cambia de cuenta con `switchOwner` |

## Pendiente (no incluido en esta entrega)

- **Inicio de sesión con Google.** Requiere credenciales OAuth propias y validación del `id_token` en el backend. No está implementado.
- **iOS.** Requiere macOS. La configuración `ios/` no se generó.
- **HTTPS remoto.** La configuración local usa `http://10.0.2.2:5000`. Para cumplir el requisito de HTTPS, la API debe exponerse con un túnel o servidor HTTPS.
- **Informe técnico y evidencias.** Las capturas deben tomarse de la app ejecutándose en un dispositivo o emulador.

## Puesta en marcha

### 1. Backend

```bash
cd Practica5/backend
cp .env.example .env          # edita SECRET_KEY y ADMIN_USERNAMES
mkdir -p data
docker compose up --build     # http://localhost:5000
```

Crea un usuario administrador: regístrate con el nombre incluido en `ADMIN_USERNAMES`.

> La base de datos nueva es distinta a la de la Práctica 2 (agrega `is_admin`, historial y favoritos).
> No reutilices `site.db` de la Práctica 2.

### 2. Cliente Flutter

El repositorio solo contiene `lib/`, `test/` y `pubspec.yaml`. Genera la carpeta `android/` con la plantilla de Flutter:

```bash
flutter create --platforms=android --project-name inventario_multiplataforma tmp_app
# Mueve la carpeta android/ generada al proyecto y borra la temporal
mv tmp_app/android app/android && rm -rf tmp_app
cd app
flutter pub get
```

Ajustes en `android/`:

1. `android/app/build.gradle(.kts)`: `minSdk = 24` (Android 7.0, requisito de la práctica).
2. `android/app/src/main/AndroidManifest.xml`: agrega `<uses-permission android:name="android.permission.INTERNET"/>` dentro de `<manifest>`.
3. Solo para desarrollo con HTTP: agrega `android:usesCleartextTraffic="true"` a `<application>`. Quítalo cuando uses HTTPS.

Ejecutar y probar:

```bash
flutter test                                                     # pruebas unitarias
flutter run                                                      # emulador (usa http://10.0.2.2:5000)
flutter run --dart-define=API_BASE_URL=https://mi-tunel.example.com   # con HTTPS
```

## Estrategia de sincronización y conflictos

- **Lecturas:** siempre desde SQLite local; así la app funciona sin Internet.
- **Escrituras:** se aplican en local de inmediato y se encolan en `pending_ops`.
- **Orden:** la cola se envía en orden. Un error de red detiene la cola y se reintenta cada 30 s o al recuperar la conexión.
- **Duplicados:** las operaciones de favoritos e historial usan una `op_key` (por ejemplo `fav:<key>`). Si llega una operación nueva para la misma clave, reemplaza a la anterior. Los endpoints de favoritos son idempotentes.
- **Productos creados sin conexión:** reciben un id temporal negativo. Al recibir el id real del servidor, se actualizan las operaciones pendientes que lo referencian.
- **Prioridad de datos:** el servidor es la fuente de verdad. El cliente descarga el estado completo solo cuando no tiene cambios pendientes; así nunca sobrescribe ediciones sin enviar.
- **Cuentas:** al cerrar sesión, los cambios pendientes se conservan. Si otra cuenta quiere iniciar sesión mientras hay cambios pendientes de una cuenta anterior, se le avisa y se le impide el acceso hasta que la cuenta original los suba.
- **Limitación conocida:** si la app se cierra justo después de que el servidor crea un producto pero antes de borrar la operación de la cola, esa creación se reenviará y generará un duplicado. Para evitarlo por completo, el backend necesitaría aceptar una clave de idempotencia por operación.

## Recomendaciones (criterio)

Sin modelos de IA. Por cada favorito del mismo autor suma +3; por cada palabra del título de un favorito suma +2; por cada palabra buscada suma +1. Se consultan los 2 autores y los 2 términos más pesados en Open Library, se excluyen los favoritos y se ordenan por puntaje. La última lista se guarda para mostrarla sin conexión.

---

## English summary

Flutter (Android) client with a Flask REST backend. Offline-first: reads come from a local SQLite cache, writes are queued in `pending_ops` and synced in order when the connection returns (30 s retry while offline). Favorites and history use idempotent operations keyed per item to avoid duplicates. The server is the source of truth and the client only overwrites local state when it has no pending changes. Recommendations use a documented weighted rule (authors +3, title words +2, searched words +1). iOS and Google sign-in are not included in this delivery.
