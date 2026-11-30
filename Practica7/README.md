# Práctica 7: Desarrollo de una aplicación que consuma servicios de la nube

**Instituto Politécnico Nacional · Escuela Superior de Cómputo**
Desarrollo de Aplicaciones Móviles Nativas · Semestre 2027-1 · Grupo 7CV4
Tecnología: **Flutter 3.47.2 / Dart 3.13.2** · Firebase (Authentication, Cloud Firestore, Cloud
Messaging) · Backend Flask + Firebase Admin SDK · Android API 24+ · iOS 15+

*English summary at the end.*

## Descripción

La práctica continúa el **Inventario de la Práctica 5**. Se conservan el inventario, la búsqueda
en Open Library, los favoritos, el historial y las recomendaciones, y se agrega:

1. **Autenticación y autorización**: Firebase Authentication, perfil en Firestore, rol de
   administrador como *custom claim* asignado desde el servidor, y reglas de acceso probadas.
2. **Notificaciones push**: panel de administración que envía a uno, a varios o a todos los
   usuarios autorizados mediante un backend que verifica identidad y rol. Incluye historial con
   ID estable, resultados por destinatario, reintentos sin duplicados y manejo de tokens.

Todo se probó con un **proyecto real de Firebase** (plan gratuito Spark) y FCM real en un
emulador Android 17 con Google Play Services.

## Estructura y documentación

| Ruta | Contenido |
|---|---|
| [`app/`](app) | App Flutter. Lo nuevo está en `lib/nube/`; lo reutilizado de la P5, en `lib/api`, `lib/db`, `lib/repository.dart` y las pestañas de `lib/screens` |
| [`backend/`](backend) | API Flask dockerizada: verificación del ID token, dispositivos, envío (`notifications.py`), Admin SDK (`firebase_service.py`), rol (`manage.py`) y segundo cliente de pruebas (`cliente_prueba.py`) |
| [`firebase/`](firebase) | Reglas de Firestore, configuración de los emuladores y pruebas de reglas |
| [`docs/ARQUITECTURA.md`](docs/ARQUITECTURA.md) | Arquitectura móvil/servidor, decisiones, versiones, modelo de datos, reglas, tokens, permisos y sincronización |
| [`docs/CONTRATO_ENVIO.md`](docs/CONTRATO_ENVIO.md) | Contrato del endpoint de envío y del resto de la API |
| [`docs/MATRIZ_PRUEBAS.md`](docs/MATRIZ_PRUEBAS.md) | Pruebas automatizadas, pruebas con Firebase real y errores corregidos |
| [`docs/GUIA_MENSAJES.md`](docs/GUIA_MENSAJES.md) | Configuración desde cero y reproducción de cada mensaje |
| [`evidencias/`](evidencias) | Capturas del emulador y registros de terminal |

Configuración de ejemplo sin secretos: `backend/.env.example`,
`app/android/app/google-services.json.example` y `firebase/.firebaserc.example`.

## Ejecución rápida

```powershell
cd Practica7\backend; python -m pytest -q        # 32 pruebas
cd ..\firebase; npm install; npm test            # 15 pruebas de reglas (emulador)
cd ..\app; flutter pub get; flutter test         # 25 pruebas
```

Para la configuración completa de Firebase, el backend y la app, consulta la
[guía](docs/GUIA_MENSAJES.md).

## Ejercicio 1 – Autenticación y autorización

| Registro | Ingreso incorrecto | Perfil editable | Administradora |
|---|---|---|---|
| ![Registro](evidencias/android/01_registro.png) | ![Ingreso incorrecto](evidencias/android/21_ingreso_incorrecto.png) | ![Perfil](evidencias/android/06_perfil_editado.png) | ![Admin](evidencias/android/31_perfil_admin.png) |

* **Firebase Authentication** con correo y contraseña: registro, inicio y cierre de sesión,
  restablecimiento de contraseña y restauración automática de la sesión. Los errores se muestran
  sin revelar si la cuenta existe. Se conserva el botón de Google de la P5, ahora como proveedor
  de Firebase (requiere habilitarlo en el proyecto).
