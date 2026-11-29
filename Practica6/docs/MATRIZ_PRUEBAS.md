# Matriz de pruebas

Ejecución: 28 y 29 de noviembre de 2026.

## 1. Pruebas automatizadas

```powershell
cd Practica6\paquetes\p6_core; dart test
cd ..\..\juego_archivos; flutter test
cd ..\gestor_archivos; flutter test
```

| Proyecto | Pruebas | Resultado | Qué cubre |
|---|---|---|---|
| `p6_core` | 62 | ✅ todas pasan | Sobre y versión del protocolo; fragmentación con MTU mínima y tramas desordenadas o duplicadas; caducidad; transferencia de TXT, JSON, XML y JPG; archivo de varios bloques; integridad fallida; rechazo; cancelación; desconexión, escritura que no regresa y error del transporte; cola acotada; nombre seguro; historial tras reinicio; almacén en disco; política web (esquema, dominio, IP privada, puerto, credenciales); redirecciones; timeout; sin Internet; duplicados de petición y de respuesta; caché; atrás/adelante; límite de frecuencia; sensores con valores normales, extremos, no finitos, ausentes y sin datos; pausa/reanudación; gestos. |
| `juego_archivos` | 30 | ✅ todas pasan | Tablero determinista por semilla; turno, forma y adyacencia; aciertos, fallos y fin de partida; unión, aceptación y rechazo; sincronización; mensaje duplicado sin repetir la jugada; jugada fuera de turno; desconexión/reconexión; reinicio con persistencia; partida inexistente en el anfitrión; abandono; pantalla de sensores (simulado, ausente, cancelación al salir); control por movimiento (cursor, selección, pausa). Incluye las pruebas heredadas de la Práctica 4. |
| `gestor_archivos` | 17 | ✅ todas pasan | Acción sensible: autorizado, cancelado, bloqueado, error y alternativa sin credenciales. Transferencia entre dos gestores hasta `Recibidos/` con historial persistido. Limpieza de temporales y estado tras reinicio. HTML seguro. Incluye las pruebas heredadas de la Práctica 4. |

`flutter analyze` / `dart analyze`: sin observaciones en los cuatro paquetes.

## 2. Pruebas en un dispositivo

Emulador Android *Pixel 7*, Android 17 (API 37), con acelerómetro y giroscopio
virtuales.

| # | Caso | Pasos | Esperado | Obtenido | Evidencia |
|---|---|---|---|---|---|
| M1 | Sensor disponible | Juego → Sensores | Valor, unidad, instante, estado y etiqueta FÍSICO | ✅ Acelerómetro 9.81 m/s², giroscopio en rad/s, “Recibiendo lecturas” | [02](../evidencias/android/02_sensores_fisicos.png) |
| M2 | Pausa / reanudación | En Sensores: Inicio → volver a abrir | La bitácora registra la cancelación y el restablecimiento | ✅ | [03](../evidencias/android/03_sensores_pausa_reanudacion.png) |
| M3 | Lecturas simuladas | Activar Modo simulado | Etiqueta SIMULADO | ✅ | [04](../evidencias/android/04_sensores_simulados.png) |
| M4 | Sensores en el juego | Partida → botón de rotación → `adb emu sensor set acceleration` y `gyroscope 0:0:4` | El cursor se mueve y el giro selecciona la casilla | ✅ “Giro: seleccionar casilla 16”, suma 8 | [05](../evidencias/android/05_juego_control_movimiento.png) |
| M5 | Permiso denegado | Duelo → Crear partida → *Don't allow* | Mensaje, Reintentar y Abrir ajustes, sin cierre | ✅ | [07](../evidencias/android/07_duelo_permiso.png), [08](../evidencias/android/08_duelo_permiso_denegado.png) |
| M6 | Permiso concedido | Reintentar → *Allow* | Anuncio con código de sala | ✅ | [09](../evidencias/android/09_duelo_anfitrion_anunciando.png) |
| M7 | Eliminación protegida (equipo sin bloqueo de pantalla) | Gestor → archivo → Eliminar | Confirmación alternativa escribiendo el nombre | ✅ El botón se habilita sólo con el nombre exacto; el archivo se eliminó | [12](../evidencias/android/12_gestor_borrado_alternativa.png) |
| M8 | Cancelar eliminación | Cerrar el diálogo alternativo | No se elimina | ✅ El archivo siguió en el almacenamiento | — |
| M9 | Destino privado | Cliente B → `https://192.168.1.1/admin` | Error `DESTINO` | ✅ | [19](../evidencias/android/19_consulta_destino_rechazado.png) |

## 3. Pruebas entre dos dispositivos (Bluetooth LE real)

Dos emuladores Android 17 (API 37) en el mismo equipo, conectados por el
Bluetooth LE virtual del emulador:

* **A** = *Pixel 7* (`emulator-5556`): anfitrión o periférico GATT.
* **B** = *Pixel 7 B* (`emulator-5554`): invitado o central GATT.

Se usaron los APK release x86_64. Las capturas son de B; el estado de A se leyó
de su árbol de accesibilidad (`uiautomator dump`).

### Juego

