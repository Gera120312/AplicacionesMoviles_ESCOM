# Informe técnico · Práctica 5

**Instituto Politécnico Nacional — Escuela Superior de Cómputo**
**Unidad de aprendizaje:** Desarrollo de aplicaciones móviles nativas
**Práctica 5:** Consulta de bases de datos vía APIs y funcionalidades específicas en aplicaciones multiplataforma
**Alumno:** Gerardo Rendón Bibiano
**Plataforma:** Android (API 24 o superior)

## 1. Introducción

Esta práctica continúa la Práctica 2 (CRUD de inventario con Flask y un cliente Android nativo). El cliente se reconstruyó en Flutter para tener un solo código fuente multiplataforma. Además, se agregaron:

- una API pública (Open Library);
- caché local con sincronización y cola de operaciones offline;
- historial, favoritos y recomendaciones por usuario;
- inicio de sesión con Google validado en el backend;
- un rol de administrador.

El objetivo de diseño fue que la app se pueda usar sin conexión (*offline-first*): toda lectura sale de la base local y el servidor se consulta solo para sincronizar.

## 2. Arquitectura

```
┌─────────────── App Flutter (código común en Dart) ───────────────┐
│ screens/ (UI Material 3)                                         │
│    │                                                             │
│ AppController ── estado global: sesión, conectividad, sync       │
│    │                                                             │
│ AppRepository ── escribe en local + encola; lee siempre de local │
│    ├── LocalDb (sqflite) ─ products, favorites, history,         │
│    │                       search_cache, pending_ops, meta       │
│    ├── ApiClient (http) ─────────► API REST propia (HTTPS)       │
│    ├── OpenLibraryClient (http) ─► openlibrary.org (HTTPS)       │
│    └── RecommendationEngine (reglas puras, con pruebas)          │
│ SessionStore (flutter_secure_storage → Android Keystore)         │
│ GoogleAuthService (google_sign_in → Credential Manager)          │
└──────────────────────────────────────────────────────────────────┘
                 │ HTTPS (túnel Cloudflare / servidor con TLS)
┌──────────── Backend Flask (Docker Compose) ──────────────┐
│ token_required / admin_required · google-auth            │
│ SQLAlchemy + SQLite (volumen ./data)                     │
└──────────────────────────────────────────────────────────┘
```

**Componentes comunes (Dart):** toda la lógica de negocio, la UI, los clientes HTTP, la base local, la sincronización y las recomendaciones.

**Componentes específicos de Android:**
- `AndroidManifest.xml`: permisos `INTERNET` y `ACCESS_NETWORK_STATE`; `allowBackup=false`.
- `network_security_config.xml`: en release bloquea HTTP; en debug solo lo permite hacia `10.0.2.2`.
- `minSdk = 24`.
- Implementaciones nativas de los plugins: Keystore (`flutter_secure_storage`), Credential Manager (`google_sign_in_android`), `ConnectivityManager` (`connectivity_plus`) y SQLite (`sqflite`).

## 3. Endpoints usados

| Método | Ruta | Descripción | Origen |
|---|---|---|---|
| POST | `/register` | Registro con validación | P2 (mejorado) |
| POST | `/login` | Devuelve token firmado (`itsdangerous`) e `is_admin` | P2 (mejorado) |
| POST | `/auth/google` | Valida el `id_token` de Google y emite el token de sesión | Nuevo |
| GET | `/me` | Datos de la sesión | Nuevo |
| GET/POST | `/products` | CRUD; la creación acepta `Idempotency-Key` | P2 (mejorado) |
| PUT/DELETE | `/products/<id>` | Solo productos del usuario | P2 |
| GET/POST/DELETE | `/history` | Historial de búsquedas | Nuevo |
| GET/POST/DELETE | `/favorites` | Favoritos (idempotentes) | Nuevo |
| GET | `/admin/users`, `/admin/users/<id>/history`, `/admin/users/<id>/favorites` | Consulta de administración (403 sin rol) | Nuevo |
| GET | `openlibrary.org/search.json?q=…` / `?author=…` | Búsqueda y candidatos para recomendaciones | API pública |
| GET | `openlibrary.org/works/<id>.json` | Detalle (descripción, temas) | API pública |

## 4. Modelo de datos

**Servidor (SQLite vía SQLAlchemy):**
- `user(id, username, password_hash, is_admin, google_sub UNIQUE, email)`
- `product(id, name, quantity, price, user_id)`
- `search_history(id, user_id, term, searched_at)`, con unicidad `(user_id, term)`
- `favorite(id, user_id, work_key, title, author, year, cover_id)`, con unicidad `(user_id, work_key)`
- `idempotency_key(id, user_id, key, product_id)`, con unicidad `(user_id, key)`

**Cliente (sqflite):**
- `products`, `favorites`, `history`: copia de los datos de la cuenta activa.
- `search_cache(term, body, updated_at)`: resultados de búsqueda con su fecha de actualización.
- `pending_ops(id, method, path, body, op_key, created_at)`: cola de operaciones offline.
- `meta(key, value)`: `owner`, `last_sync`, `recommendations` y `detail:<work>`.

## 5. Persistencia y sincronización