* **Identidad por UID**: el backend verifica cada ID token con el Admin SDK (firma, expiración,
  proyecto y revocación). Los datos del inventario, del perfil y de la bandeja se separan por UID.
* **Perfil en Firestore** (`users/{uid}`): nombre, carrera y descripción. Las reglas sólo
  permiten esos campos, con sus longitudes y la hora del servidor.
* **Rol de administrador**: *custom claim* `admin`, asignado con `manage.py` (Admin SDK). No hay
  contraseña maestra y el perfil no tiene campo de rol. Al quitar el rol se revocan las sesiones.
* **Mínimo necesario**: el administrador no puede leer perfiles. Para elegir destinatarios
  recibe sólo UID, nombre visible y número de dispositivos.

**Intentos reales rechazados por el servidor** (cuenta de Ana, UID real de Beto):

| Autoasignación de rol, listar perfiles, panel e historial | Leer y modificar otro perfil | Rol retirado: sesión revocada |
|---|---|---|
| ![Rechazos 1](evidencias/android/07_autorizacion_rechazada_1.png) | ![Rechazos 2](evidencias/android/08_autorizacion_rechazada_2.png) | ![Revocada](evidencias/android/34_sesion_revocada.png) |

Además, 15 pruebas de reglas en el Firestore Emulator cubren estos casos y otros: la bandeja
ajena, la marca de leído (una sola vez) y los tokens inaccesibles.

## Ejercicio 2 – Envío y recepción de notificaciones

| Panel: destinatarios | Varios: resultado por destinatario | Reintento sin duplicar | Todos |
|---|---|---|---|
| ![Destinatarios](evidencias/android/24_panel_destinatarios.png) | ![Varios](evidencias/android/26_panel_varios_resultado.png) | ![Reintento](evidencias/android/27_panel_reintento_sin_duplicar.png) | ![Todos](evidencias/android/28_panel_todos_resultado.png) |

* **Backend confiable**: `POST /admin/notifications` exige el claim `admin` en el token
  verificado. La llave de servicio se monta en Docker desde `backend/secrets/` (ignorada por git).
* **ID estable e historial**: la app genera el ID. El backend crea `notifications/{id}` y la
  bandeja de cada destinatario **antes** de enviar el push y guarda el resultado por destinatario
  en `deliveries`: *aceptada por FCM*, *sin dispositivos* o *fallida*. La **lectura** es otra
  cosa: es `readAt`, que marca el usuario en su bandeja.
* **Sin duplicados**: reintentar con el mismo ID omite a los destinatarios ya atendidos; otro
  contenido con el mismo ID responde 409. En Android, `tag` = ID evita apilar notificaciones.
* **Carga visible sin datos sensibles**: “Tienes un aviso nuevo”. El título y el cuerpo sólo
  se leen dentro de la app, desde Firestore.

| Primer plano | Segundo plano (genérica) | Apertura → detalle | App detenida → apertura en frío |
|---|---|---|---|
| ![Primer plano](evidencias/android/10_primer_plano_aviso.png) | ![Segundo plano](evidencias/android/12_segundo_plano_notificacion.png) | ![Detalle](evidencias/android/13_apertura_detalle.png) | ![Detenida](evidencias/android/15_app_detenida_apertura.png) |

* Antes de navegar se validan el formato del ID y que la sesión sea del destinatario. El detalle
  se lee de la bandeja del usuario actual, protegida por reglas.

| Permiso denegado | Historial sin permiso | Apertura sin sesión | Aviso de otra cuenta |
|---|---|---|---|
| ![Denegado](evidencias/android/04_permiso_denegado_perfil.png) | ![Bandeja](evidencias/android/05_bandeja_sin_permiso.png) | ![Sin sesión](evidencias/android/20_apertura_sin_sesion.png) | ![Otra cuenta](evidencias/android/22_otra_cuenta_rechazada.png) |

* **Permiso**: se pide al tocar *Activar notificaciones*. Si se niega, se ofrece *Abrir
  ajustes* y la bandeja sigue disponible. Al volver de Ajustes se relee el estado.
* **Tokens**: un registro por dispositivo (`POST /devices`), se renueva con `onTokenRefresh` y
  se elimina al cerrar sesión. Si FCM reporta `UNREGISTERED` o `INVALID_ARGUMENT`, el backend
  lo borra. Cada cuenta admite hasta 10 dispositivos.
