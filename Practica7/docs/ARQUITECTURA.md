# Arquitectura móvil y servidor

## Diagrama

```mermaid
flowchart LR
  subgraph Movil["App Flutter (Android / iOS)"]
    UI["Pantallas<br/>login · perfil · avisos · admin · pruebas de autorización"]
    AC["AppController<br/>sesión, rol, sincronización"]
    AUTH["AuthService<br/>firebase_auth + google_sign_in"]
    PUSH["PushService<br/>firebase_messaging"]
    FS["Firestore SDK<br/>caché local persistente"]
    P5["Repositorio P5<br/>SQLite + cola de operaciones"]
  end
  subgraph Firebase
    FA["Firebase Authentication<br/>UID + custom claim admin"]
    FST["Cloud Firestore<br/>users · inbox · notifications · devices<br/>+ reglas"]
    FCM["Firebase Cloud Messaging<br/>(APNs en iOS)"]
  end
  subgraph Backend["Backend Flask (Docker) + Admin SDK"]
    API["API REST<br/>verifica ID token y claim"]
    NOT["notifications.py<br/>destinatarios, idempotencia, resultados"]
    SQL["SQLite<br/>inventario P5"]
    MG["manage.py<br/>asigna el rol (entorno confiable)"]
  end
  UI --> AC
  AC --> AUTH --> FA
  AC --> P5 -- "Bearer ID token" --> API
  PUSH -- "POST/DELETE /devices" --> API
  UI -- "lee perfil, bandeja,<br/>historial (admin)" --> FS --> FST
  API --> SQL
  API --> NOT --> FST
  NOT --> FCM -- push --> PUSH
  MG --> FA
```

## Qué se reutilizó y qué es nuevo

| Parte | Origen | Cambios en la Práctica 7 |
|---|---|---|
| Inventario, búsqueda en Open Library, favoritos, historial de búsquedas, recomendaciones, SQLite local, cola de sincronización | Práctica 5 (`lib/api`, `lib/db`, `lib/repository.dart`, `lib/recommender.dart`, pestañas de `lib/screens`) | Sin cambios funcionales. El dueño de los datos locales es ahora el UID de Firebase. |
| Cliente HTTP (`ApiClient`) y `SessionStore` | Práctica 5 | `SessionStore` ya no guarda un token propio: entrega el ID token vigente de Firebase. |
| Backend Flask + Docker Compose + túnel HTTPS | Práctica 5 (`backend/`) | Se quitaron las contraseñas y el token propio. Cada petición se valida con el Admin SDK. Se agregaron dispositivos y notificaciones. |
| Autenticación, perfil, rol, push, bandeja, panel de envío, temas | **Nuevo** (`lib/nube/`, `backend/notifications.py`, `backend/firebase_service.py`, `backend/manage.py`, `firebase/`) | — |

`lib/nube/` contiene todo lo nuevo de la app. La lógica pura (`apertura.dart`, `envio.dart`,
`perfil.dart`, mensajes de error y temas) no depende de la plataforma y tiene pruebas
unitarias. Los adaptadores (Firebase Auth, Firestore, FCM, ajustes del sistema) están separados.

## Tecnología y versiones

| Elemento | Versión |
|---|---|
| Flutter / Dart | 3.47.2 / 3.13.2 |
| Android | `minSdk 24`, `compileSdk`/`targetSdk 36` |
| iOS | Deployment target 15.0 |
| firebase_core | 5.2.0 |
| firebase_auth | 7.1.0 |
| cloud_firestore | 7.2.0 |
| firebase_messaging | 17.1.0 |
| google_sign_in | 7.2.0 |
| permission_handler | 12.0.1 (abrir Ajustes cuando el permiso se negó) |
| shared_preferences | 2.5.6 (tema elegido) |
| sqflite / connectivity_plus / http | 2.4.6 / 7.3.2 / 1.6.0 (heredados de la P5) |
| Backend | Python 3.12, Flask 3.1, Flask-SQLAlchemy 3.1, firebase-admin 7.8 |
| Reglas y emuladores | firebase-tools 15.37, @firebase/rules-unit-testing 6.0, mocha 12 |
| Plugin Gradle | com.google.gms.google-services 4.4.4 (sólo se aplica si existe `google-services.json`) |

