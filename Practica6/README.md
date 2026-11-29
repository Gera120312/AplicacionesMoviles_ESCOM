# Práctica 6: Manejo de sensores del dispositivo móvil

**Instituto Politécnico Nacional · Escuela Superior de Cómputo**
Desarrollo de Aplicaciones Móviles Nativas · Semestre 2027-1 · Grupo 7CV4
Tecnología: **Flutter 3.47.2 / Dart 3.13.2** · Android API 24+ · iOS 15+

*English summary at the end.*

## Descripción

La práctica amplía el **gestor de archivos** y el juego **Ruta de Sumas** de la
Práctica 4 con:

1. **Sensores e interacción**: el acelerómetro y el giroscopio controlan el
   tablero; hay una pantalla de diagnóstico y biometría del sistema para
   eliminar archivos.
2. **Juego por Bluetooth LE**: duelo por turnos entre dos dispositivos.
3. **Transferencia de archivos** TXT, JSON, XML y JPG por Bluetooth LE.
4. **Consulta web a través de Bluetooth**: B, sin Internet, consulta recursos
   HTTPS a través de A.

Las tres funciones Bluetooth se probaron en sesiones reales entre dos
dispositivos Android conectados por Bluetooth LE.

## Estructura y documentación

| Ruta | Contenido |
|---|---|
| [`paquetes/p6_core`](paquetes/p6_core) | Lógica común en Dart puro: protocolo, fragmentación, sensores, transferencia y política web |
| [`paquetes/p6_plataforma`](paquetes/p6_plataforma) | Adaptadores: BLE central/periférico, sensores físicos, biometría y widgets compartidos |
| [`juego_archivos`](juego_archivos) | Ruta de Sumas P6 |
| [`gestor_archivos`](gestor_archivos) | Gestor P6 |
| [`docs/ARQUITECTURA.md`](docs/ARQUITECTURA.md) | Diagrama, decisiones, bibliotecas y versiones, sensores, biometría, permisos y ciclo de vida |
| [`docs/PROTOCOLO.md`](docs/PROTOCOLO.md) | Contrato del protocolo: servicios y características GATT, tramas y mensajes |
| [`docs/CONSULTA_WEB.md`](docs/CONSULTA_WEB.md) | Recursos HTTPS de prueba, política del intermediario y formatos |
| [`docs/MATRIZ_PRUEBAS.md`](docs/MATRIZ_PRUEBAS.md) | Pruebas automatizadas, en un dispositivo y entre dos dispositivos |
| [`docs/GUIA_PARES.md`](docs/GUIA_PARES.md) | Cómo reproducir las sesiones entre dispositivos |
| [`apk/`](apk) | APK de prueba arm64-v8a |

## Instalación y ejecución

```powershell
cd Practica6\paquetes\p6_core
dart pub get
dart test

cd ..\..\juego_archivos
flutter pub get
flutter test
flutter run

cd ..\gestor_archivos
flutter pub get
flutter test
flutter run
```

APK: `flutter build apk --release --split-per-abi`. iOS: abre
`ios/Runner.xcworkspace` en Xcode y ejecuta en un iPhone con iOS 15 o posterior.

## Ejercicio 1 – Sensores e interacción

| Sensores físicos | Pausa y reanudación | Simulados (marcados) |
|---|---|---|
| ![Sensores físicos](evidencias/android/02_sensores_fisicos.png) | ![Bitácora](evidencias/android/03_sensores_pausa_reanudacion.png) | ![Simulados](evidencias/android/04_sensores_simulados.png) |

* **Sensores**: acelerómetro (m/s²) y giroscopio (rad/s) a 10 Hz, detrás de la
  interfaz `FuenteSensor`, con implementaciones física (sensors_plus) y
  simulada. La pantalla muestra valor, magnitud, unidad, instante, estado y
  origen FÍSICO o SIMULADO.
* **Acción en el juego**: inclinar mueve el cursor naranja; un giro rápido de
  muñeca selecciona la casilla. Funciona en la partida individual y en el
  duelo.

  ![Control por movimiento](evidencias/android/05_juego_control_movimiento.png)

