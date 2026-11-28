# Práctica 5 · Consulta de APIs, caché offline y funciones específicas

> **Continuación de la Práctica 2** (`Practica2/`, último commit de esa práctica: `83f054e`).
> Cliente **Flutter** (Dart) + backend **Flask** dockerizado.
>
> **Plataforma: Android** (API 24 / Android 7.0 o superior). Probado en el emulador Pixel_7.

[English version below](#english)

## Estructura

```
Practica5/
├── backend/                API REST (Flask + SQLite + Docker Compose)
│   ├── app.py              Auth (usuario/contraseña y Google), CRUD, historial, favoritos, admin
│   ├── tests/test_api.py   Pruebas del backend (pytest)
│   ├── docker-compose.yml  Servicio web + túnel HTTPS opcional (perfil "https")
│   └── .env.example        Plantilla de variables (sin secretos)
├── app/                    Cliente Flutter
│   ├── android/            Proyecto Android (minSdk 24, solo HTTPS en release)
│   ├── lib/
│   │   ├── api/            ApiClient (REST propio) y OpenLibraryClient (API pública)
│   │   ├── db/             SQLite local: caché, historial, favoritos, cola de operaciones
│   │   ├── services/       Sesión segura (Keystore) e inicio de sesión con Google
│   │   ├── repository.dart Escritura local + cola + sincronización
│   │   ├── recommender.dart Recomendaciones con reglas reproducibles
│   │   └── screens/        Login, Inventario, Buscar, Favoritos, Para ti, Administración
│   └── test/               Pruebas unitarias (modelos y recomendaciones)
├── docs/
│   ├── INFORME_TECNICO.md
│   └── MATRIZ_PRUEBAS.md
└── evidencias/android/     Capturas tomadas en el emulador
```

## Requisitos

| Herramienta | Versión probada |
|---|---|
| Flutter / Dart | 3.47 / 3.13 |
| Android SDK | API 34+ para compilar; dispositivo o emulador con Android 7.0 (API 24) o superior |
| Docker Desktop | Compose v2 |
| Python (opcional, para pruebas del backend sin Docker) | 3.12 |

## 1. Backend

```bash
cd Practica5/backend
cp .env.example .env        # Edita SECRET_KEY, ADMIN_USERNAMES, ADMIN_EMAILS, GOOGLE_CLIENT_IDS
mkdir -p data
docker compose up --build   # http://localhost:5000
```

**HTTPS (requisito de la práctica).** El perfil `https` levanta un túnel de Cloudflare sin cuenta ni llaves:

```bash
docker compose --profile https up --build
docker compose logs tunnel | grep trycloudflare   # copia la URL https://xxxx.trycloudflare.com
```

**Administrador.** Regístrate con un nombre incluido en `ADMIN_USERNAMES`, o entra con Google usando un correo incluido en `ADMIN_EMAILS`.
Los permisos se validan en el backend (`admin_required` responde 403 a cuentas sin el rol).

**Pruebas del backend:**

```bash
pip install -r requirements.txt pytest
python -m pytest -q
```

> La base de datos se migra sola al arrancar (`init_db` agrega las columnas `google_sub` y `email`). No reutilices el `site.db` de la Práctica 2.

## 2. Configuración de Google Sign-In (sin secretos en el repositorio)

1. En [Google Cloud Console](https://console.cloud.google.com/) crea un proyecto y configura la **pantalla de consentimiento OAuth** (tipo *Externo*, en modo prueba). Agrega tus cuentas como *usuarios de prueba*.
2. Crea un **ID de cliente OAuth de tipo Android**:
   - Nombre del paquete: `mx.ipn.escom.inventario_multiplataforma`
   - SHA-1 de tu llave de depuración:
     ```bash
     keytool -J-Duser.language=en -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android -keypass android
     ```
     (`-J-Duser.language=en` evita un error de `keytool` en JDK 25 con el sistema en español.)
3. Crea un **ID de cliente OAuth de tipo Aplicación web**. Su ID (`xxxx.apps.googleusercontent.com`) se usa en dos lugares:
   - En la app: `--dart-define=GOOGLE_SERVER_CLIENT_ID=<id web>`
   - En el backend: `GOOGLE_CLIENT_IDS=<id web>` dentro de `.env`
4. No se necesita `google-services.json` ni ningún *client secret*. Los IDs de cliente son públicos, pero se pasan por configuración y no quedan escritos en el código.

**Flujo:** la app obtiene un `id_token` con Credential Manager → lo envía a `POST /auth/google` → el backend verifica firma, expiración, audiencia (`GOOGLE_CLIENT_IDS`), emisor y `email_verified` con `google-auth` → crea o reutiliza la cuenta (por `sub`) y devuelve el token de sesión propio, que se guarda en el Keystore. El `id_token` no se almacena.

## 3. Cliente Android

```bash
cd Practica5/app
flutter pub get
flutter test                       # 10 pruebas unitarias (backend: 9 con pytest)

# Desarrollo con emulador y backend local (HTTP solo permitido en debug hacia 10.0.2.2):
flutter run --dart-define=GOOGLE_SERVER_CLIENT_ID=<id web>

# Demostración con HTTPS (túnel):
flutter run --dart-define=API_BASE_URL=https://xxxx.trycloudflare.com \
            --dart-define=GOOGLE_SERVER_CLIENT_ID=<id web>

# APK release (solo acepta HTTPS):
flutter build apk --release --dart-define=API_BASE_URL=https://... --dart-define=GOOGLE_SERVER_CLIENT_ID=<id web>
```

**Seguridad de red en Android:**
- `src/main/res/xml/network_security_config.xml`: el build release bloquea todo tráfico sin cifrar.
- `src/debug/res/xml/network_security_config.xml`: el build debug solo permite HTTP hacia `10.0.2.2`, `localhost` y `127.0.0.1`.
- `ApiClient` rechaza URLs que no sean `https://` en modo release.
- `android:allowBackup="false"`: la base local y la sesión no se copian en respaldos.

## Endpoints

| Método | Ruta | Origen | Descripción |
|---|---|---|---|
| POST | `/register`, `/login` | Reutilizado (P2), mejorado | Registro y login; valida datos y devuelve `is_admin` |
| GET/POST | `/products` | Reutilizado (P2) | Lista y crea productos. **Nuevo:** cabecera `Idempotency-Key` |
| PUT/DELETE | `/products/<id>` | Reutilizado (P2) | Edita o elimina solo productos propios |
| POST | `/auth/google` | **Nuevo** | Login o registro con Google (valida el `id_token`) |
| GET | `/me` | **Nuevo** | Datos de la sesión actual |
| GET/POST/DELETE | `/history` | **Nuevo** | Historial de búsquedas por usuario |
| GET/POST/DELETE | `/favorites` | **Nuevo** | Favoritos por usuario (idempotentes) |
| GET | `/admin/users[/<id>/history\|favorites]` | **Nuevo** | Solo administradores (403 para el resto) |

API pública: [Open Library](https://openlibrary.org/developers/api) — `GET /search.json` (búsqueda) y `GET /works/<id>.json` (detalle).

## Sincronización y conflictos

- **Lecturas:** siempre desde SQLite local, así la app funciona sin Internet.
- **Escrituras:** se aplican en local de inmediato y se encolan en `pending_ops`.
- **Cuándo se sincroniza:** al iniciar la app, al recuperar la conexión (`connectivity_plus`), después de cada cambio y con el botón ↻. Si no hay red, se reintenta cada 30 s mientras haya cambios pendientes.
- **Orden y errores:** la cola se envía en orden. Un error de red o un 5xx/429 detiene la cola para reintentar después. Un 400/404 descarta la operación y lo informa en la barra de estado.
- **Sin duplicados:**
  - En la cola: favoritos e historial usan una `op_key`; una operación nueva sobre la misma clave reemplaza a la anterior (solo se envía el estado final).
  - En el servidor: favoritos e historial son idempotentes (restricción única por usuario). Las creaciones de productos envían `Idempotency-Key`; si la app se cierra después de crear en el servidor pero antes de borrar la operación, el reintento devuelve el mismo `product_id` en vez de crear otro.
- **Prioridad:** el servidor es la fuente de verdad. El cliente solo reemplaza su copia local cuando no le quedan cambios pendientes, así nunca pisa ediciones sin enviar. En la práctica gana la última escritura (*last-write-wins*) a nivel de registro.
- **Cuentas:** los datos locales pertenecen a una sola cuenta (`owner`). Al cambiar de cuenta se borra la copia local. Si la cuenta anterior dejó cambios sin subir, se bloquea el cambio hasta que esa cuenta los sincronice.
- **Qué sigue disponible al cerrar y reabrir la app:** la sesión (Keystore), productos, favoritos, historial, búsquedas y detalles ya consultados, la última lista de recomendaciones y la cola pendiente. Todo vive en SQLite y en el almacenamiento seguro.

## Recomendaciones

Regla reproducible, sin IA: cada favorito del mismo autor suma +3; cada palabra del título de un favorito suma +2; cada palabra buscada suma +1. Se consultan en Open Library los 2 autores y los 2 términos con más peso, se excluyen los favoritos y el resultado se ordena por puntaje. La pantalla explica el criterio. Sin datos, pide marcar favoritos o buscar. La última lista se guarda para mostrarla sin conexión.

## Evidencias

Las capturas y salidas de las pruebas están en `evidencias/android/` y se describen en `docs/MATRIZ_PRUEBAS.md`.

---

<a id="english"></a>
## English

**Practice 5 — continuation of Practice 2** (last Practice 2 commit: `83f054e`). Flutter client and Flask REST backend (Docker Compose). **Platform: Android** (API 24+), tested on the Pixel_7 emulator.

### Requirements
Flutter 3.47 / Dart 3.13, Android SDK (API 34+ to build; device or emulator with Android 7.0+), Docker Desktop with Compose v2.

### Backend
```bash
cd Practica5/backend && cp .env.example .env && mkdir -p data
docker compose up --build                      # http://localhost:5000
docker compose --profile https up --build      # adds a public HTTPS Cloudflare quick tunnel
python -m pytest -q                            # backend tests
```
Admins are listed in `ADMIN_USERNAMES` or, for Google accounts, in `ADMIN_EMAILS`. Permissions are enforced server-side (HTTP 403).

### Google Sign-In setup (no secrets committed)
Create an OAuth consent screen, an **Android** OAuth client (package `mx.ipn.escom.inventario_multiplataforma` + debug SHA-1), and a **Web** OAuth client. Pass the Web client ID to the app with `--dart-define=GOOGLE_SERVER_CLIENT_ID=...` and to the backend with `GOOGLE_CLIENT_IDS=...`. The app sends the Google `id_token` to `POST /auth/google`. The backend verifies signature, expiry, audience, issuer and `email_verified`, then issues its own session token, which is stored in the Android Keystore.

### Android client
```bash
cd Practica5/app && flutter pub get && flutter test
flutter run --dart-define=API_BASE_URL=https://xxxx.trycloudflare.com --dart-define=GOOGLE_SERVER_CLIENT_ID=<web id>
```
Release builds only allow HTTPS (network security config + client check). Debug builds allow cleartext only to `10.0.2.2`/`localhost`.

### Sync strategy
Offline-first: reads come from SQLite, and writes are applied locally and queued in `pending_ops`. The queue is flushed in order on startup, on reconnection, after each change, and every 30 s while offline with pending changes. Duplicates are avoided with per-key queue coalescing, idempotent favorites/history endpoints and an `Idempotency-Key` on product creation. The server is the source of truth: the client only replaces local data when nothing is pending (record-level last-write-wins). Session, cached data, recommendations and the pending queue survive app restarts.

### Recommendations
Deterministic rule: same author as a favorite +3, favorite title word +2, searched word +1. The top 2 authors and top 2 terms are queried on Open Library, favorites are excluded, and the results are sorted by score. The last list is cached for offline use.

### Reused vs new endpoints
Reused from Practice 2: `/register`, `/login`, `/products` CRUD (now with validation and idempotency). New: `/auth/google`, `/me`, `/history`, `/favorites`, `/admin/*`.