1. Cada cambio se escribe en SQLite y se encola. La UI se actualiza al instante.
2. `syncNow()` envía la cola en orden. Una operación solo se borra tras una respuesta 2xx. Un error de red, 5xx o 429 detiene la cola. Un 400/404 la descarta y se informa al usuario.
3. Si ya no quedan pendientes, se descarga el estado del servidor (`/products`, `/favorites`, `/history`) y se reemplaza la copia local en una transacción. Después se guarda `last_sync`.
4. **Disparadores:** inicio de la app, recuperación de conexión, después de cada cambio, botón manual y reintento cada 30 s mientras haya pendientes sin red.
5. **Duplicados:** coalescencia por `op_key` en la cola, endpoints idempotentes e `Idempotency-Key` en las creaciones.
6. **Conflictos:** el servidor es la fuente de verdad. Los cambios locales pendientes tienen prioridad hasta que se envían, porque el cliente no descarga mientras haya cola. Entre dispositivos aplica *last-write-wins* por registro.
7. **Datos por cuenta:** la base local guarda el `owner`. Cambiar de cuenta borra la copia local, y no se permite si la cuenta anterior tiene pendientes. El backend filtra todo por `user_id`.

La barra de estado muestra si hay conexión, el número de pendientes, la última sincronización y la duración de la última sincronización en ms.

## 6. Autenticación

- **Usuario y contraseña** (de la P2): contraseñas con bcrypt; token firmado con `SECRET_KEY` (variable de entorno, nunca en el código), con vigencia configurable (7 días por defecto).
- **Google:** `google_sign_in` 7 (Credential Manager) obtiene un `id_token` cuya audiencia es el cliente web (`serverClientId`). El backend lo verifica con `google.oauth2.id_token.verify_oauth2_token`: firma con las llaves públicas de Google, expiración, audiencia en `GOOGLE_CLIENT_IDS`, emisor `accounts.google.com` y `email_verified`. La cuenta se identifica por `sub` y se crea la primera vez. El `id_token` no se guarda.
- **Almacenamiento:** solo el token de sesión propio, en `flutter_secure_storage` (cifrado con Android Keystore).
- **Offline:** con una sesión ya validada se entra y se consultan los datos locales. El primer ingreso con Google requiere Internet.
- **Cierre de sesión:** borra el token y, si la sesión era de Google, ejecuta `GoogleSignIn.signOut()`.
- **Administrador:** `is_admin` se asigna en el backend (`ADMIN_USERNAMES`, `ADMIN_EMAILS`) y se exige con `admin_required`, que responde 403. Ocultar el botón en la UI es solo una ayuda visual.

## 7. Recomendaciones

`RecommendationEngine` construye un perfil con pesos:
- cada favorito suma +3 a su autor y +2 a cada palabra de su título;
- cada búsqueda suma +1 a cada palabra.

Se consultan los 2 autores y los 2 términos más pesados. Los candidatos se puntúan con el mismo perfil, se excluyen los favoritos y se ordenan. La pantalla muestra el criterio y cuántos resultados hubo. Sin historial ni favoritos, se pide al usuario generar datos. La última lista se guarda en `meta.recommendations` para verla sin conexión. Las pruebas en `test/recommender_test.dart` comprueban que el resultado se puede reproducir.

## 8. Resultados

- 9/9 pruebas del backend, 10/10 pruebas de la app y `flutter analyze` sin observaciones.
- En el emulador Pixel_7 se ejecutaron los siguientes escenarios (ver `MATRIZ_PRUEBAS.md` y `evidencias/android/`):
  - registro y login;
  - búsqueda pública con tiempos de carga;
  - detalle;
  - favorito sincronizado;
  - modo offline;
  - creación en cola;
  - sincronización automática al reconectar, sin duplicados (verificada en la base del servidor);
  - restauración de sesión tras reiniciar.
- Las pruebas encontraron y permitieron corregir 5 defectos: error 500 con token malformado, sesión de 1 hora, duplicados en reintentos, fechas sin zona horaria y orden del historial offline.
- También se verificaron en el emulador: estado vacío, error sin red, búsqueda desde caché, recomendaciones, panel de administrador, acceso denegado (403) y cambio de cuenta bloqueado.
- Google Sign-In: se configuró el proyecto `inventario-p5` en Google Cloud (pantalla de consentimiento y clientes OAuth Web y Android). En el emulador, el botón abre el inicio de sesión de Google, y el backend rechaza tokens inválidos (401) o ausentes (400).

## 9. Conclusiones

El enfoque *offline-first* con una cola de operaciones permite una experiencia consistente con o sin conexión. La clave para no perder ni duplicar datos fue combinar tres medidas: borrar las operaciones solo al confirmarse, hacer los endpoints idempotentes y usar claves de idempotencia en las creaciones. Validar Google en el backend, y no solo en el cliente, evita que un token falso abra una sesión. Flutter permitió que toda la lógica viva en código común. Lo específico de Android se limitó a la configuración del manifiesto, la seguridad de red y la configuración OAuth.

## 10. Bibliografía

Cloudflare. (2025). *Quick Tunnels*. https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/do-more-with-tunnels/trycloudflare/

Flutter. (2025). *Flutter documentation*. Google. https://docs.flutter.dev/

Google. (2025). *Authenticate with a backend server*. Google Identity. https://developers.google.com/identity/sign-in/android/backend-auth

Google. (2025). *Network security configuration*. Android Developers. https://developer.android.com/privacy-and-security/security-config

Internet Archive. (2025). *Open Library developers API*. https://openlibrary.org/developers/api

Pallets Projects. (2025). *Flask documentation* (3.x). https://flask.palletsprojects.com/

pub.dev. (2025). *google_sign_in* (7.2.0) [Paquete de software]. https://pub.dev/packages/google_sign_in

pub.dev. (2025). *sqflite* [Paquete de software]. https://pub.dev/packages/sqflite
