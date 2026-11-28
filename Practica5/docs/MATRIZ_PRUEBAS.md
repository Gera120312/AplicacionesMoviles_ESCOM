# Matriz de pruebas · Práctica 5 (Android)

**Dispositivo / emulador:** Emulador Android Studio `Pixel_7` (AVD)
**Versión de Android:** 17 (`ro.build.version.release`). minSdk de la app: 24
**Versión de la app:** build debug, `flutter build apk --debug`
**Backend:** Flask local (`http://10.0.2.2:5000`, permitido solo en debug). Para la prueba de Google se usó el backend en Docker detrás del túnel HTTPS de Cloudflare.

Todas las filas se ejecutaron en el emulador o contra el backend; su captura o salida está en `evidencias/android/`.
Proyecto de Google Cloud: `inventario-p5` (clientes OAuth "Web (backend)" y "Android (debug)").

| # | Escenario | Pasos | Resultado esperado | Resultado obtenido | Estado | Captura |
|---|---|---|---|---|---|---|
| 1 | Consulta REST (registro + GET) | Crear cuenta `ana_demo` → Inventario | Sesión iniciada, lista vacía con mensaje | "Hola, ana_demo", "Sin productos. Usa el botón Agregar." | Aprobado | [02](../evidencias/android/02_registro_inventario_vacio.png) |
| 2 | Búsqueda pública | Buscar → "dune" | Resultados de Open Library con tiempo de carga | 20 resultados en 1662 ms con portada, autor y año | Aprobado | [03](../evidencias/android/03_busqueda_open_library.png) |
| 3 | Detalle | Tocar "Dune" | Descripción y temas | Descripción completa, "Cargado en 749 ms" | Aprobado | [04](../evidencias/android/04_favorito_y_detalle.png) |
| 4 | Estado vacío / error | a) Buscar "zzzzqqqq" b) Sin red, buscar "tolkien" c) Sin red, tocar "dune" | a) "Sin resultados" b) error sin cierre c) resultados guardados | a) "0 resultado(s) en 1138 ms", "Sin resultados" b) "Sin conexión con Open Library" c) "20 resultado(s) en 67 ms (caché local)" con fecha de guardado | Aprobado | [09](../evidencias/android/09_estado_vacio.png), [10](../evidencias/android/10_error_sin_conexion.png), [11](../evidencias/android/11_busqueda_desde_cache.png) |
| 5 | Inicio de sesión con Google y cierre de sesión | a) Tocar "Continuar con Google" b) `POST /auth/google` con un token inválido y sin token c) Botón de salir | a) Se abre el inicio de sesión de Google b) Rechazo controlado c) Confirmación y regreso al login | a) Se abre la pantalla de inicio de sesión de Google b) 401 "Token de Google inválido" y 400 "Falta id_token" c) Diálogo "Cerrar sesión" y vuelta a la pantalla de login | Aprobado | [01](../evidencias/android/01_pantalla_login.png), [17](../evidencias/android/17_google_inicio_sesion.png), [18](../evidencias/android/18_google_validacion_backend.txt), [19](../evidencias/android/19_cierre_sesion.png) |
| 6 | Favoritos | Marcar corazón en "Dune" | Favorito local y en servidor | Corazón lleno, 0 pendientes; fila en tabla `favorite` del servidor | Aprobado | [04](../evidencias/android/04_favorito_y_detalle.png) |
| 7 | Recomendaciones | Pestaña "Para ti" con 1 favorito y 3 búsquedas | ≥3 recomendaciones con criterio explicado | Criterio visible (autor "frank herbert", términos "dune, tolkien…") y más de 6 libros, sin repetir el favorito | Aprobado | [12](../evidencias/android/12_recomendaciones.png) |
| 8 | Consulta offline | Desactivar Wi-Fi y datos | Barra "Sin conexión: mostrando datos guardados" | Barra roja con última sincronización | Aprobado | [05](../evidencias/android/05_modo_offline.png) |
| 9 | Cola offline | Sin red, crear "Cuaderno" | Producto visible como pendiente | "1 pendiente(s)", icono de nube, "pendiente de sincronizar" | Aprobado | [06](../evidencias/android/06_producto_pendiente_offline.png) |
| 10 | Reconexión y sincronización | Reactivar red | Se sube solo, sin duplicar | "Sincronizado (1019 ms)", 0 pendientes; 1 producto y 1 `idempotency_key` en el servidor | Aprobado | [07](../evidencias/android/07_reconexion_sincronizado.png) |
| 11 | Reinicio de la aplicación | Forzar cierre → abrir | Sesión restaurada y datos locales | "Hola, ana_demo" y el producto, sin pedir login | Aprobado | [08](../evidencias/android/08_reinicio_sesion_restaurada.png) |
| 12 | Administrador autorizado | Registrar `admin` → escudo → abrir `ana_demo` | Historial y favoritos del usuario | Lista de 3 usuarios con su rol; detalle de `ana_demo`: historial (dune, zzzzqqqq, tolkien) y favorito "Dune" | Aprobado | [14](../evidencias/android/14_admin_usuarios.png), [15](../evidencias/android/15_admin_historial_favoritos.png) |
| 13 | Acceso denegado | Cuenta normal `beto` → `GET /admin/users` y `/admin/users/1/history` | HTTP 403 | 403 "Acceso denegado: se requiere rol administrador"; sin token: 401 | Aprobado | [13](../evidencias/android/13_acceso_denegado_403.txt) |
| 14 | Cambio de cuenta con pendientes | Como `admin`, sin red crear "Lapicero" → salir → entrar como `beto` | Se bloquea con explicación | Aviso al salir y luego "Hay 1 cambio(s) sin sincronizar de la cuenta "admin"…" | Aprobado | [16](../evidencias/android/16_cambio_cuenta_bloqueado.png) |

