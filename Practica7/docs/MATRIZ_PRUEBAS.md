# Matriz de pruebas

Ejecución: 29 de noviembre de 2026.

## 1. Pruebas automatizadas

```powershell
cd Practica7\backend; python -m pytest -q
cd ..\firebase; npm test
cd ..\app; flutter test
```

| Proyecto | Pruebas | Resultado | Entorno | Qué cubre |
|---|---|---|---|---|
| `backend/tests/test_notifications.py` | 21 | ✅ | Dobles en memoria (`AlmacenMemoria`, `EmisorFalso`) | Destinatarios uno, varios (con duplicados) y todos; sin dispositivos; reintento sin duplicar; reintento que sólo reenvía lo fallido; mismo ID con otro contenido (409) u otro administrador; token inválido eliminado; todos los tokens inválidos; el reintento conserva `readAt`; 10 validaciones de entrada; destinatario no autorizado. |
| `backend/tests/test_api.py` | 11 | ✅ | Flask test client, verificación de token simulada | 401 sin token o con token falso; `/me` con el UID validado; datos separados por UID; idempotencia de productos (P5); 403 en todas las rutas de administración para un usuario normal; claim `admin` que no es booleano; dispositivos por cuenta y cambio de cuenta en el mismo teléfono; validación de dispositivos; envío y reintento; destinatarios con sólo los campos necesarios. |
| `firebase/test/reglas.test.js` | 15 | ✅ | Firestore Emulator (`demo-p7`), sin credenciales | Perfil: crear y editar campos autorizados, autoasignación de rol rechazada (al editar y al crear), perfil ajeno, administrador sin acceso a perfiles ni a la lista, longitudes, tipos y hora del servidor, borrado y acceso anónimo. Bandeja: leer y marcar leído una sola vez, no alterar contenido ni crear avisos, bandeja ajena. Historial: sólo administradores, claim de texto rechazado, nadie escribe desde el cliente, tokens inaccesibles. |
| `app/test/nube_test.dart` | 15 | ✅ | `flutter test` | Apertura de notificaciones (propia, otra cuenta, sin sesión, ID manipulado o incompleto); borrador de envío (modos, longitudes, ID estable para reintentar, orden de destinatarios); perfil igual a las reglas y sin rol; errores de autenticación que no revelan si la cuenta existe; temas Guinda IPN y Azul ESCOM claro/oscuro y preferencia guardada. |
| `app/test/models_test.dart`, `recommender_test.dart` | 10 | ✅ | `flutter test` | Heredadas de la Práctica 5. |

**Total: 72 pruebas, todas pasan.** `flutter analyze`: sin observaciones.

## 2. Pruebas con Firebase real

Entorno:

* Proyecto `escom-p7`, plan Spark, con las reglas de `firebase/firestore.rules` publicadas.
* Backend Flask local con la llave de servicio (`FCM_MODE=real`).
* Emulador Android *Pixel 7*, Android 17 (API 37), con Google Play Services. Es un emulador, no
  un teléfono físico.

Cuentas:

| Cuenta | Rol | Cómo se creó |
|---|---|---|
| `ana.p7@escom.test` (Ana Lopez) | Usuario | Registro en la app |
| `beto.p7@escom.test` (Beto Ramirez) | Usuario | `cliente_prueba.py registrar` (Auth REST + Firestore con reglas) |
| `jefa.p7@escom.test` (Jefa Admin) | Administradora | `cliente_prueba.py registrar` + `manage.py set-admin` |

Con un solo emulador, los envíos dirigidos a la cuenta que está en el teléfono se hicieron con
`cliente_prueba.py enviar`. Ese script inicia sesión como la administradora y llama al mismo
`POST /admin/notifications` que el panel. Los envíos desde el panel (P13 a P16) se hicieron en la
app con la administradora conectada.

### Autenticación, perfil y autorización