## Decisiones

| Decisión | Motivo |
|---|---|
| Flutter, continuando la Práctica 5 | Se conservan sus funciones; lo nuevo queda en `lib/nube/`. |
| Firebase Authentication con correo/contraseña (y Google opcional) | Registro, inicio, cierre, restauración y errores los resuelve Firebase. El backend sólo confía en el ID token verificado. |
| Rol como custom claim `admin` | Viaja firmado en el ID token. Lo verifican tanto las reglas de Firestore como el backend. Sólo `manage.py` (Admin SDK, con la llave de servicio) puede asignarlo. |
| El perfil no tiene campo de rol | Las reglas aceptan únicamente `displayName`, `career`, `bio` y las fechas. Un intento de escribir `role` o `admin` se rechaza. |
| El administrador no lee perfiles | Para elegir destinatarios sólo necesita UID, nombre visible y número de dispositivos (`GET /admin/recipients`). |
| Backend propio dockerizado (no Cloud Functions) | Las funciones requieren el plan de pago Blaze. Firestore, Auth y FCM funcionan en el plan gratuito Spark. |
| Notificación visible genérica, contenido en Firestore | La carga visible no lleva datos personales. El título y el cuerpo se leen en la app desde la bandeja, protegida por reglas. |
| ID estable generado por el cliente | Reintentar con el mismo ID no duplica: el backend omite a los destinatarios ya aceptados. En Android, `tag` = ID reemplaza la notificación en lugar de apilarla; en iOS, `apns-collapse-id`. |
| Dispositivos en `devices/{sha256(token)}` | El mismo token sólo puede pertenecer a una cuenta. Si otra cuenta lo registra en el mismo teléfono, se reasigna. Máximo 10 dispositivos por cuenta. |
| Tokens de registro FCM | El Admin SDK de Python envía a `Message(token=…)`. firebase_messaging 17 marca `getToken` como obsoleto a favor del Installation ID, pero sigue funcionando. |
| Caché persistente de Firestore | La bandeja y el perfil se consultan sin red; las marcas de leído y las ediciones se suben al reconectar. |
| `cliente_prueba.py` | Segundo cliente de terminal (Firebase Auth REST + backend) para enviar como administradora y crear cuentas de prueba cuando sólo hay un teléfono. Usa la API key pública, no la llave de servicio. |
| Emulator Suite para desarrollo y pruebas | Las reglas se prueban sin credenciales. Firestore usa el puerto 8085 porque el 8080 suele estar ocupado. |

## Modelo de datos (Firestore)

| Ruta | Escribe | Lee | Contenido |
|---|---|---|---|
| `users/{uid}` | el dueño (campos autorizados) | el dueño | `displayName`, `career`, `bio`, `createdAt`, `updatedAt` |
| `users/{uid}/inbox/{nid}` | backend; el dueño sólo `readAt` | el dueño | `title`, `body`, `createdAt`, `readAt` |
| `notifications/{nid}` | backend | administradores | `title`, `body`, `mode`, `recipients`, `createdBy`, `createdAt`, `status`, `summary` |
| `notifications/{nid}/deliveries/{uid}` | backend | administradores | `status` (`aceptada`, `sin_dispositivos`, `fallida`), `tokens` (resultado por dispositivo), `intentos` |
| `devices/{id}` | backend | nadie desde el cliente | `uid`, `token`, `platform`, `updatedAt` |

El backend escribe con el Admin SDK, que no pasa por las reglas. Las reglas completas están en
[`firebase/firestore.rules`](../firebase/firestore.rules).

### Reglas de acceso (resumen)

* `users/{uid}`: `get` sólo si `request.auth.uid == uid`; nadie lista la colección. `create` y
  `update` exigen campos permitidos, longitudes válidas (nombre de 1 a 40, carrera hasta 60,
  descripción hasta 200) y `updatedAt == request.time`. El `update` no puede tocar `createdAt`.
  Nadie borra perfiles.
* `inbox`: el dueño lee; sólo puede cambiar `readAt` de `null` a la hora del servidor, una vez.
* `notifications` y `deliveries`: lectura si `request.auth.token.admin == true` (booleano, no
  texto); ningún cliente escribe, ni siquiera un administrador.