* **Robustez**: se detectan el sensor ausente y la falta de datos durante 2 s,
  y se descartan los valores no finitos. Las suscripciones se cancelan al
  salir, al pausar la partida o al pasar la app a segundo plano, y se
  restablecen al volver; todo queda en la bitácora.
* **Biometría en el gestor**: eliminar pide la autenticación del sistema
  (huella, rostro o PIN/patrón). Si el equipo no tiene bloqueo de pantalla, la
  alternativa es escribir el nombre exacto del elemento. La app sólo recibe un
  sí o un no del sistema.

  ![Alternativa sin credenciales](evidencias/android/12_gestor_borrado_alternativa.png)

## Juego por Bluetooth

| Sala encontrada (B) | Acierto sincronizado | Duplicado ignorado | Desconexión |
|---|---|---|---|
| ![Sala](evidencias/android/20_duelo_invitado_sala_encontrada.png) | ![Acierto](evidencias/android/22_duelo_invitado_acierto_sincronizado.png) | ![Duplicado](evidencias/android/23_duelo_duplicado_ignorado.png) | ![Desconexión](evidencias/android/24_duelo_desconexion.png) |

* **Anfitrión** (periférico GATT): inicia la partida, anuncia una sala con
  código, acepta o rechaza al invitado, tiene el primer turno y valida todas
  las jugadas. **Invitado** (central GATT): busca, solicita y espera la
  aceptación.
* Los mensajes llevan versión de protocolo, id de partida, número de secuencia
  y tipo (`JOIN`, `ACCEPT`, `REJECT`, `MOVE`, `STATE`, `ERROR`, `LEAVE`,
  `ENDED`). Una jugada duplicada no se repite: en la sesión real el anfitrión
  mostró “Jugada duplicada #1 ignorada” sin cambiar puntos ni versión.
* Ambos extremos muestran la conexión, el turno, el resultado y los errores.
  Tras perder la conexión, el invitado se reconecta solo, el anfitrión muestra
  “Jugador se reconectó” y la partida continúa. El estado se guarda para
  reanudar tras cerrar la app, o se informa que la partida terminó.
* Permisos: se piden al crear o buscar una sala. Si se rechazan, la app ofrece
  *Reintentar* y *Abrir ajustes* sin cerrarse.

  | Permiso denegado | Anfitrión anunciando |
  |---|---|
  | ![Denegado](evidencias/android/08_duelo_permiso_denegado.png) | ![Anunciando](evidencias/android/09_duelo_anfitrion_anunciando.png) |

## Ejercicio 2 – Transferencia de archivos

| Confirmación | Cuatro formatos e integridad fallida | JPG de 814 KB en curso | Conexión perdida |
|---|---|---|---|
| ![Confirmar](evidencias/android/25_transferencia_confirmar_envio.png) | ![Historial](evidencias/android/28_transferencia_integridad_fallida.png) | ![Progreso](evidencias/android/27_transferencia_jpg_progreso.png) | ![Perdida](evidencias/android/30_transferencia_conexion_perdida.png) |

* El emisor elige un archivo propio o uno autorizado con el selector del
  sistema, y confirma el dispositivo y el archivo antes de enviar.
* El receptor ve los metadatos (id, nombre lógico, tipo, longitud, bloques y
  SHA-256) y acepta o rechaza. El nombre se sanea y nunca se usa una ruta
  recibida.
* Bloques de 4 KB con confirmación, progreso y cancelación. El receptor guarda
  en un temporal privado y verifica longitud y SHA-256 antes de mover el
  archivo a `Recibidos/`.
* Política ante fallos: no se reanuda. Una cancelación, desconexión o fallo
  de integridad borra el temporal y deja el registro como *cancelado* o
  *fallido*. Al reiniciar, una transferencia interrumpida queda como *fallida*.
* Historial persistente, cola de hasta 5 envíos y estados pendiente, en curso,
  completado, cancelado y fallido. Límite didáctico de 1 MB; en la prueba real,
  814 KB tardaron 293 s.