| # | Caso | Esperado | Obtenido | Evidencia |
|---|---|---|---|---|
| A1 | Registro | Cuenta creada y perfil en Firestore | ✅ “Hola, Ana Lopez” | [01](../evidencias/android/01_registro.png), [02](../evidencias/android/02_inicio_ana.png) |
| A2 | Ingreso incorrecto | Mensaje sin revelar si la cuenta existe | ✅ “Correo o contraseña incorrectos.” | [21](../evidencias/android/21_ingreso_incorrecto.png) |
| A3 | Restauración | Al reabrir la app (incluso detenida a la fuerza) sigue la sesión | ✅ Sin pedir credenciales | [17](../evidencias/android/17_historial_sin_red.png) |
| A4 | Cierre de sesión | Vuelve al ingreso y desvincula el token | ✅ `DELETE /devices 200` | [20](../evidencias/android/20_apertura_sin_sesion.png) |
| A5 | Consulta y edición del perfil | Guarda carrera y descripción | ✅ “Perfil guardado.” | [06](../evidencias/android/06_perfil_editado.png) |
| A6 | Autoasignarse administrador (`role`, `admin` en el perfil) | Rechazado por el servidor | ✅ `permission-denied` | [07](../evidencias/android/07_autorizacion_rechazada_1.png) |
| A7 | Leer y modificar el perfil de Beto desde Ana | Rechazado | ✅ `permission-denied` en ambos | [08](../evidencias/android/08_autorizacion_rechazada_2.png) |
| A8 | Listar perfiles, leer el historial de envíos, usar `POST /admin/notifications` | Rechazado | ✅ `permission-denied` ×2 y `HTTP 403` | [07](../evidencias/android/07_autorizacion_rechazada_1.png) |
| A9 | Rol asignado con Admin SDK | El perfil muestra Administrador y aparece el panel | ✅ | [31](../evidencias/android/31_perfil_admin.png) |
| A10 | Rol retirado (`manage.py remove-admin`) | Sesiones revocadas; el backend rechaza el token viejo | ✅ `401` y regreso al ingreso con aviso | [34](../evidencias/android/34_sesion_revocada.png), [registro](../evidencias/registros/remove_admin.txt) |
| A11 | Funciones de la P5 con la identidad de Firebase | El inventario se sincroniza | ✅ “Cuaderno profesional”, 0 pendientes | [35](../evidencias/android/35_inventario_p5.png) |

### Notificaciones (FCM real)

| # | Caso | Esperado | Obtenido | Evidencia |
|---|---|---|---|---|
| P1 | Permiso solicitado al usarlo | Diálogo del sistema al tocar *Activar notificaciones* | ✅ | [03](../evidencias/android/03_permiso_dialogo.png) |
| P2 | Permiso denegado | Estado “Denegadas”, *Abrir ajustes*, historial accesible | ✅ | [04](../evidencias/android/04_permiso_denegado_perfil.png), [05](../evidencias/android/05_bandeja_sin_permiso.png) |
| P3 | Permiso concedido después en Ajustes | Al volver, la app lee “Permitidas” | ✅ | [09](../evidencias/android/09_ajustes_sistema.png) |
| P4 | Envío a uno, app en primer plano | Aviso dentro de la app con el título leído de la bandeja | ✅ “Nuevo aviso: Junta de equipo” | [10](../evidencias/android/10_primer_plano_aviso.png) |
| P5 | Duplicado (mismo ID) | No se reenvía | ✅ `200`, `reintento: true`, `omitidos: 1`; misma bandeja | — (respuesta JSON) |
| P6 | Mismo ID con otro contenido | Rechazado | ✅ `409` | — |
| P7 | App en segundo plano | Notificación del sistema genérica, sin datos personales | ✅ “Tienes un aviso nuevo…” | [12](../evidencias/android/12_segundo_plano_notificacion.png) |
| P8 | Apertura desde la notificación | Abre el detalle del ID recibido | ✅ `av-inventario-0002` | [13](../evidencias/android/13_apertura_detalle.png) |
| P9 | App detenida por el sistema (`am kill`) | Notificación y apertura en frío con `getInitialMessage` | ✅ `av-cierre-0003` | [14](../evidencias/android/14_app_detenida_notificacion.png), [15](../evidencias/android/15_app_detenida_apertura.png) |
| P10 | App con *Forzar detención* | FCM acepta pero Android no entrega; el aviso queda en la bandeja | ✅ `result=CANCELLED`, 0 notificaciones; visible al abrir | [registro](../evidencias/registros/detencion_forzada_logcat.txt), [16](../evidencias/android/16_bandeja_tras_detencion_forzada.png) |
| P11 | Historial sin red | Se lee desde la caché | ✅ “Mostrando el historial guardado en el teléfono” | [17](../evidencias/android/17_historial_sin_red.png) |
| P12 | Reconexión | Se sube la lectura hecha sin red y llega el push enviado sin red | ✅ “Junta de equipo” leído; “Nuevo aviso: Enviado sin red” | [18](../evidencias/android/18_reconexion_sincronizada.png) |
| P13 | Panel: destinatarios | UID, nombre y número de dispositivos | ✅ | [24](../evidencias/android/24_panel_destinatarios.png) |
| P14 | Panel: varios (Beto + Jefa) | Resultado por destinatario | ✅ 1 aceptada por FCM, 1 sin dispositivos | [25](../evidencias/android/25_panel_varios_redactado.png), [26](../evidencias/android/26_panel_varios_resultado.png) |
| P15 | Panel: *Reintentar envío* | Ningún destinatario repetido | ✅ “2 destinatario(s) ya atendidos, no se reenviaron” | [27](../evidencias/android/27_panel_reintento_sin_duplicar.png) |
| P16 | Panel: todos | Los 3 usuarios autorizados | ✅ 1 aceptada, 2 sin dispositivos | [28](../evidencias/android/28_panel_todos_resultado.png) |
| P17 | Historial de envíos y detalle | Aceptación por FCM distinta de lectura | ✅ | [29](../evidencias/android/29_historial_envios.png), [30](../evidencias/android/30_detalle_entregas.png) |
| P18 | Renovación de token | Nuevo token registrado; el anterior se borra | ✅ El documento del dispositivo cambió de `62088a9b…` a `2cf78497…` | [19](../evidencias/android/19_token_renovado.png) |
| P19 | Token inválido | Se registra como `token_invalido` y se elimina | ✅ `INVALID_ARGUMENT`; Beto queda sin dispositivos | [registro](../evidencias/registros/token_invalido.txt) |
| P20 | Apertura sin sesión | No muestra contenido; pide iniciar sesión | ✅ | [20](../evidencias/android/20_apertura_sin_sesion.png) |
| P21 | Apertura con otra cuenta (aviso de Ana, sesión de Beto) | No navega | ✅ “El aviso es para otra cuenta. No se muestra en esta sesión.” | [22](../evidencias/android/22_otra_cuenta_rechazada.png) |
| P22 | Cambio de cuenta en el mismo teléfono | Ana sin dispositivos; Beto recibe; bandeja de Beto sin avisos de Ana | ✅ | [23](../evidencias/android/23_cambio_cuenta_beto_recibe.png) |
| P23 | Timeout del cliente durante un envío | Reintentar no duplica | ✅ El primer intento terminó en el servidor (`201`) después de que el cliente se rindió a los 30 s; el reintento con el mismo ID respondió `200` | — |
| P24 | Tema Azul ESCOM en claro y oscuro | Colores institucionales y contraste | ✅ | [32](../evidencias/android/32_tema_azul_claro.png), [33](../evidencias/android/33_tema_azul_oscuro_panel.png) |