* `devices` y cualquier otra ruta: denegado.

## Sesión, cuentas y tokens

1. **Restauración**: Firebase conserva la sesión. Al abrir la app, `AppController.init` toma el
   usuario actual y su claim. Sin red se entra con los datos locales.
2. **Inicio de sesión**: se crea el perfil si no existe, se cambia el dueño de la base local
   (si otra cuenta dejó cambios sin subir, se bloquea el cambio, como en la P5) y se registra el
   token FCM con `POST /devices`.
3. **Renovación**: `onTokenRefresh` vuelve a registrar el token. *Renovar token* en Perfil borra
   el actual (`deleteToken`), espera el evento `onTokenRefresh` y registra el que llega.
4. **Cierre de sesión**: `DELETE /devices` (aún con ID token válido), `deleteToken()` y
   `signOut()`. Se guarda una marca (`fcm_token_borrado`) para que el siguiente inicio de sesión
   haga el mismo ciclo de renovación: en las pruebas, `getToken()` justo después de
   `deleteToken()` devolvía el valor en caché, que FCM aceptaba pero ya no entregaba al teléfono.
5. **Sesión revocada**: si el backend responde 401, la app borra el token local y cierra la
   sesión. Al quitar el rol con `manage.py remove-admin` se revocan los refresh tokens.
6. **Token inválido**: si FCM responde `UNREGISTERED`, `SENDER_ID_MISMATCH` o
   `INVALID_ARGUMENT`, el backend borra ese dispositivo y lo registra en el resultado.

## Recepción de mensajes

| Estado de la app | Qué pasa |
|---|---|
| Primer plano | `onMessage`: la app valida el `uid` del mensaje contra la sesión, lee el título de la bandeja y muestra un aviso con *Ver*. Android no muestra la notificación del sistema. |
| Segundo plano | El sistema muestra la notificación genérica. Al tocarla, `onMessageOpenedApp`. |
| Detenida | El sistema muestra la notificación si el usuario no forzó la detención. Al tocarla, `getInitialMessage` al arrancar. |
| Sin sesión | Se guarda la apertura y la pantalla de ingreso lo indica. Tras iniciar sesión sólo se abre si el UID coincide. |
| Otra cuenta | No navega: “El aviso es para otra cuenta”. |

Antes de navegar, `decidirApertura` valida el tipo, el formato del ID (`[A-Za-z0-9_-]{8,64}`) y
el UID. Después, el detalle se lee de `users/{uidActual}/inbox/{nid}`; si no existe o no
pertenece a la cuenta, se muestra un error sin contenido.

## Permisos

* **Android 13+**: `POST_NOTIFICATIONS` se pide al tocar *Activar notificaciones* en Perfil.
  Si se niega, aparece *Abrir ajustes* y la bandeja sigue funcionando. Al volver de Ajustes se
  relee el estado, lo que también detecta una revocación.
* **Android 8+**: el canal `avisos` (importancia alta) se crea en `MainActivity`.
* **iOS**: `requestPermission` muestra el diálogo del sistema. Están configurados
  `UIBackgroundModes = remote-notification` y el entitlement `aps-environment`.

## Temas y accesibilidad

* *Guinda IPN* (`#6C1D45`) y *Azul ESCOM* (`#1B3F8B`), cada uno en claro, oscuro o según el
  sistema. Se elige en Perfil y se guarda.
* Botones de icono con `tooltip`, encabezados marcados con `Semantics(header)`, mensajes de
  error como `liveRegion`, iconos con `semanticLabel`, áreas táctiles de 48 dp y texto con escala
  del sistema.

## Sincronización e historial sin red

* **Inventario (P5)**: SQLite local y cola de operaciones con idempotencia, sin cambios.
* **Bandeja y perfil**: caché persistente de Firestore (20 MB). Sin conexión, la lista indica
  “Mostrando el historial guardado en el teléfono”. La marca de leído y las ediciones del perfil
  quedan como escrituras pendientes y Firestore las envía al reconectar; el servidor decide con
  las reglas.
* **Panel de administración**: requiere red porque el envío pasa por el backend. Si falla, el
  mismo botón reintenta con el mismo ID.