* **Cambio de cuenta**: al cerrar sesión el token se desvincula y se renueva. En las pruebas, el
  aviso enviado después a Ana quedó *sin dispositivos* y Beto recibió los suyos sin ver nada de
  Ana.

| Historial sin red | Reconexión (lectura subida y push diferido) | Detalle por destinatario | Tema Azul ESCOM oscuro |
|---|---|---|---|
| ![Sin red](evidencias/android/17_historial_sin_red.png) | ![Reconexión](evidencias/android/18_reconexion_sincronizada.png) | ![Entregas](evidencias/android/30_detalle_entregas.png) | ![Oscuro](evidencias/android/33_tema_azul_oscuro_panel.png) |

* **Historial local**: la caché persistente de Firestore muestra la bandeja sin red. Las marcas
  de leído se suben al reconectar y FCM entrega los mensajes pendientes.
* **Restricción observada**: con *Forzar detención*, FCM responde *aceptado*, pero Android
  descarta el mensaje (`result=CANCELLED`). El aviso aparece en la bandeja al abrir la app.

## Tecnología y experiencia móvil

* **Temas**: Guinda IPN (`#6C1D45`) y Azul ESCOM (`#1B3F8B`), cada uno en claro, oscuro o según
  el sistema; la elección se guarda.
* **Accesibilidad**: tooltips en los botones de icono, etiquetas semánticas, encabezados,
  mensajes como `liveRegion` y áreas táctiles de 48 dp.
* **Android**: `POST_NOTIFICATIONS`, canal `avisos`, `allowBackup=false` y HTTPS obligatorio
  en release.
* **iOS**: `remote-notification`, entitlement de APNs y deployment target 15.0. No se compiló ni
  se probó porque no hubo acceso a macOS; los pasos pendientes están en la
  [guía](docs/GUIA_MENSAJES.md#6-comportamiento-del-sistema-y-limitaciones).

## Pruebas

* **72 pruebas automatizadas**:
  * 32 del backend: lógica de destinatarios y API con dobles de prueba;
  * 15 de reglas de Firestore en el emulador;
  * 25 de Flutter.

  `flutter analyze` no tiene observaciones.
* **35 casos con Firebase real**: 11 de autenticación y autorización y 24 de notificaciones, con
  dos cuentas normales y una administradora. Detalle en
  [MATRIZ_PRUEBAS.md](docs/MATRIZ_PRUEBAS.md).
* Durante las pruebas se encontraron y corrigieron 10 errores (sección 3 de la matriz). El más
  importante: tras `deleteToken`, el token en caché era aceptado por FCM pero no llegaba al
  teléfono.

---

## English summary

Practice 7 extends the Practice 5 **inventory app** (Flutter, Android 24+ / iOS 15+) with cloud
services:

* **Authentication & authorization**:
  * Firebase Authentication (email/password; Google kept from Practice 5).
  * A Firestore profile restricted by security rules.
  * An `admin` custom claim that only a trusted script (`manage.py`, Admin SDK) can grant.
  * Real self-escalation and cross-profile attempts are rejected by Firestore and the backend.
    Rules are covered by 15 emulator tests.
* **Push notifications (FCM)**:
  * An admin panel sends to one, several or all authorized users through a Flask backend that
    verifies the ID token and the claim.
  * Each notification has a stable client-generated ID and is stored in the history and in each
    recipient's inbox before sending.
  * Per-recipient results distinguish *accepted by FCM* from *read*. Retries never duplicate.
  * The visible payload is generic; the content is read in-app from Firestore.
  * Foreground, background, terminated and force-stopped states; denied permission; offline
    history; reconnection; token refresh; invalid tokens; and account switching on the same
    device were all tested against a real Firebase project on an Android 17 emulator.
  * iOS is configured but was not built or tested (no macOS access).

72 automated tests pass. Docs: [architecture](docs/ARQUITECTURA.md) ·
[endpoint contract](docs/CONTRATO_ENVIO.md) · [test matrix](docs/MATRIZ_PRUEBAS.md) ·
[setup & message guide](docs/GUIA_MENSAJES.md).