### iOS

No hubo acceso a macOS ni a Xcode, así que la app no se compiló ni se ejecutó en iOS y no hay
evidencia de iOS. Lo que sí quedó configurado en el proyecto:

* bundle `mx.ipn.escom.p7.inventario` y deployment target 15.0;
* `UIBackgroundModes = remote-notification`;
* `Runner.entitlements` con `aps-environment`;
* `.gitignore` para `GoogleService-Info.plist`;
* `PushService` espera el token de APNs antes de pedir el de FCM.

Los pasos pendientes están en la guía.

## 3. Errores encontrados y corregidos durante las pruebas

| Hallazgo | Corrección |
|---|---|
| Después de `deleteToken()`, `getToken()` devolvía el token en caché. FCM lo aceptaba (`aceptado`), pero el teléfono no recibía nada. Pasaba al cerrar sesión e iniciar con otra cuenta, y en *Renovar token*. | `_cicloNuevoToken` espera `onTokenRefresh`. Tras un cierre de sesión se guarda una marca y el siguiente inicio repite el ciclo (P18 y P22). |
| La pantalla de ingreso no mostraba el aviso de apertura pendiente. | Escucha a `PushService` con `ListenableBuilder` (P20). |
| Un SnackBar de una sesión seguía visible en la siguiente. | Se limpian al cambiar de UID. |
| Un aviso leído sin red aparecía como “No leído”. | Se considera leído si `readAt` está pendiente de escritura (P12). |
| El saludo mostraba el correo de las cuentas creadas fuera de la app. | Se lee `displayName` del perfil de Firestore. |
| Al revocar la sesión, la app volvía al ingreso sin explicar el motivo. | `avisoSesion` en la pantalla de ingreso (A10). |
| Pestañas del panel sin contraste sobre la barra guinda. | `tabBarTheme` con colores claros sobre el color institucional. |
| El backend en modo emulador buscaba credenciales por defecto para Firestore. | Cliente de Firestore con `AnonymousCredentials` cuando existe `FIRESTORE_EMULATOR_HOST`. |
| `permission_handler` 13 exige `compileSdk 37`, que no admite AGP 9.1. | Se usa `permission_handler` 12.0.1. |
| El puerto 8080 estaba ocupado en el equipo. | Firestore Emulator en el 8085. |