* Protección de la sesión: SHA-256 detecta alteraciones y el receptor acepta
  cada archivo explícitamente (detalle en
  [PROTOCOLO.md](docs/PROTOCOLO.md#5-canal-archivo-transferencia)).

## Ejercicio 3 – Consulta web a través de Bluetooth

| Respuesta de red en B | Imagen pequeña | Redirección rechazada | Sin Bluetooth: caché con fecha |
|---|---|---|---|
| ![Red](evidencias/android/31_consulta_b_respuesta_red.png) | ![Imagen](evidencias/android/32_consulta_b_imagen.png) | ![Redirección](evidencias/android/34_consulta_redireccion_rechazada.png) | ![Caché](evidencias/android/36_consulta_sin_bluetooth_cache.png) |

* B, sin Wi-Fi ni datos (“Sin conectividad directa”), recibe las respuestas
  por Bluetooth: JSON en 515 ms, imagen de 34.8 KB y resumen de Wikipedia.
* Muestra el rol, la dirección, el estado HTTP, el tiempo, el tipo, los bytes,
  el id de petición y los errores. Incluye atrás/adelante, favoritos y caché
  identificada con fecha.
* Política del intermediario: sólo HTTPS a 4 dominios de prueba; sin IP,
  localhost, puertos ni redes privadas (también tras la resolución DNS); 3
  redirecciones validadas; 8 s; 64 KB de texto o 48 KB de imagen; 20
  solicitudes por minuto.
* Se probaron timeout (8.1 s), destino privado, redirección no autorizada y
  pérdida de Bluetooth, que muestra el error junto con la copia de caché.

## Pruebas

* **109 pruebas automatizadas** pasan (62 núcleo + 30 juego + 17 gestor) y el
  análisis estático no tiene observaciones.
* **Sesiones reales**: dos emuladores Android 17 (API 37) conectados por el
  Bluetooth LE virtual del emulador. 22 casos de duelo, transferencia y
  consulta web, además de los casos de sensores, permisos y biometría. Detalle
  en [MATRIZ_PRUEBAS.md](docs/MATRIZ_PRUEBAS.md).
* Las pruebas reales detectaron cinco errores, que se corrigieron y quedaron
  cubiertos por pruebas (sección 4 de la matriz).

## Reutilización

Se reutilizaron el gestor y el juego de la Práctica 4, copiados a esta carpeta
con un nuevo `applicationId`. El diseño del protocolo, con anfitrión
autoritativo y estado versionado, es propio y está documentado en
[ARQUITECTURA.md](docs/ARQUITECTURA.md).

---

## English summary

Practice 6 extends the Practice 4 **file manager** and the **Sum Path** game
(Flutter, Android 24+ / iOS 15+) with:

* **Sensors**: tilting (accelerometer) moves a board cursor and a wrist twist
  (gyroscope) selects the tile. A diagnostics screen shows value, unit,
  timestamp, status and physical or simulated origin; subscriptions follow the
  app lifecycle. Deleting a file requires system biometrics, with a fallback.
* **Bluetooth LE duel**: the host (GATT peripheral) advertises a room and
  explicitly accepts the guest (GATT central). Messages carry a protocol
  version, game id, sequence number and type. The host validates every move
  and ignores duplicates. The game reconnects automatically and its state is
  persisted.
* **File transfer** (TXT/JSON/XML/JPG): an offer with SHA-256 metadata,
  explicit acceptance, 4 KB acknowledged blocks, a private temp file verified
  before it is committed, a persisted history and a bounded queue.
* **Web query over Bluetooth**: offline device B fetches allow-listed HTTPS
  resources through online device A, with redirect, private-address, size,
  time and rate limits, a dated cache, back/forward and favorites.

All three Bluetooth features were run in real BLE sessions between two Android
17 devices (emulators linked by the emulator's virtual Bluetooth). 109
automated tests pass. Docs:
[architecture](docs/ARQUITECTURA.md) · [protocol](docs/PROTOCOLO.md) ·
[web query](docs/CONSULTA_WEB.md) · [test matrix](docs/MATRIZ_PRUEBAS.md) ·
[pairing guide](docs/GUIA_PARES.md).