| # | Caso | Esperado | Obtenido | Evidencia |
|---|---|---|---|---|
| D1 | Descubrimiento | B encuentra la sala anunciada por A | ✅ “Sala VKYS · 20 dBm” | [20](../evidencias/android/20_duelo_invitado_sala_encontrada.png) |
| D2 | Solicitud y aceptación explícita | A ve “Jugador quiere jugar contigo”, acepta y ambos ven el tablero | ✅ Mismo tablero en ambos (objetivo 17) | [21](../evidencias/android/21_duelo_invitado_solicitud_enviada.png) |
| D3 | Turnos y resultado | A falla (11 ≠ 17), el turno pasa a B; B acierta 7+2+8 | ✅ Ambos: 0–100, ronda 2/6, versión 3 | [22](../evidencias/android/22_duelo_invitado_acierto_sincronizado.png) |
| D4 | Mensaje duplicado | B reenvía su última jugada (misma secuencia) | ✅ A: “Jugada duplicada #1 ignorada”; puntos y versión sin cambio | [23](../evidencias/android/23_duelo_duplicado_ignorado.png) |
| D5 | Desconexión y reconexión | B fuerza la desconexión | ✅ B: “Conexión perdida. La partida está guardada…”; reconexión automática; A: “Jugador se reconectó”; la partida sigue en la versión 3 | [24](../evidencias/android/24_duelo_desconexion.png) |

### Transferencia de archivos

| # | Caso | Esperado | Obtenido | Evidencia |
|---|---|---|---|---|
| T1 | Confirmación previa | B confirma dispositivo, archivo y tamaño | ✅ | [25](../evidencias/android/25_transferencia_confirmar_envio.png) |
| T2 | Aceptación explícita | A muestra nombre, tipo, tamaño, bloques y SHA-256 | ✅ | — (A, árbol de accesibilidad) |
| T3 | JSON (50 B) | Completado en ambos | ✅ “SHA-256 verificada” | [26](../evidencias/android/26_transferencia_json_completada.png) |
| T4 | XML (49 B) y TXT (31 B) | Completados | ✅ | [28](../evidencias/android/28_transferencia_integridad_fallida.png) |
| T5 | TXT de 33.9 KB (9 bloques) | Completado | ✅ | [28](../evidencias/android/28_transferencia_integridad_fallida.png) |
| T6 | JPG de 814.3 KB (204 bloques) | Progreso y completado | ✅ En 293 s (~2.8 KB/s en el BLE virtual) | [27](../evidencias/android/27_transferencia_jpg_progreso.png) |
| T7 | Integridad fallida | A descarta; B informa | ✅ “La suma SHA-256 no coincide” en ambos (Fallido) | [28](../evidencias/android/28_transferencia_integridad_fallida.png) |
| T8 | Cancelación a mitad | Ambos “Cancelado” | ✅ B: “Cancelada por el usuario”; A: “Cancelada por el otro dispositivo” | [29](../evidencias/android/29_transferencia_cancelada.png) |
| T9 | Pérdida de conexión a mitad (Bluetooth de A apagado) | Ambos “Fallido” | ✅ A: “Conexión perdida”; B: “Error del enlace” | [30](../evidencias/android/30_transferencia_conexion_perdida.png) |
| T10 | Reinicio con una transferencia interrumpida | Queda fallida, nunca completada | ✅ “Interrumpida al cerrar la app · Fallido” | — |

### Consulta web (B sin Wi-Fi ni datos, A con Internet)

| # | Caso | Esperado | Obtenido | Evidencia |
|---|---|---|---|---|
| W1 | B sin conectividad directa | DNS falla en B | ✅ “Sin conectividad directa” | [31](../evidencias/android/31_consulta_b_respuesta_red.png) |
| W2 | JSON a través de A | Respuesta de red con estado, tipo y tiempo | ✅ HTTP 200 · 292 B · 515 ms; A registra 1 consulta de red | [31](../evidencias/android/31_consulta_b_respuesta_red.png) |
| W3 | Imagen pequeña | Imagen mostrada | ✅ JPEG 34.8 KB · 7.5 s | [32](../evidencias/android/32_consulta_b_imagen.png) |
| W4 | API con acentos | JSON formateado | ✅ Wikipedia · 2.8 KB · 1.3 s | [33](../evidencias/android/33_consulta_b_wikipedia.png) |
| W5 | Redirección a dominio no autorizado | Error `REDIRECCION` | ✅ | [34](../evidencias/android/34_consulta_redireccion_rechazada.png) |
| W6 | Timeout (`httpbin.org/delay/10`) | Error `TIMEOUT` | ✅ a los 8.1 s | [35](../evidencias/android/35_consulta_timeout.png) |
| W7 | Bluetooth de B apagado | Error y copia de caché identificada | ✅ `SIN_ENLACE` + “COPIA DE CACHÉ del 29/11/2026 04:03:15” | [36](../evidencias/android/36_consulta_sin_bluetooth_cache.png) |

## 4. Errores encontrados y corregidos durante las pruebas

| Hallazgo | Corrección | Prueba que lo cubre |
|---|---|---|
| El diálogo alternativo liberaba su campo de texto antes de terminar de cerrarse. | El diálogo es ahora dueño de su controlador (`proteccion_sensible.dart`). | `p6_bluetooth_test.dart` (alternativa) |
| Si el plugin BLE lanzaba un error al caer el enlace, el emisor quedaba “En curso”. | Tiempo máximo por trama en `EnlaceTramas`, espera que no depende de la escritura y captura general en `SesionTransferencia`. | `transferencia_test.dart` (escritura pendiente, error del transporte) y T9 |
| Tras cambiar de ronda se resaltaba la ruta anterior sobre el tablero nuevo. | La ruta se limpia al avanzar de ronda. | `duelo_test.dart` |
| Al reconectar, el invitado seguía mostrando “Conexión perdida”. | Aviso “Conexión restablecida. Sincronizando partida…”. | D5 |
| `httpbin.org/delay/15` responde 400 (el máximo del servicio es 10 s). | Recurso `delay/10` y tiempo máximo de 8 s. | W6 |