## Pruebas automáticas

| Suite | Comando | Resultado |
|---|---|---|
| Backend (9 pruebas: CRUD, idempotencia, aislamiento por usuario, admin 200/403, errores 400/401, Google válido/inválido/no verificado, orden del historial offline) | `cd backend && python -m pytest -q` | 9 passed |
| App (10 pruebas: recomendador, parseo de JSON malformado, detalle y caché) | `cd app && flutter test` | All tests passed |
| Análisis estático | `cd app && flutter analyze` | No issues found |

## Cómo se evitan pérdidas o duplicados en los reintentos

- La operación solo se borra de `pending_ops` después de una respuesta 2xx; si falla la red, se conserva y se reintenta.
- Creación de productos: `Idempotency-Key: create:<idTemporal>`; el servidor devuelve el mismo `product_id` ante un reintento (prueba `test_idempotencia_evita_duplicados`).
- Favoritos e historial: restricción única `(user_id, clave)` en el servidor y coalescencia por `op_key` en la cola.

## Defectos encontrados

| ID | Escenario | Descripción | Reproducible | Estado |
|---|---|---|---|---|
| D1 | Token malformado | `Authorization: Bearer basura` devolvía 500 (solo se capturaba `BadTimeSignature`) | Sí | Corregido (`except BadSignature`) |
| D2 | Sesión | El token expiraba a la hora y la sesión no se restauraba al día siguiente | Sí | Corregido (`TOKEN_MAX_AGE`, 7 días por defecto) |
| D3 | Sincronización | Reenviar una creación tras un cierre inesperado duplicaba el producto | Sí | Corregido (`Idempotency-Key`) |
| D4 | Historial | Las fechas locales se guardaban sin zona horaria y se comparaban con las del servidor (UTC), así que el orden fallaba fuera de UTC | Sí | Corregido (todo en UTC; se muestra en hora local) |
| D5 | Historial offline | Las búsquedas hechas sin conexión se ordenaban por la hora de llegada al servidor | Sí | Corregido (el cliente envía `searched_at`; el servidor lo valida) |

## Contribuciones

| Integrante | Parte realizada |
|---|---|
| Gerardo Rendón Bibiano | Desarrollo de la app y el backend, configuración de Google Cloud, pruebas y documentación |

## Herramientas de IA utilizadas

Claude Code (Anthropic) se usó como apoyo para generar y revisar código del cliente y del backend, las pruebas automáticas y la documentación.
